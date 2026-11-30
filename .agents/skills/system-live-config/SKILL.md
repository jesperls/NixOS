---
name: system-live-config
description: >-
  Guides live mutable desktop and audio adjustments on Pangu/Fuxi (Pangu-Shell
  runtime JSON configs, Hyprland live verification, EasyEffects EQ presets,
  PipeWire/WirePlumber hardware diagnostics, and fast non-disruptive activation
  via nh os switch). Use whenever changing live desktop settings, audio EQ,
  headset/USB audio support, or applying system changes cleanly.
---

# Live Desktop, Audio & Activation Runbook

## 1. Choose the Right Layer (Fastest Clean Path)

| Request Type | Target Layer | Rebuild Needed? |
| --- | --- | --- |
| Window rounding, gaps, borders, blur, shadows, bar, dock, notch, OSD, workspaces, theme toggles | `~/.config/pangu/config/*.json` | **No** — Pangu `ConfigFile.qml` watches files (`watchChanges: true`) and reloads Hyprland automatically |
| Pinning a Pangu setting declaratively in Nix | `mySystem.desktop.shell.settings` in `hosts/<host>/configuration.nix` | Yes (`nh os switch`) — locks the key in Pangu UI via `PANGU_NIX_OVERRIDES` |
| Audio EQ / DSP preset for a headset or speaker | `~/.local/share/easyeffects/{output,input}/<Name>.json` + `easyeffects -l "<Name>"` | **No** — loads live immediately |
| Adding a package, HM program, MIME handler, alias, keybind, service, or udev/WirePlumber rule | `nixos-config` (`hosts/<host>/...` or `modules/...`) | Yes (`nh os switch "$FLAKE"`) |
| Shell QML widgets, shaders, Hyprland Lua logic, reusable Pangu modules | `/home/jesperls/Source/Pangu-Shell` then `nix flake update pangu-shell` | Yes (test in Pangu first, never commit local flake paths) |

## 2. Pangu-Shell Runtime JSON (`~/.config/pangu/config/`)

- Key files:
  - `compositor.json`: `rounding`, `syncRoundness`, `gapsIn`, `gapsOut`, `borderSize`, `borderAngle`, `activeBorderColor`, `inactiveBorderColor`, `blur*`, `shadow*`, `floatingShadowOnly`.
  - `theme.json`: `roundness`, `font`, `fontSize`, `monoFont`, `oledMode`, `lightMode`, `dynamicColors`, `enableCorners`, `specularRim`, `exports`.
  - `bar.json`, `dock.json`, `notch.json`, `osd.json`, `overview.json`, `dashboard.json`, `launcher.json`, `lockscreen.json`, `performance.json`, `system.json`, `workspaces.json`, `tablet.json`, `macros.json`, `weather.json`.
- **Rounding trap**: `CompositorTheme.qml` evaluates `compositor.syncRoundness ? theme.roundness : compositor.rounding`. `syncRoundness` defaults to `false` when omitted from `compositor.json`, so `compositor.rounding` directly controls window rounding unless `syncRoundness` is explicitly `true`.
- **Atomic writes**: Write updated JSON to a temporary file in `~/.config/pangu/config/` and `os.replace()` it onto the target file so `FileView` never reads a half-written file.
- **Live verification**:
  ```sh
  hyprctl getoption decoration:rounding
  hyprctl configerrors
  journalctl --user -u pangu.service -b -n 30 --no-pager
  ```
  If Hyprland did not pick up the regenerated `~/.local/share/pangu/hyprland.lua` within ~1s, inspect `journalctl --user -u pangu.service`; do **not** restart Hyprland.

## 3. EasyEffects & PipeWire Audio

- Inspect the active output/input device before creating presets:
  ```sh
  wpctl inspect @DEFAULT_AUDIO_SINK@
  wpctl status
  easyeffects -s
  easyeffects -p
  ```
- Presets live in `~/.local/share/easyeffects/output/*.json` and `~/.local/share/easyeffects/input/*.json`.
- **Match installed schema**: Always read an existing preset (for example `~/.local/share/easyeffects/output/A50.json` or `QuartetBass.json`) before creating a new one so plugin IDs (`equalizer#0`), filter modes (`APO (DR)`), `plugins_order`, and `left`/`right` band keys match the installed Qt6 EasyEffects version.
- **Prevent clipping**: Set `equalizer#0.input-gain` negative by at least the peak positive boost across bands (or include a limiter).
- **Apply & verify live**:
  ```sh
  easyeffects -l "<PresetName>"
  easyeffects -s
  systemctl --user is-active easyeffects.service
  ```
- Remember Pangu's `system.json` has `audio.autoSwitchPresets: true`; EasyEffects autoload files live under `~/.local/share/easyeffects/autoload/`.

## 4. Hardware, USB & WirePlumber Support

- Diagnose live hardware first:
  ```sh
  lsusb
  wpctl status
  pactl list cards
  udevadm info -q property -n /dev/...
  ```
- Host-specific audio/udev rules live in `hosts/<host>/audio.nix` (see `hosts/pangu/audio.nix` for Logitech A50 Gen 5 and Focusrite Scarlett 2i2 patterns: `91-usb-audio.rules`, `services.pipewire.wireplumber.extraConfig."51-usb-audio"`).
- Reusable hardware support shared across hosts belongs in `modules/nixos/hardware/<name>.nix`.
- After `nh os switch "$FLAKE"`, reload udev rules safely (`sudo udevadm control --reload-rules && sudo udevadm trigger --subsystem-match=usb --action=change` or targeted device) and restart user `wireplumber.service` only if needed for audio rules.

## 5. Fast, Non-Disruptive Verification & Activation

- **Never** restart `Hyprland`, `greetd`, or `systemd-logind`, and never log out or reboot the user.
- For Nix changes on the current host (when apply mode is enabled):
  1. `nix fmt` (and verify `nix fmt -- --ci`).
  2. For simple package/single-host edits: `nh os switch "$FLAKE"` builds, prints the `nvd` package diff, and switches cleanly.
  3. For multi-file, module, desktop, or cross-host edits: run targeted flake checks (`nix flake check -L` or relevant `.#checks.<system>.*`) before or alongside `nh os switch "$FLAKE"`.
  4. Verify the final result end-to-end (`command -v <bin>`, `systemctl status`, `hyprctl configerrors`, etc.). If anything fails, debug and fix it before finishing.
