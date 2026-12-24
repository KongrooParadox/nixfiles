#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ $# != 5 || ! $1 =~ ^[a-z][a-z0-9_]*$ ||
  ! $2 =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ||
  ! $3 =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ||
  ! $4 =~ ^[1-6][0-9]{2}$ ]] || (( $4 < 120 || $4 > 600 )); then
  echo 'Usage: gaming-box-recovery.sh BOX_ID BOX_HOST HA_HOST OFF_SECONDS probe|recover' >&2
  exit 64
fi
box=$1
host=$2
ha=$3
off_seconds=$4
action=$5
state=$HOME/.config/$box-recovery
credential=/run/secrets/$box-recovery-id
if [[ ! -e $credential && ! -L $credential ]]; then
  credential=$state/recovery-id
fi
if ! IFS= read -r id <"$credential" ||
  [[ ! $id =~ ^${box}-[0-9a-f]{64}$ ]] ||
  ! cmp -s -- "$credential" <(printf '%s\n' "$id"); then
  echo 'Recovery credential must contain exactly one webhook ID line.' >&2
  exit 64
fi
remote=(ssh -T -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=5)
check_ssh() {
  timeout 10 "${remote[@]}" "ops@$host" true
}

case $action in
  probe) ;;
  recover)
    if ping -n -c 3 -W 2 "$host" >/dev/null; then
      echo "$host responds to ping; refusing recovery." >&2
      exit 1
    else
      [[ $? == 1 ]] || exit 2
    fi
    if error=$(LC_ALL=C check_ssh 2>&1); then
      echo "$host responds to SSH; refusing recovery." >&2
      exit 1
    else
      [[ $? == 255 ]] || exit 2
      case ${error%$'\r'} in
        "ssh: connect to host $host port 22: Connection timed out" | \
        "ssh: connect to host $host port 22: No route to host") ;;
        *) echo "Unexpected SSH result; refusing recovery." >&2; exit 2 ;;
      esac
    fi
    ;;
  *) echo 'Expected probe or recover.' >&2; exit 64 ;;
esac

# Keep the webhook credential out of process arguments and reverse-proxy logs.
printf 'url = "http://127.0.0.1:8123/api/webhook/%s"\n' "$id" |
  timeout 20 "${remote[@]}" "ops@$ha" \
    "curl -q --noproxy '*' --fail --silent --show-error --max-time 10 --config - --json '{\"action\":\"$action\"}'"
if [[ $action == probe ]]; then
  echo 'Verify the notification in Home Assistant before arming. HTTP 200 alone is not proof.'
  exit 0
fi

# Allow another off interval after an HA restart, plus time for probes and boot.
# Never resend a power request, even if its response was lost.
deadline=$((SECONDS + 2 * off_seconds + 360))
while (( SECONDS < deadline )); do
  sleep 10
  if check_ssh 2>/dev/null; then
    echo "SSH available on $host. Verify system health before continuing."
    exit 0
  fi
done
echo 'SSH did not return. Inspect HA and the outlet; do not retry automatically.' >&2
exit 1
