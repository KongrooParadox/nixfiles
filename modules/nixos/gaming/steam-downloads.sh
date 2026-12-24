set -eu
case "${SSH_ORIGINAL_COMMAND:-}" in
  pause) enabled=0 ;;
  resume) enabled=1 ;;
  *) exit 64 ;;
esac

systemctl --user is-active --quiet steam-launcher.service || exit 69
exec timeout 15 steam -ifrunning +app_download_enable "$enabled"
