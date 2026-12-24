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
read -r id <"$state/recovery-id"
[[ $id =~ ^${box}-[0-9a-f]{64}$ ]] || exit 64
remote=(ssh -T -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=5)
boot_id() {
  timeout 10 "${remote[@]}" "ops@$host" cat /proc/sys/kernel/random/boot_id
}

case $action in
  probe)
    before=$(boot_id)
    [[ $before =~ ^[0-9a-f-]{36}$ ]] || exit 1
    ;;
  recover)
    if ! read -r before probe_host probe_ha probe_off <"$state/boot-id" ||
      [[ ! $before =~ ^[0-9a-f-]{36}$ || $probe_host != "$host" ||
        $probe_ha != "$ha" || $probe_off != "$off_seconds" ]]; then
      echo 'Recovery must use the same endpoints and off time as the successful probe.' >&2
      exit 1
    fi
    if ping -n -c 3 -W 2 "$host" >/dev/null; then
      echo "$host responds to ping; refusing recovery." >&2
      exit 1
    else
      [[ $? == 1 ]] || exit 2
    fi
    if error=$(LC_ALL=C boot_id 2>&1); then
      echo "$host responds to SSH; refusing recovery." >&2
      exit 1
    else
      [[ $? == 255 && ${error%$'\r'} == "ssh: connect to host $host port 22: Connection timed out" ]] || exit 2
    fi
    rm "$state/boot-id"
    ;;
  *) echo 'Expected probe or recover.' >&2; exit 64 ;;
esac

# Keep the webhook credential out of process arguments and reverse-proxy logs.
printf 'url = "http://127.0.0.1:8123/api/webhook/%s"\n' "$id" |
  timeout 20 "${remote[@]}" "ops@$ha" \
    "curl -q --noproxy '*' --fail --silent --show-error --max-time 10 --config - --json '{\"action\":\"$action\"}'"
if [[ $action == probe ]]; then
  printf '%s %s %s %s\n' "$before" "$host" "$ha" "$off_seconds" >"$state/boot-id"
  echo 'Verify the notification in Home Assistant before arming. HTTP 200 alone is not proof.'
  exit 0
fi

# Allow another off interval after an HA restart, plus time for probes and boot.
# Never resend a power request, even if its response was lost.
deadline=$((SECONDS + 2 * off_seconds + 360))
while (( SECONDS < deadline )); do
  sleep 10
  if after=$(boot_id 2>/dev/null) && [[ $after =~ ^[0-9a-f-]{36}$ && $after != "$before" ]]; then
    printf 'SSH restored; boot changed from %s to %s\n' "$before" "$after"
    exit 0
  fi
done
echo 'No changed boot ID confirmed. Inspect HA and the outlet; do not retry automatically.' >&2
exit 1
