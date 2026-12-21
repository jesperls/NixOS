# Load-Bearing Traps & Hardware Invariants

Do **not** delete these during cleanup passes unless the underlying hardware, kernel, or upstream architecture has changed and been verified live.

## Audio & PipeWire
- **PipeWire X11 bell disabled** (`modules/nixos/services/audio.nix`): `"module.x11.bell" = false` prevents `mod.x11-bell` from segfaulting PipeWire when Xwayland exits.
- **WebRTC / Chromium Pulse regex** (`modules/nixos/services/audio.nix`): Anchored `~^(WEBRTC VoiceEngine|Chromium.*)$` forces 512/48000 quantum so voice streams do not underrun.
- **Focusrite Scarlett 2i2 4th Gen & Logitech A50** (`hosts/pangu/audio.nix`):
  - Udev rule `91-usb-audio.rules` forces `ATTR{power/control}="on"` on PCI xHCI controllers, USB root hubs, Focusrite (`1235`), Logitech A50 (`046d:0b1c`), Realtek USB hub (`0bda:5411`), Insta360 Link 2 (`2e1a:4c04`), and MT7922 Bluetooth (`13d3:3614`), and sets `ACP_PROFILE_SET="usb-gaming-headset.conf"` on A50 Gen 5.
  - WirePlumber matches both `node.name` and `alsa.long_card_name` on Focusrite (needed to catch UCM SplitPCM's internal `alsa_input.hw_Gen_0` node), sets `api.alsa.headroom = 512` on Focusrite, disables ALSA batch mode (`api.alsa.disable-batch = true`) on A50 outputs, sets `session.suspend-timeout-seconds = 0`, and enables `device.recover-on-error = true`.

## NVIDIA & Wayland
- **Suspend VRAM temp path** (`modules/nixos/hardware/nvidia.nix`): `NVreg_TemporaryFilePath=/var/tmp` is required because `/tmp` is `tmpfs` (50% RAM) and NVIDIA suspend/resume fails if VRAM backing fills `/tmp`.
- **Firefox VA-API on NVIDIA & Wayland session restore** (`modules/home-manager/programs/firefox.nix`): Scopes `MOZ_DISABLE_RDD_SANDBOX=1` to the Firefox wrapper when `mySystem.hardware.nvidia.enable` is true so `nvidia-vaapi-driver` can load inside the decoder process, and sets `browser.sessionstore.max_resumed_crashes = -1` because Wayland compositor teardown exits GTK before Firefox writes a clean shutdown checkpoint.
- **Sunshine Wayland capture** (`modules/nixos/services/sunshine.nix`): Forces `capture=wlr` on the `ExecStart` CLI with `capSysAdmin = false` so Hyprland direct capture works without portal prompts while keeping `~/.config/sunshine` editable via the web UI.

## Storage, Swap & Memory
- **Btrfs `/swap` subvolume** (`hosts/pangu/configuration.nix`): Swap lives at `/swap/swapfile` inside a dedicated subvolume (`mkswap-swap-swapfile` ordered `after = [ "systemd-remount-fs.service" ]`) so active swap never blocks root Btrfs snapshots.
- **zram + zswap exclusion** (`modules/nixos/core/boot.nix`): Passes `zswap.enabled=0` whenever `zram` is enabled to prevent double-compressing pages before hitting zram.
- **Desktop earlyoom swap threshold** (`hosts/pangu/configuration.nix`): Sets `freeSwapThreshold = 100` and `freeSwapKillThreshold = 100` so earlyoom sends both SIGTERM and SIGKILL on free RAM pressure without waiting for 40 GiB of disk swap to thrash.

## Devices, Permissions & Sandboxing
- **NuPhy HID udev ordering** (`hosts/pangu/configuration.nix`): `70-nuphy.rules` (`TAG+="uaccess"` for vendor `19f5`) must be numbered `< 73` so systemd's `73-seat-late.rules` applies active-seat ACLs without adding the user to the privileged `input` group.
- **miniDLNA supplementary groups** (`modules/nixos/services/dlna.nix`): `PrivateUsers = lib.mkForce false` is required because systemd user namespaces drop supplementary group `users`, breaking media directory access.
- **Hyprcursor extraction** (`modules/home-manager/desktop/theme.nix`): Repacks `bibata-cursors` into a native `hyprcursor` theme (`hyprcursorTheme`) so Hyprland uses crisp vector/native cursors matching `XCURSOR_THEME`.

## Desktop Apps & Emulators
- **Vesktop Vencord updates** (`modules/home-manager/programs/vesktop.nix`): Avoid `vencord.useSystem = true` with `autoUpdate = false`; Discord web rollouts frequently break older nixpkgs-pinned Vencord builds and render a blank window until Vencord updates.
- **Emulator wrappers** (`pkgs/emulators.nix`):
  - `melonds` & `xemu`: `SDL_JOYSTICK_HIDAPI=0` avoids duplicate/broken controller input under SDL HIDAPI.

## Snapdragon X Elite (`hosts/fuxi`, `aarch64-linux`)
- **`qcom_iris` blacklist override** (`hosts/fuxi/hardware.nix`): `x1e-nixos-config` blacklists `qcom_iris` for kernel 6.19; override with `lib.mkForce (lib.optional config.networking.nftables.enable "ip_tables")` so `qcom_iris` loads on 7.x without wiping nftables's `ip_tables` blacklist.
- **Spurious suspend wakeups** (`hosts/fuxi/hardware.nix`): Udev disables `power/wakeup` on the I2C touchpad (`1-002c`) and PCIe root ports (`0004:00:00.0`, `0006:00:00.0`) while keeping lid/power/keyboard wake.
- **MPV Iris VA-API / V4L2 M2M decode** (`hosts/fuxi/home.nix`, `hosts/fuxi/hardware.nix`, `pkgs/qcom-va-driver.nix`): Sets `programs.mpv.config.hwdec = "vaapi,v4l2m2m-copy,auto-safe"` backed by `pkgs.qcom-va-driver` and its patched `qcom_iris` out-of-tree module (`mkKernelModule`).
- **Custom Slim 7x DTB, EC, OV02C10 webcam & `v4l2-relayd`** (`hosts/fuxi/hardware.nix`, `hosts/fuxi/slim7x-dtb.dts`): Recompiles `x1e80100-lenovo-yoga-slim7x.dtb` with the `WooferRight` routing fix, upstream 7.4 `embedded-controller@76` (`qcom-hamoa-ec`) node, and OV02C10 camera nodes; overrides `LIBCAMERA_IPA_CONFIG_PATH` for libcamera 0.8's `softisp/` layout + black-level/CCM tuning; sets `LimitNPROC = "infinity"` on `v4l2-relayd-slim7x` (nixpkgs hardcodes `1`) with 180° flip so V4L2 apps see the sensor.
- **Yoga Slim 7x audio DSP, 4-ch mic & SoundWire power** (`hosts/fuxi/audio.nix`, `hosts/fuxi/hardware.nix`): Patches `alsa-ucm-conf` with `slim7xUcm` (`ALSA_CONFIG_UCM2`, including `CaptureChannels 4` because 2-ch capture returns `-EINVAL`), hides the raw speaker sink as `Audio/Sink/Internal`, maps DMIC channels to `FL`/`FR`/`AUX0`/`AUX1`, pins `power/control="on"` on SoundWire buses (`6ab0000.soundwire`, `6b10000.soundwire`) to avoid speaker detachment on runtime suspend, and runs a PipeWire `filter-chain` speaker DSP with `ExecStartPre` waiting on `pw-dump` to pin unity gain.
- **FEX-Emu binfmt & JIT** (`hosts/fuxi/fex.nix`): `wrapInterpreterInShell = false` is mandatory to preserve kernel `POCF` binfmt flags; `Multiblock=0` works around a FEX JIT instability on X1E.
