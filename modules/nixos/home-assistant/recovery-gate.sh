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
  ping -n -q -c 1 -W 2 "$gateway" >/dev/null || exit 2
  if report=$(LC_ALL=C ping -n -q -c 1 -W 2 "$host" 2>&1); then
    exit 1
  else
    # BusyBox also returns 1 when it cannot open the ICMP socket.
    [[ $? == 1 && ${report##*$'\n'} == "1 packets transmitted, 0 packets received, 100% packet loss" ]] || exit 2
  fi
  if error=$(LC_ALL=C timeout 4 nc -n -v -z "$host" 22 2>&1); then
    exit 1
  else
    case $? in
      124) [[ -z $error ]] || exit 2 ;;
      1) [[ $error == "nc: connect to $host port 22 (tcp) failed: No route to host" ]] || exit 2 ;;
      *) exit 2 ;;
    esac
  fi

  # A firewall can also report host unreachable. Require unresolved ARP on the gateway's LAN.
  route=$(ip -4 route get "$gateway") || exit 2
  read -r address kind device _ <<<"$route"
  [[ $address == "$gateway" && $kind == dev && -n $device ]] || exit 2
  route=$(ip -4 route get "$host") || exit 2
  [[ $route == "$host dev $device "* ]] || exit 2
  neighbor=$(ip -4 neigh show to "$host" dev "$device") || exit 2
  neighbor=${neighbor% }
  [[ $neighbor == "$host FAILED" || $neighbor == "$host INCOMPLETE" ]] || exit 2
  if [[ $attempt != 3 ]]; then sleep 5; fi
done
