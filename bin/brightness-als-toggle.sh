#!/usr/bin/env bash

# Toggle ALS auto-brightness (sentinel file checked by brightness-als-daemon).

SENTINEL="${XDG_RUNTIME_DIR:-/tmp}/hypr_brightness_als_disabled"

if [[ -f "$SENTINEL" ]]; then
  rm -f "$SENTINEL"
  notify-send -a brightness-als "Auto brightness" "Enabled" -t 2000 2>/dev/null || true
  echo "auto-brightness: enabled"
else
  touch "$SENTINEL"
  notify-send -a brightness-als "Auto brightness" "Disabled" -t 2000 2>/dev/null || true
  echo "auto-brightness: disabled"
fi
