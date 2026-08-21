#!/usr/bin/env bash

# Shared brightness DDC logic — sourced by osd script and daemon.

BRIGHTNESS_DDC_STEP=10
BRIGHTNESS_DDC_PRECISE_STEP=1
BRIGHTNESS_DDC_MIN_VALUE=1
BRIGHTNESS_DDC_VCP_CODE=10
BRIGHTNESS_DDC_SCRIPT_DIR="${BRIGHTNESS_DDC_SCRIPT_DIR:-${BASH_SOURCE[0]%/*}}"
BRIGHTNESS_CONFIG_DIR="${BRIGHTNESS_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/auto-brightness}"
BRIGHTNESS_DDC_CONFIG="${BRIGHTNESS_DDC_CONFIG:-$BRIGHTNESS_CONFIG_DIR/brightness-ddc.conf}"
BRIGHTNESS_DDC_CACHE_DIR="/tmp/hypr_brightness_cache"
BRIGHTNESS_DDC_LOCK_FILE="/tmp/hypr_brightness_ddc.lock"
BRIGHTNESS_DDC_SOCKET="${XDG_RUNTIME_DIR:-/tmp}/hypr-brightness.sock"
BRIGHTNESS_ALS_CONF="${BRIGHTNESS_ALS_CONF:-$BRIGHTNESS_CONFIG_DIR/auto-brightness.conf}"
BRIGHTNESS_ALS_OVERRIDE_DB="${BRIGHTNESS_ALS_OVERRIDE_DB:-$BRIGHTNESS_CONFIG_DIR/auto-brightness-overrides.json}"
BRIGHTNESS_ALS_MANUAL_STAMP="${XDG_RUNTIME_DIR:-/tmp}/hypr_brightness_als_manual_until"
BRIGHTNESS_ALS_DEVICE_DEFAULT="/sys/bus/iio/devices/iio:device0/in_illuminance_raw"
BRIGHTNESS_ALS_SCALE_DEFAULT="auto"
BRIGHTNESS_ALS_BUCKETS_DEFAULT="auto"
BRIGHTNESS_ALS_MANUAL_SECONDS_DEFAULT="auto"

BRIGHTNESS_DDC_FLAGS=(--skip-ddc-checks)
declare -A BRIGHTNESS_DDC_DISPLAY_FALLBACKS=()
declare -A BRIGHTNESS_DDC_OFFSETS=()
declare -A BRIGHTNESS_DDC_CALIB=()
declare -A BRIGHTNESS_DDC_CUR=()
declare -A BRIGHTNESS_DDC_MAX=()

brightness_ddc_load_config() {
  BRIGHTNESS_DDC_DISPLAY_FALLBACKS=()
  BRIGHTNESS_DDC_OFFSETS=()
  BRIGHTNESS_DDC_CALIB=()
  BRIGHTNESS_DDC_FLAGS=(--skip-ddc-checks)

  [[ -f "$BRIGHTNESS_DDC_CONFIG" ]] || return 0

  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" ]] && continue

    if [[ "$line" == DDCUTIL_FLAGS=* ]]; then
      local flags="${line#DDCUTIL_FLAGS=}"
      flags="${flags#\"}"
      flags="${flags%\"}"
      # shellcheck disable=SC2206
      BRIGHTNESS_DDC_FLAGS=($flags)
    elif [[ "$line" == CALIB_*=* ]]; then
      local key="${line%%=*}"
      key="${key#CALIB_}"
      local val="${line#*=}"
      val="${val#\"}"
      val="${val%\"}"
      BRIGHTNESS_DDC_CALIB["$key"]="$val"
    elif [[ "$line" == OFFSET_*=* ]]; then
      local key="${line%%=*}"
      key="${key#OFFSET_}"
      local val="${line#*=}"
      val="${val#\"}"
      val="${val%\"}"
      BRIGHTNESS_DDC_OFFSETS["$key"]="$val"
    elif [[ "$line" == *=* ]]; then
      BRIGHTNESS_DDC_DISPLAY_FALLBACKS["${line%%=*}"]="${line#*=}"
    fi
  done <"$BRIGHTNESS_DDC_CONFIG"
}

brightness_ddc_clean_model() {
  echo "${1// /_}"
}

brightness_ddc_clamp_pct() {
  local v="$1"
  ((v < 0)) && v=0
  ((v > 100)) && v=100
  echo "$v"
}

brightness_ddc_cache_paths() {
  local clean_model="$1"
  BRIGHTNESS_DDC_CUR_FILE="$BRIGHTNESS_DDC_CACHE_DIR/current_$clean_model"
  BRIGHTNESS_DDC_MAX_FILE="$BRIGHTNESS_DDC_CACHE_DIR/max_$clean_model"
}

brightness_ddc_load_file_cache() {
  local clean_model="$1"
  brightness_ddc_cache_paths "$clean_model"

  if [[ -z "${BRIGHTNESS_DDC_MAX[$clean_model]:-}" && -f "$BRIGHTNESS_DDC_MAX_FILE" ]]; then
    BRIGHTNESS_DDC_MAX[$clean_model]=$(<"$BRIGHTNESS_DDC_MAX_FILE")
  fi
  if [[ -z "${BRIGHTNESS_DDC_CUR[$clean_model]:-}" && -f "$BRIGHTNESS_DDC_CUR_FILE" ]]; then
    BRIGHTNESS_DDC_CUR[$clean_model]=$(<"$BRIGHTNESS_DDC_CUR_FILE")
  fi
}

brightness_ddc_save_file_cache() {
  local clean_model="$1"
  brightness_ddc_cache_paths "$clean_model"
  mkdir -p "$BRIGHTNESS_DDC_CACHE_DIR"
  echo "${BRIGHTNESS_DDC_CUR[$clean_model]}" >"$BRIGHTNESS_DDC_CUR_FILE"
  echo "${BRIGHTNESS_DDC_MAX[$clean_model]}" >"$BRIGHTNESS_DDC_MAX_FILE"
}

brightness_ddc_build_args() {
  local model="$1" serial="$2" clean_model="$3"
  BRIGHTNESS_DDC_ARGS=("${BRIGHTNESS_DDC_FLAGS[@]}")
  local display_num="${BRIGHTNESS_DDC_DISPLAY_FALLBACKS[$clean_model]:-}"

  if [[ -n "$display_num" ]]; then
    BRIGHTNESS_DDC_ARGS+=(--display "$display_num")
  else
    BRIGHTNESS_DDC_ARGS+=(--model "$model")
    [[ -n "$serial" && "$serial" != "?" ]] && BRIGHTNESS_DDC_ARGS+=(--sn "$serial")
  fi
}

brightness_ddc_seed_max() {
  local clean_model="$1"
  brightness_ddc_load_file_cache "$clean_model"
  [[ -n "${BRIGHTNESS_DDC_MAX[$clean_model]:-}" ]] && return 0

  local vcp_output max_val cur_val
  vcp_output=$(ddcutil "${BRIGHTNESS_DDC_ARGS[@]}" getvcp "$BRIGHTNESS_DDC_VCP_CODE" 2>/dev/null)
  max_val=$(grep -oP 'max value =\s*\K[0-9]+' <<<"$vcp_output")
  cur_val=$(grep -oP 'current value =\s*\K[0-9]+' <<<"$vcp_output")

  [[ -n "$max_val" ]] && BRIGHTNESS_DDC_MAX[$clean_model]="$max_val"
  [[ -n "$cur_val" && -z "${BRIGHTNESS_DDC_CUR[$clean_model]:-}" ]] && BRIGHTNESS_DDC_CUR[$clean_model]="$cur_val"
  brightness_ddc_save_file_cache "$clean_model"
}

brightness_ddc_sync_monitor() {
  local clean_model="$1"
  local vcp_output cur_val max_val
  vcp_output=$(ddcutil "${BRIGHTNESS_DDC_ARGS[@]}" getvcp "$BRIGHTNESS_DDC_VCP_CODE" 2>/dev/null)
  cur_val=$(grep -oP 'current value =\s*\K[0-9]+' <<<"$vcp_output")
  max_val=$(grep -oP 'max value =\s*\K[0-9]+' <<<"$vcp_output")
  [[ -n "$max_val" ]] && BRIGHTNESS_DDC_MAX[$clean_model]="$max_val"
  [[ -n "$cur_val" ]] && BRIGHTNESS_DDC_CUR[$clean_model]="$cur_val"
  brightness_ddc_save_file_cache "$clean_model"
}

brightness_ddc_apply_ddc() {
  local action="$1"
  local step="${2:-$BRIGHTNESS_DDC_STEP}"
  local absolute_value="$3"

  exec 9>"$BRIGHTNESS_DDC_LOCK_FILE"
  if flock -n 9; then
    case "$action" in
      max|min|set|set-all)
        ddcutil "${BRIGHTNESS_DDC_ARGS[@]}" setvcp "$BRIGHTNESS_DDC_VCP_CODE" "$absolute_value" &
        ;;
      raise|raise-precise)
        ddcutil "${BRIGHTNESS_DDC_ARGS[@]}" setvcp "$BRIGHTNESS_DDC_VCP_CODE" + "$step" &
        ;;
      lower|lower-precise)
        ddcutil "${BRIGHTNESS_DDC_ARGS[@]}" setvcp "$BRIGHTNESS_DDC_VCP_CODE" - "$step" &
        ;;
    esac
    disown
    flock -u 9
  fi
}

brightness_ddc_show_osd() {
  local percent="$1"
  omarchy-osd -i brightness -p "$percent" >/dev/null 2>&1 || true
}

brightness_ddc_handle_internal() {
  local action="$1"
  case "$action" in
    raise) omarchy-brightness-display +5% ;;
    lower) omarchy-brightness-display 5%- ;;
    max) omarchy-brightness-display 100% ;;
    min) omarchy-brightness-display 1% ;;
    raise-precise) omarchy-brightness-display +1% ;;
    lower-precise) omarchy-brightness-display 1%- ;;
  esac
}

brightness_ddc_handle_internal_absolute() {
  local pct
  pct=$(brightness_ddc_clamp_pct "$1")
  omarchy-brightness-display "${pct}%"
}

brightness_ddc_resolve_als_scale() {
  # shellcheck disable=SC1091
  source "${BRIGHTNESS_DDC_SCRIPT_DIR}/als-auto-tune.sh"
  als_resolve_scale "${1:-}" "${2:-auto}"
}

brightness_ddc_load_als_conf() {
  if [[ -f "$BRIGHTNESS_ALS_CONF" ]]; then
    # shellcheck disable=SC1090
    source "$BRIGHTNESS_ALS_CONF" 2>/dev/null || true
    # shellcheck disable=SC1091
    source "${BRIGHTNESS_DDC_SCRIPT_DIR}/als-auto-tune.sh"
    als_apply_auto_tune
  fi
}

brightness_ddc_read_lux() {
  local device scale raw
  device="$BRIGHTNESS_ALS_DEVICE_DEFAULT"
  scale="$BRIGHTNESS_ALS_SCALE_DEFAULT"

  brightness_ddc_load_als_conf
  [[ -n "${ALS_DEVICE:-}" ]] && device="$ALS_DEVICE"
  [[ -n "${ALS_SCALE:-}" ]] && scale="$ALS_SCALE"

  [[ -r "$device" ]] || {
    echo "0"
    return 1
  }
  scale=$(brightness_ddc_resolve_als_scale "$device" "$scale")
  raw=$(<"$device")
  awk -v r="$raw" -v s="$scale" 'BEGIN { printf "%.3f", r * s }'
}

brightness_ddc_lux_bucket() {
  local lux="$1"
  local buckets="${OVERRIDE_BUCKETS:-$BRIGHTNESS_ALS_BUCKETS_DEFAULT}"
  local range lo hi

  brightness_ddc_load_als_conf
  [[ -n "${OVERRIDE_BUCKETS:-}" ]] && buckets="$OVERRIDE_BUCKETS"

  for range in $buckets; do
    lo="${range%-*}"
    hi="${range#*-}"
    if awk -v l="$lux" -v a="$lo" -v b="$hi" 'BEGIN { exit !((l+0) >= (a+0) && (l+0) < (b+0)) }'; then
      echo "bucket_${range}"
      return 0
    fi
  done

  # Above last bucket high → last bucket
  local last
  last=$(awk '{print $NF}' <<<"$buckets")
  echo "bucket_${last}"
}

brightness_ddc_mark_manual_override() {
  local seconds="${MANUAL_OVERRIDE_SECONDS:-$BRIGHTNESS_ALS_MANUAL_SECONDS_DEFAULT}"
  brightness_ddc_load_als_conf
  [[ -n "${MANUAL_OVERRIDE_SECONDS:-}" ]] && seconds="$MANUAL_OVERRIDE_SECONDS"
  local until
  until=$(($(date +%s) + seconds))
  echo "$until" >"$BRIGHTNESS_ALS_MANUAL_STAMP"
}

brightness_ddc_record_override() {
  local clean_model="$1"
  local percent="$2"
  local lux bucket db tmp

  [[ "${BRIGHTNESS_DDC_FROM_ALS:-0}" == "1" ]] && return 0
  [[ -z "$clean_model" ]] && return 0

  lux=$(brightness_ddc_read_lux 2>/dev/null || echo "0")
  bucket=$(brightness_ddc_lux_bucket "$lux")
  db="${OVERRIDE_DB:-$BRIGHTNESS_ALS_OVERRIDE_DB}"
  if [[ -f "$BRIGHTNESS_ALS_CONF" ]]; then
    # shellcheck disable=SC1090
    source "$BRIGHTNESS_ALS_CONF" 2>/dev/null || true
    [[ -n "${OVERRIDE_DB:-}" ]] && db="$OVERRIDE_DB"
  fi

  mkdir -p "$(dirname "$db")"
  [[ -f "$db" ]] || echo '{}' >"$db"

  tmp=$(mktemp)
  if jq --arg b "$bucket" --arg m "$clean_model" --argjson p "$percent" \
    '.[$b] = ((.[$b] // {}) | .[$m] = $p)' "$db" >"$tmp" 2>/dev/null; then
    mv "$tmp" "$db"
  else
    rm -f "$tmp"
  fi

  brightness_ddc_mark_manual_override
}

# Apply calibration + offset to a base percent for a given monitor.
# When lux is provided and CALIB_* exists, interpolate between low/high points.
# Otherwise apply OFFSET_* to base_pct.
brightness_ddc_calibrated_percent() {
  local clean_model="$1"
  local base_pct="$2"
  local lux="${3:-}"
  local calib offset result

  calib="${BRIGHTNESS_DDC_CALIB[$clean_model]:-}"
  offset="${BRIGHTNESS_DDC_OFFSETS[$clean_model]:-0}"

  if [[ -n "$calib" && -n "$lux" ]]; then
    local low_lux low_pct high_lux high_pct
    # shellcheck disable=SC2086
    eval "$calib"
    low_lux="${low_lux:-0}"
    low_pct="${low_pct:-$base_pct}"
    high_lux="${high_lux:-100}"
    high_pct="${high_pct:-$base_pct}"

    result=$(awk -v lux="$lux" -v lo="$low_lux" -v lp="$low_pct" -v hi="$high_lux" -v hp="$high_pct" 'BEGIN {
      if (hi == lo) { print int(lp + 0.5); exit }
      if (lux <= lo) { print int(lp + 0.5); exit }
      if (lux >= hi) { print int(hp + 0.5); exit }
      t = (lux - lo) / (hi - lo)
      print int(lp + t * (hp - lp) + 0.5)
    }')
  else
    result=$((base_pct + offset))
  fi

  # Still apply offset on top of calib if both set
  if [[ -n "$calib" && -n "$lux" && -n "${BRIGHTNESS_DDC_OFFSETS[$clean_model]:-}" ]]; then
    result=$((result + offset))
  fi

  brightness_ddc_clamp_pct "$result"
}

brightness_ddc_set_monitor_absolute() {
  local name="$1" model="$2" serial="$3" pct="$4"
  local clean_model max new

  pct=$(brightness_ddc_clamp_pct "$pct")
  clean_model=$(brightness_ddc_clean_model "$model")

  if [[ "$name" =~ ^(eDP|DSI)- ]]; then
    brightness_ddc_handle_internal_absolute "$pct"
    # Cache internal as percent on 0-100 scale
    BRIGHTNESS_DDC_CUR[$clean_model]="$pct"
    BRIGHTNESS_DDC_MAX[$clean_model]=100
    brightness_ddc_save_file_cache "$clean_model"
    brightness_ddc_record_override "$clean_model" "$pct"
    return 0
  fi

  brightness_ddc_build_args "$model" "$serial" "$clean_model"
  brightness_ddc_load_file_cache "$clean_model"
  brightness_ddc_seed_max "$clean_model"
  max="${BRIGHTNESS_DDC_MAX[$clean_model]:-100}"
  new=$((pct * max / 100))
  ((new < BRIGHTNESS_DDC_MIN_VALUE)) && new=$BRIGHTNESS_DDC_MIN_VALUE
  ((new > max)) && new=$max

  BRIGHTNESS_DDC_CUR[$clean_model]="$new"
  brightness_ddc_save_file_cache "$clean_model"
  brightness_ddc_apply_ddc "set" 0 "$new"
  brightness_ddc_record_override "$clean_model" "$pct"
}

brightness_ddc_set_focused() {
  local pct="$1"
  local focused_monitor model serial

  if [[ -z "${BRIGHTNESS_DDC_DAEMON_STARTED:-}" ]]; then
    brightness_ddc_load_config
    mkdir -p "$BRIGHTNESS_DDC_CACHE_DIR"
  fi

  pct=$(brightness_ddc_clamp_pct "$pct")
  IFS=$'\t' read -r focused_monitor model serial < <(
    hyprctl monitors -j | jq -r '.[] | select(.focused) | [.name, .model, .serial] | @tsv'
  )

  brightness_ddc_set_monitor_absolute "$focused_monitor" "$model" "$serial" "$pct"
  brightness_ddc_show_osd "$pct"
}

brightness_ddc_override_for() {
  local clean_model="$1"
  local lux="$2"
  local bucket db val

  db="${OVERRIDE_DB:-$BRIGHTNESS_ALS_OVERRIDE_DB}"
  if [[ -f "$BRIGHTNESS_ALS_CONF" ]]; then
    # shellcheck disable=SC1090
    source "$BRIGHTNESS_ALS_CONF" 2>/dev/null || true
    [[ -n "${OVERRIDE_DB:-}" ]] && db="$OVERRIDE_DB"
  fi
  [[ -f "$db" ]] || return 1

  bucket=$(brightness_ddc_lux_bucket "$lux")
  val=$(jq -r --arg b "$bucket" --arg m "$clean_model" '.[$b][$m] // empty' "$db" 2>/dev/null)
  [[ -n "$val" && "$val" != "null" ]] || return 1
  echo "$val"
}

brightness_ddc_set_all() {
  local base_pct="$1"
  local mode="${2:-}" # empty | auto
  local name model serial clean_model pct lux="" ov

  if [[ -z "${BRIGHTNESS_DDC_DAEMON_STARTED:-}" ]]; then
    brightness_ddc_load_config
    mkdir -p "$BRIGHTNESS_DDC_CACHE_DIR"
  fi

  base_pct=$(brightness_ddc_clamp_pct "$base_pct")
  if [[ "$mode" == "auto" || "${BRIGHTNESS_DDC_FROM_ALS:-0}" == "1" ]]; then
    lux=$(brightness_ddc_read_lux 2>/dev/null || echo "0")
  fi

  while IFS=$'\t' read -r name model serial; do
    [[ -z "$name" ]] && continue
    clean_model=$(brightness_ddc_clean_model "$model")

    pct=""
    if [[ -n "$lux" ]] && ov=$(brightness_ddc_override_for "$clean_model" "$lux"); then
      pct="$ov"
    elif [[ "$mode" == "auto" ]]; then
      pct=$(brightness_ddc_calibrated_percent "$clean_model" "$base_pct" "$lux")
    else
      pct=$(brightness_ddc_calibrated_percent "$clean_model" "$base_pct" "")
    fi
    brightness_ddc_set_monitor_absolute "$name" "$model" "$serial" "$pct"
  done < <(hyprctl monitors -j | jq -r '.[] | [.name, .model, .serial] | @tsv')

  brightness_ddc_show_osd "$base_pct"
}

brightness_ddc_adjust() {
  local action="$1"
  local focused_monitor model serial clean_model cur max new percent step

  case "$action" in
    raise|lower|raise-precise|lower-precise|max|min) ;;
    *) return 1 ;;
  esac

  if [[ -z "${BRIGHTNESS_DDC_DAEMON_STARTED:-}" ]]; then
    brightness_ddc_load_config
    mkdir -p "$BRIGHTNESS_DDC_CACHE_DIR"
  fi

  IFS=$'\t' read -r focused_monitor model serial < <(
    hyprctl monitors -j | jq -r '.[] | select(.focused) | [.name, .model, .serial] | @tsv'
  )

  if [[ "$focused_monitor" =~ ^(eDP|DSI)- ]]; then
    brightness_ddc_handle_internal "$action"
    # Approximate percent for learning
    local device current
    device="$(ls -1 /sys/class/backlight 2>/dev/null | head -n1)"
    current=$(brightnessctl -d "$device" -m 2>/dev/null | cut -d',' -f4 | tr -d '%')
    [[ -n "$current" ]] && brightness_ddc_record_override "$(brightness_ddc_clean_model "$model")" "$current"
    return 0
  fi

  clean_model=$(brightness_ddc_clean_model "$model")
  brightness_ddc_build_args "$model" "$serial" "$clean_model"
  brightness_ddc_load_file_cache "$clean_model"
  brightness_ddc_seed_max "$clean_model"

  cur="${BRIGHTNESS_DDC_CUR[$clean_model]:-50}"
  max="${BRIGHTNESS_DDC_MAX[$clean_model]:-100}"

  case "$action" in
    raise)
      step=$BRIGHTNESS_DDC_STEP
      new=$((cur + step))
      ;;
    lower)
      step=$BRIGHTNESS_DDC_STEP
      new=$((cur - step))
      ;;
    raise-precise)
      step=$BRIGHTNESS_DDC_PRECISE_STEP
      new=$((cur + step))
      ;;
    lower-precise)
      step=$BRIGHTNESS_DDC_PRECISE_STEP
      new=$((cur - step))
      ;;
    max)
      step=0
      new=$max
      ;;
    min)
      step=0
      new=$BRIGHTNESS_DDC_MIN_VALUE
      ;;
  esac

  ((new > max)) && new=$max
  ((new < 0)) && new=0

  BRIGHTNESS_DDC_CUR[$clean_model]="$new"
  brightness_ddc_save_file_cache "$clean_model"

  percent=$((new * 100 / max))
  brightness_ddc_apply_ddc "$action" "$step" "$new"
  brightness_ddc_show_osd "$percent"
  brightness_ddc_record_override "$clean_model" "$percent"
}

brightness_ddc_sync_focused() {
  local focused_monitor model serial clean_model

  [[ -z "${BRIGHTNESS_DDC_DAEMON_STARTED:-}" ]] && brightness_ddc_load_config
  IFS=$'\t' read -r focused_monitor model serial < <(
    hyprctl monitors -j | jq -r '.[] | select(.focused) | [.name, .model, .serial] | @tsv'
  )

  [[ "$focused_monitor" =~ ^(eDP|DSI)- ]] && return 0

  clean_model=$(brightness_ddc_clean_model "$model")
  brightness_ddc_build_args "$model" "$serial" "$clean_model"
  brightness_ddc_sync_monitor "$clean_model"
}

brightness_ddc_sync_all_configured() {
  local clean_model display_num

  brightness_ddc_load_config
  for clean_model in "${!BRIGHTNESS_DDC_DISPLAY_FALLBACKS[@]}"; do
    display_num="${BRIGHTNESS_DDC_DISPLAY_FALLBACKS[$clean_model]}"
    BRIGHTNESS_DDC_ARGS=("${BRIGHTNESS_DDC_FLAGS[@]}" --display "$display_num")
    brightness_ddc_sync_monitor "$clean_model"
  done
}
