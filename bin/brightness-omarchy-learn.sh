#!/usr/bin/env bash
# Stock Omarchy brightness (internal + native DDC), then record ALS lux-bucket
# for the focused monitor. XF86 keys bind here instead of omarchy-brightness-display
# directly so learning works without the custom DDC daemon.

set -uo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
step="${1:-}"

if [[ -z "$step" ]]; then
  echo "Usage: $0 <+N%|N%-|N%>" >&2
  exit 1
fi

omarchy-brightness-display --no-osd "$step"

# shellcheck source=/dev/null
source "$SCRIPT_DIR/brightness-ddc-core.sh"

IFS=$'\t' read -r name model serial < <(
  hyprctl monitors -j 2>/dev/null | jq -r '.[] | select(.focused) | [.name, .model, .serial] | @tsv'
)
[[ -n "${name:-}" ]] || exit 0

pct=$(omarchy-brightness-display --monitor "$name" 2>/dev/null) || exit 0
[[ "$pct" =~ ^[0-9]+$ ]] || exit 0

brightness_ddc_record_override "$(brightness_ddc_clean_model "$model")" "$pct"
omarchy-osd -i brightness -p "$pct" >/dev/null 2>&1 || true
