#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export HOME=$scratch
state=$HOME/.config/testbox-recovery
mkdir -p "$state"
printf 'testbox-%064d\n' 0 >"$state/recovery-id"

# No network access or real credentials. Stop the runner at the mock controller.
ping() {
  if [[ $* == *192.0.2.1 ]]; then return "${gateway_status:-0}"; fi
  if [[ $* == *192.0.2.25 ]]; then
    printf "%s\n" "${ping_report-1 packets transmitted, 0 packets received, 100% packet loss}"
  fi
  return "${ping_status:-1}"
}
sleep() { :; }
timeout() {
  case $2 in
    ssh)
      if [[ $* == *ops@controller.test* ]]; then
        echo sent >>"$HOME/request"
        return "${transport_status:-42}"
      fi
      if [[ -e $HOME/request ]]; then echo "${!#}" >"$HOME/verified"; return 0; fi
      echo "ssh: connect to host box.test port 22: $reason" >&2
      return "${ssh_status:-255}" ;;
    nc)
      echo probe >>"$HOME/probes"
      if [[ $nc_status == 1 ]]; then
        echo "nc: connect to 192.0.2.25 port 22 (tcp) failed: $reason" >&2
      fi
      return "$nc_status" ;;
    *) return 99 ;;
  esac
}
ip() {
  case $* in
    '-4 route get 192.0.2.1') echo '192.0.2.1 dev eth0 src 192.0.2.2' ;;
    '-4 route get 192.0.2.25') echo "192.0.2.25 ${mock_route:-dev eth0} src 192.0.2.2" ;;
    '-4 neigh show to 192.0.2.25 dev eth0') echo "192.0.2.25 $mock_neighbor" ;;
    *) return 99 ;;
  esac
}
export -f ping sleep timeout ip
export reason='No route to host' mock_neighbor=INCOMPLETE nc_status=1
runner() {
  rm -f "$HOME/request"
  local rc=0
  bash scripts/gaming-box-recovery.sh testbox box.test controller.test 120 recover || rc=$?
  [[ $rc == "$1" ]] || { echo "runner: expected $1, got $rc ($reason)"; exit 1; }
  if [[ $rc == 42 || $rc == 0 ]]; then
    [[ $(wc -l <"$HOME/request") == 1 ]]
  else
    [[ ! -e $HOME/request ]]
  fi
}
gate() {
  local rc=0
  : >"$HOME/probes"
  bash -euo pipefail modules/nixos/home-assistant/recovery-gate.sh "$HOME/ticket" 192.0.2.25 192.0.2.1 || rc=$?
  [[ $rc == "$1" ]] || { echo "gate: expected $1, got $rc ($reason, $mock_neighbor)"; exit 1; }
  if [[ $rc == 0 ]]; then [[ $(wc -l <"$HOME/probes") == 3 ]]; fi
}
runner 42
transport_status=0 runner 0
[[ $(cat "$HOME/verified") == true ]]
rm "$HOME/request"
transport_status=0 bash scripts/gaming-box-recovery.sh testbox box.test controller.test 120 probe
[[ $(wc -l <"$HOME/request") == 1 ]]
reason='Connection timed out' runner 42
reason='Connection refused' runner 2
reason='Network is unreachable' runner 2
ssh_status=0 runner 1
ping_status=0 runner 1
ping_status=2 runner 2
gate 0
mock_neighbor=FAILED gate 0
mock_neighbor="FAILED " gate 0
mock_neighbor="INCOMPLETE " gate 0
mock_neighbor="lladdr 02:00:00:00:00:01 REACHABLE" gate 2
nc_status=124 gate 0
mock_neighbor=REACHABLE gate 2
mock_neighbor=STALE nc_status=124 gate 2
mock_route='via 192.0.2.1 dev eth0' gate 2
mock_route='dev eth1' gate 2
reason='Connection refused' gate 2
nc_status=0 gate 1
nc_status=127 gate 2
gateway_status=1 gate 2
ping_status=0 gate 1
ping_status=2 gate 2
ping_status=159 gate 2
ping_report="ping: permission denied (are you root?)" gate 2
ping_report="" gate 2
mkdir "$HOME/ticket"
gate 1

budget() {
  bash -euo pipefail modules/nixos/home-assistant/recovery-budget.sh "$HOME/allowance" "$@"
}
refuse() {
  if budget "$@"; then echo "Unexpected approval: $*"; exit 1; fi
}
missing() {
  local rc=0
  budget "$@" || rc=$?
  [[ $rc == 3 && ! -e $HOME/allowance ]] || { echo "Expected missing budget: $*"; exit 1; }
}
missing load off
missing load on
missing reset 5
missing limit 8
missing reserve 5
refuse provision 5 on
[[ $(budget provision 5 off) == "5 0" ]]
[[ $(budget provision 8 off) == already_initialized ]]
[[ $(budget load) == "5 0" ]]
[[ $(budget limit 7) == "7 0" ]]
[[ $(budget reset 5) == '5 0' ]]
for used in {1..5}; do [[ $(budget reserve 5) == "5 $used" ]]; done
refuse reserve 5
[[ $(budget load) == '5 5' ]]
[[ $(budget load off) == "5 5" ]]
[[ $(budget load on) == "5 5" ]]
[[ $(budget limit 2) == '2 5' ]]
refuse reserve 2
[[ $(budget limit 8) == '8 5' ]]
refuse reserve 5
[[ $(budget reserve 8) == '8 6' ]]
[[ $(budget provision 10 off) == already_initialized ]]
[[ $(budget load) == "8 6" ]]
for invalid in 0 21 1.5 -1 hello; do refuse limit "$invalid"; done
[[ $(budget reset 1) == '1 0' ]]
for _ in {1..8}; do budget reserve 1 >>"$HOME/approved" & done
wait
[[ $(cat "$HOME/approved") == '1 1' ]]
[[ $(budget load) == '1 1' ]]
rm "$HOME/allowance"
missing load off
missing reset 1
missing limit 5
missing reserve 1
[[ $(budget check) == missing ]]
refuse provision 0 off
refuse provision 21 off
refuse provision 8 unknown
[[ $(budget provision 8 off) == "8 0" ]]
[[ $(budget load on) == "8 0" ]]
[[ $(budget check) == present ]]
printf 'bad data\n' >"$HOME/allowance"
refuse reserve 1
refuse load
refuse check
refuse provision 8 off
echo 'Recovery checks passed'
