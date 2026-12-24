ticket=$1
if [[ $2 == clear ]]; then
  rmdir "$ticket"
  sync -f "${ticket%/*}"
  exit
fi
if [[ $2 == confirm ]]; then
  mkdir -m 700 "$ticket"
  sync -f "$ticket"
  exit
fi
if [[ $2 == pending ]]; then
  [[ -d $ticket ]] || exit 1
  # A stale ticket must not turn a later manual shutdown into a restart.
  age=$(( $(date +%s) - $(stat -c %Y "$ticket") ))
  (( age >= 0 && age < $3 ))
  exit
fi

host=$2
gateway=$3
[[ ! -e $ticket ]] || exit 1
for attempt in 1 2 3; do
  ping -n -c 1 -W 2 "$gateway" >/dev/null || exit 2
  if ping -n -c 1 -W 2 "$host" >/dev/null; then
    exit 1
  else
    # Only an unanswered probe is evidence. A broken probe must fail closed.
    [[ $? == 1 ]] || exit 2
  fi
  if timeout 2 nc -n -z "$host" 22; then
    exit 1
  else
    [[ $? == 124 ]] || exit 2
  fi
  if [[ $attempt != 3 ]]; then sleep 5; fi
done
