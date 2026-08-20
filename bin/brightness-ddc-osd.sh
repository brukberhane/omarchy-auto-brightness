#!/usr/bin/env bash

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
SOCKET="${XDG_RUNTIME_DIR:-/tmp}/hypr-brightness.sock"

if [[ -S "$SOCKET" ]]; then
  exec "$SCRIPT_DIR/brightness-ddc-client" "$@"
fi

# Fallback when daemon is not running
# shellcheck source=/dev/null
source "$SCRIPT_DIR/brightness-ddc-core.sh"

case "${1:-}" in
  set)
    brightness_ddc_set_focused "${2:-}"
    ;;
  set-all)
    brightness_ddc_set_all "${2:-}" "${3:-}"
    ;;
  *)
    brightness_ddc_adjust "$@"
    ;;
esac
