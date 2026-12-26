set -eu
case "${SSH_ORIGINAL_COMMAND:-}" in
  pause) enabled=0 ;;
  resume) enabled=1 ;;
  *) exit 64 ;;
esac

if ! systemctl --user is-active --quiet steam-launcher.service; then
  # Moonshine runs Steam in a PID namespace, so steam.pid is not a host PID.
  systemctl is-active --quiet "moonshine@$(id -un).service" || exit 69
  pgrep -u "$(id -u)" -x steam >/dev/null || exit 69
fi
exec timeout 15 steam -ifrunning +app_download_enable "$enabled"
