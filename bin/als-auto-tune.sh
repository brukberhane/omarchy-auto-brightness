#!/usr/bin/env bash
# Shared ALS auto-tuning from kernel sensor scale + internal panel backlight.
# No hardware profiles — reads sysfs and picks curve/threshold/buckets.
set -euo pipefail

als_resolve_scale() {
  local device="${1:-/sys/bus/iio/devices/iio:device0/in_illuminance_raw}"
  local configured="${2:-auto}"
  local scale_file scale
  if [[ -n "$configured" && "${configured,,}" != "auto" ]]; then
    printf '%s\n' "$configured"
    return 0
  fi
  scale_file="$(dirname "$device")/in_illuminance_scale"
  if [[ -r "$scale_file" ]]; then
    scale=$(<"$scale_file")
    scale="${scale%%$'\n'*}"
    if [[ "$scale" =~ ^[0-9]+([.][0-9]*)?([eE][+-]?[0-9]+)?$ ]]; then
      printf '%s\n' "$scale"
      return 0
    fi
  fi
  printf '1\n'
}

als_internal_backlight_max() {
  local path max=0 candidate
  for path in /sys/class/backlight/intel_backlight/max_brightness \
    /sys/class/backlight/amdgpu_bl0/max_brightness \
    /sys/class/backlight/*backlight*/max_brightness \
    /sys/class/backlight/*/max_brightness; do
    [[ -r "$path" ]] || continue
    candidate=$(<"$path")
    [[ "$candidate" =~ ^[0-9]+$ ]] || continue
    ((candidate > max)) && max="$candidate"
  done
  printf '%s\n' "$max"
}

# raw-units: scale >= 0.01 (e.g. Apple T2 HID, scale 1.0)
# si-lux:    scale < 0.01 (typical IIO lux conversion)
als_sensor_class() {
  local scale="$1"
  awk -v s="$scale" 'BEGIN { print (s >= 0.01) ? "raw-units" : "si-lux" }'
}

# High max_brightness + raw-units → non-linear panel PWM (needs very low % indoors).
als_panel_class() {
  local scale="$1" backlight_max="$2"
  local sensor
  sensor=$(als_sensor_class "$scale")
  if [[ "$sensor" == "raw-units" && "$backlight_max" -ge 1024 ]]; then
    echo "high-range-dim"
    return 0
  fi
  if [[ "$sensor" == "si-lux" ]]; then
    echo "standard-lux"
    return 0
  fi
  echo "raw-units-moderate"
}

als_default_lux_threshold() {
  local scale="$1"
  local sensor
  sensor=$(als_sensor_class "$scale")
  if [[ "$sensor" == "raw-units" ]]; then
    awk -v s="$scale" 'BEGIN { t = (s >= 1) ? 80 : 80 * s; if (t < 1) t = 1; printf "%.3f", t }'
  else
    echo "0.5"
  fi
}

als_default_buckets() {
  local scale="$1" panel="$2"
  case "$panel" in
  high-range-dim)
    echo "0-50 50-200 200-500 500-1000 1000-2000 2000-4000 4000-8000 8000-15000"
    ;;
  raw-units-moderate)
    awk -v s="$scale" 'BEGIN {
      m = (s >= 1) ? 15000 : 15000 * s
      if (m < 500) m = 500
      printf "0-%.0f %.0f-%.0f %.0f-%.0f %.0f-%.0f %.0f-%.0f\n",
        m*0.003, m*0.003, m*0.01, m*0.01, m*0.05, m*0.05, m*0.15, m*0.15, m
    }'
    ;;
  *)
    echo "0-3 3-10 10-50 50-150 150-500"
    ;;
  esac
}

als_default_curve() {
  local scale="$1" panel="$2"
  case "$panel" in
  high-range-dim)
    echo "0:4 50:5 200:6 500:8 1000:10 2000:12 4000:20 8000:38 15000:60 30000:100"
    ;;
  raw-units-moderate)
    echo "0:8 100:15 500:25 2000:40 8000:70 15000:100"
    ;;
  *)
    echo "0:5 3:20 10:40 50:60 150:80 500:100"
    ;;
  esac
}

als_default_manual_pause() {
  local panel="$1"
  if [[ "$panel" == "high-range-dim" ]]; then
    echo "300"
  else
    echo "15"
  fi
}

# Apply auto values for keys set to "auto" or left empty in the environment.
# Expects ALS_DEVICE and optional ALS_SCALE, LUX_CHANGE_THRESHOLD, etc. in caller scope.
als_apply_auto_tune() {
  local scale backlight_max panel

  scale=$(als_resolve_scale "${ALS_DEVICE:-/sys/bus/iio/devices/iio:device0/in_illuminance_raw}" "${ALS_SCALE:-auto}")
  backlight_max=$(als_internal_backlight_max)
  panel=$(als_panel_class "$scale" "$backlight_max")

  if [[ -z "${LUX_CHANGE_THRESHOLD:-}" || "${LUX_CHANGE_THRESHOLD,,}" == "auto" ]]; then
    LUX_CHANGE_THRESHOLD=$(als_default_lux_threshold "$scale")
  fi
  if [[ -z "${LUX_TO_BRIGHTNESS:-}" || "${LUX_TO_BRIGHTNESS,,}" == "auto" ]]; then
    LUX_TO_BRIGHTNESS=$(als_default_curve "$scale" "$panel")
  fi
  if [[ -z "${OVERRIDE_BUCKETS:-}" || "${OVERRIDE_BUCKETS,,}" == "auto" ]]; then
    OVERRIDE_BUCKETS=$(als_default_buckets "$scale" "$panel")
  fi
  if [[ -z "${MANUAL_OVERRIDE_SECONDS:-}" || "${MANUAL_OVERRIDE_SECONDS,,}" == "auto" ]]; then
    MANUAL_OVERRIDE_SECONDS=$(als_default_manual_pause "$panel")
  fi

  export LUX_CHANGE_THRESHOLD LUX_TO_BRIGHTNESS OVERRIDE_BUCKETS MANUAL_OVERRIDE_SECONDS
}

als_tune_status_json() {
  local device="${1:-/sys/bus/iio/devices/iio:device0/in_illuminance_raw}"
  local configured_scale="${2:-auto}"
  local scale backlight_max sensor panel

  scale=$(als_resolve_scale "$device" "$configured_scale")
  backlight_max=$(als_internal_backlight_max)
  sensor=$(als_sensor_class "$scale")
  panel=$(als_panel_class "$scale" "$backlight_max")

  jq -n \
    --arg device "$device" \
    --argjson scale "$scale" \
    --arg sensorClass "$sensor" \
    --arg panelClass "$panel" \
    --argjson backlightMax "$backlight_max" \
    --arg luxThreshold "$(als_default_lux_threshold "$scale")" \
    --arg buckets "$(als_default_buckets "$scale" "$panel")" \
    --arg curve "$(als_default_curve "$scale" "$panel")" \
    --argjson manualPauseSeconds "$(als_default_manual_pause "$panel")" \
    '{
      device: $device,
      scale: $scale,
      sensorClass: $sensorClass,
      panelClass: $panelClass,
      backlightMax: $backlightMax,
      luxThreshold: ($luxThreshold | tonumber),
      overrideBuckets: $buckets,
      luxToBrightness: $curve,
      manualPauseSeconds: $manualPauseSeconds
    }'
}
