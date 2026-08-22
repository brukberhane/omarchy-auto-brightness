# Auto Brightness for Omarchy

Ambient-light auto brightness for **all** displays (internal + external DDC via stock `omarchy-brightness-display`). Lux-bucket learning from brightness keys, manual override pause, and `SUPER+SHIFT+F7` toggle.

The ALS daemon runs as a **systemd user service** — independent of the bar widget. Remove the widget from the bar anytime; auto brightness keeps running until you uninstall or toggle off.

## Requirements

- Omarchy 4.x on Hyprland
- IIO ambient light sensor (configure `ALS_DEVICE` if non-default)
- `hyprctl`, `jq`, `awk`, `omarchy-brightness-display`
- Optional custom DDC path: `ddcutil`, `socat`

## Install

```bash
omarchy plugin install https://github.com/brukberhane/omarchy-auto-brightness --enable
```

On first load the plugin bootstraps:

1. Symlinks `omarchy-auto-brightness` into `~/.local/bin`
2. Copies default config to `~/.config/omarchy/auto-brightness/` if missing
3. Writes `hypr-brightness-als.service` (+ DDC unit)
4. Installs Hypr keybinds (XF86 learn wrapper + `SUPER+SHIFT+F7`)
5. Enables and starts services

Place the widget (if not done during enable):

```sh
omarchy bar move io.github.brukb.auto-brightness --section right
```

## Bar panel

- **Enabled / disabled** state
- **Ambient lux** and curve target %
- **Internal panel** brightness
- **Manual pause** countdown after keypress
- **Enable / Disable** and **Restart** actions

Settings:

| Setting | Effect |
|---------|--------|
| Status refresh | How often the bar polls while the panel is closed |
| Panel live refresh | How often lux and brightness update while the panel is open |
| Hide bar icon while ALS is off | Hides widget only; daemon still runs |

## Configuration

`~/.config/omarchy/auto-brightness/auto-brightness.conf`

Most tuning keys default to `auto` and are resolved at runtime from sysfs:

| Signal | Source | Effect |
|--------|--------|--------|
| Sensor scale | `in_illuminance_scale` next to `ALS_DEVICE` | Converts raw ALS → lux/units |
| Sensor class | scale ≥ 0.01 → raw-units; else SI lux | Threshold + bucket sizing |
| Panel class | internal `backlight/max_brightness` | Brightness curve shape |

Inspect what the plugin chose:

```sh
omarchy-auto-brightness tune
omarchy-auto-brightness tune --json
```

Override any auto value explicitly in the config file.

| Key | Default | Purpose |
|-----|---------|---------|
| `ALS_SCALE` | `auto` | Raw → lux multiplier; `auto` reads kernel scale |
| `LUX_CHANGE_THRESHOLD` | `auto` | Min lux delta before re-applying |
| `LUX_TO_BRIGHTNESS` | `auto` | Lux → % mapping curve |
| `OVERRIDE_BUCKETS` | `auto` | Lux buckets for learned overrides |
| `MANUAL_OVERRIDE_SECONDS` | `15` | Pause after manual brightness keys |
| `POLL_SECONDS` | `5` | ALS poll interval |
| `ENABLE_ON_BATTERY` | `true` | Run while discharging |
| `BRIGHTNESS_BACKEND` | `omarchy` | `omarchy`, `custom`, or `auto` |

Learned overrides: `~/.config/omarchy/auto-brightness/auto-brightness-overrides.json`

DDC calibration (custom backend): `~/.config/omarchy/auto-brightness/brightness-ddc.conf`

## CLI

```sh
omarchy-auto-brightness status
omarchy-auto-brightness status --json
omarchy-auto-brightness toggle
omarchy-auto-brightness restart [als|ddc|all]
omarchy-auto-brightness install [--als-only]
omarchy-auto-brightness uninstall [--purge] [--remove-plugin]
```

## Systemd

```sh
systemctl --user status hypr-brightness-als.service
journalctl --user -u hypr-brightness-als.service -f
```

## Remove

```sh
omarchy-auto-brightness uninstall --remove-plugin
```

Add `--purge` to delete config under `~/.config/omarchy/auto-brightness/`.

`omarchy plugin remove` alone deletes the plugin folder but leaves services and keybinds — always run `uninstall` first.

## License

MIT — see [LICENSE](LICENSE).
