# nixos-config

NixOS and Home Manager for **pangu** (AMD/NVIDIA desktop), **fuxi** (Lenovo Yoga
Slim 7x Snapdragon X Elite `aarch64-linux` laptop), and **gonggong** (headless
Intel server). Pangu also names the desktop's Quickshell shell.

## Use

Run these from the checkout:

```sh
nix flake check
nix build --no-link .#checks.x86_64-linux.pangu-system
```

The first command evaluates and builds all checks for the current platform
(including `pangu-system` and `gonggong-system` on `x86_64-linux`). The second
builds just the desktop system. Neither activates it. For evaluation across all
platforms without builds, use `nix flake check --no-build --all-systems`.

The configured zsh aliases use `$FLAKE`, set from `mySystem.paths.repoRoot`:

| Command | Action |
| --- | --- |
| `snis` | Build and switch |
| `snub` | Build for the next boot |
| `snus` | Update inputs, build and switch |
| `nfu` | Update inputs in the checkout |
| `snuf` | Clean generations, keeping `mySystem.system.keepGenerations` |

All hosts run the `linuxPackages_latest` kernel; kernel changes take effect
after rebooting.

## Working on the config

- [Configuration](docs/configuration.md): where changes belong and how hosts are assembled.
- [Desktop](docs/desktop.md): Hyprland, Pangu settings, development and debugging.

Pangu lives in the separate [Pangu-Shell repository](https://github.com/jesperls/Pangu-Shell),
consumed through the pinned GitHub input in `flake.nix`. Commit and push shell
changes there, then run `nix flake update pangu-shell` here before rebuilding.
Its README documents standalone installation and development.
