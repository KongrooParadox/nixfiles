umask 077
file=$1
action=$2
value=${3:-}
used=0

# Lock a stable inode across atomic replacements, including concurrent HA actions.
exec 9>"$file.lock"
flock -w 5 9
if [[ -e $file ]]; then
  [[ -f $file && ! -L $file ]] || exit 2
  read -r limit used <"$file"
  [[ $limit =~ ^([1-9]|1[0-9]|20)$ && $used =~ ^([0-9]|1[0-9]|20)$ ]] || exit 2
  cmp -s "$file" <(printf '%s %s\n' "$limit" "$used") || exit 2
  if [[ $action == provision && ${4:-} == off ]]; then
    echo already_initialized
    exit 0
  fi
elif [[ -L $file ]]; then
  exit 2
elif [[ $action == check ]]; then
  echo missing
  exit 0
elif [[ $action == provision && ${4:-} == off ]]; then
  action=reset
else
  # Lost usage cannot be inferred from the HA counter or a restored arm.
  exit 3
fi

if [[ $action == check ]]; then
  echo present
  exit 0
fi
if [[ $action != load ]]; then
  [[ $value =~ ^([1-9]|1[0-9]|20)$ ]] || exit 2
  case $action in
    reset) limit=$value; used=0 ;;
    limit) limit=$value ;;
    reserve)
      [[ $limit == "$value" ]] || exit 2
      (( used < limit )) || exit 1
      (( ++used ))
      ;;
    *) exit 2 ;;
  esac

  # A crash after approval must never refund a possibly executed power cut.
  tmp=$(mktemp "$file.XXXXXX")
  trap 'rm -f -- "$tmp"' EXIT
  printf '%s %s\n' "$limit" "$used" >"$tmp"
  sync "$tmp"
  mv -T -- "$tmp" "$file"
  sync -f "$file"
fi
printf '%s %s\n' "$limit" "$used"
