# Desktop

## Where to change things

| Change | Source |
| --- | --- |
| Monitors, scale and placement | `hosts/<host>/monitors.nix` ([pangu](../hosts/pangu/monitors.nix), [fuxi](../hosts/fuxi/monitors.nix)) |
| Boot splash and session greeter | [modules/nixos/desktop/boot.nix](../modules/nixos/desktop/boot.nix), [hyprland.nix](../modules/nixos/desktop/hyprland.nix) |
| Input, layout defaults, tearing and default applications | `mySystem` options in the host configuration |
| Keybindings, window rules and layout behaviour | Pangu `hyprland/pangu`, configured through the local Hyprland adapter |
| Shell controls and visual components | Pangu `shell/modules` |
| Shell defaults and JSON schema | Pangu `shell/config/Config.qml` |
| Shell dependencies and build checks | Pangu `nix/package/default.nix` |

The standalone [Pangu repository](https://github.com/jesperls/Pangu-Shell) owns
the shell, its Hyprland integration and reusable Nix modules. This configuration enables its
optional desktop preset and supplies the existing monitors, applications and
desktop preferences.

Home Manager writes `~/.config/hypr/hyprland.lua` and
`~/.config/hypr/pangu/generated.lua`. The first contains monitors, workspace
rules and cursor environment, then loads `pangu.init`. The second exports Nix
values to Pangu's Lua files. Edit their sources in the Pangu checkout rather
than either generated file.

Pangu controls gaps, borders, rounding, blur, shadows and wallpaper colours.
It writes `~/.local/share/pangu/{hyprland,macros,gamemode,hypr-layout-state}.lua`,
which the Lua configuration loads. `settings.lua` and Pangu both configure
Hyprland's `general` section, but write different keys. Keep those keys
separate when adding a setting.

Home Manager selects fonts, cursor and GTK/Qt theme names. Pangu generates
the desktop palette with matugen and writes toolkit/app exports (`~/.cache/pangu/{gtk.css,kitty.conf,firefox.css,firefox-content.css}`, `~/.config/qt{5,6}ct/colors/pangu.conf`, `~/.config/vesktop/themes/pangu.css`, `~/.config/luciole/colors.toml`, `~/.config/klang/themes/pangu.toml`; Pangu's Spicetify export is disabled in favor of static `spicetify-nix`). The managed GTK and Firefox stylesheets import
their corresponding `~/.cache/pangu/` files; palette updates rewrite those cache files. Desktop hosts get [filemanager.nix](../modules/nixos/programs/filemanager.nix) through the desktop bundle, using [Luciole](https://github.com/noctalia-dev/luciole) as the default file manager, archive browser, and XDG `FileChooser` portal (`luciole` with `gtk` fallback), and [klang.nix](../modules/home-manager/desktop/klang.nix) for the [Klang](https://github.com/flyewic/klang) PipeWire routing and inline DSP stack (`klangd`, `klang`, `klang-gui`), which Pangu talks to directly over `$XDG_RUNTIME_DIR/klang/{control,telemetry}.sock`.

## Persistent settings

The shell reads and rewrites `~/.config/pangu/config/*.json`. These are mutable
files, not Nix store symlinks. Missing keys use the defaults in `Config.qml`.
The paths shown here use the usual XDG defaults; the shell respects overrides.

An optional `mySystem.desktop.shell.settings` value is merged into those files
before every service start. For example, inside a NixOS configuration:

```nix
mySystem.desktop.shell.settings = {
  system.ocr.spa = false;
};
```

Only the specified keys are overwritten; sibling settings survive. The shell UI
receives the overridden key paths via `PANGU_NIX_OVERRIDES` and marks them as
managed by Nix. Removing a Nix override leaves its last saved value in the JSON.
No current host uses this override channel.

`~/.local/share/pangu` also holds persistent shell state, while
`~/.cache/pangu` holds generated palettes and caches. Idle and audio-visualizer
configs live under `$XDG_RUNTIME_DIR/pangu`. The separate
`$XDG_RUNTIME_DIR/pangu-session-started` marker prevents service restarts from
being treated as a fresh login by the lockscreen.

## Running and debugging

`greetd` starts the Hyprland session on `tty1` after Plymouth exits, autologging
in when `mySystem.system.autoLogin` is enabled and falling back to `tuigreet`
otherwise. Pangu runs as `pangu.service` under the user manager, tied to
`hyprland-session.target`. The `pangu` wrapper supplies Quickshell, QML imports
and external tools; running the QML directly skips that setup.

```sh
systemctl --user status pangu.service
journalctl --user -u pangu.service -b -n 100 --no-pager
hyprctl configerrors
pangu help
```

Use `pangu run launcher`, `pangu run dashboard` or `pangu lock` to exercise
controls. `pangu reload` restarts the service using its installed package.
Commit and push shell edits to the Pangu repository, run
`nix flake update pangu-shell` here, then rebuild and activate the configuration.
The GitHub input is pinned to a commit; editing a local checkout alone does not
change the installed shell.
For development without activation, use `nix run .#dev` in the Pangu checkout
after stopping the installed service.

Sunshine's user service forces `capture=wlr` through a command-line override
to use Hyprland's direct capture protocol without portal selection dialogs.
It runs without `CAP_SYS_ADMIN`; other settings and applications remain
editable in Sunshine's web UI and persist under `~/.config/sunshine`.

For a package build without activation:

```sh
nix build .#pangu
```

The package compiles `.frag` and `.vert` shader sources into `.qsb` files.
Those outputs are not committed. To prepare shaders for running QML from a
checkout, use the flake's Qt tools:

```sh
cd <pangu-shell-checkout>
nix develop -c bash scripts/rebake-shaders.sh
```

Most external commands are pinned in the wrapper's `runtimeInputs`. Add new
dependencies there. `nvidia-smi` comes from the system driver; optional
Klang (`klang-gui`) and pywal integrations use the session PATH.

## Changing shell code

Pangu's `shell/shell.qml` starts the services and creates surfaces
per screen. `UnifiedShellPanel` assembles the bar, notch, dock and frame.
Backends live in `modules/services`; UI components consume them. `Config`
contains settings and must not import services. Hyprland access goes through
`Compositor.qml`, and paths through `config/Paths.qml`.

Use `ConfigFile` for adapter-shaped JSON, `JsonStore` for dynamic-key JSON and
`GeneratedFile` for generated text. The latter reports completion after the
latest output is written, so consumers can reload safely.

Settings panels use `Config.snapshot`/`restore` and
`Config.beginEdit`/`save`/`endEdit` to support Apply and Discard. Drafting pauses
autosave for whole files: keep one drafting owner per file. The `system`
section is excluded from shell drafts so OCR changes save immediately.

When adding a searchable setting, update both its adapter and
`SettingsIndex.qml`. Shell and reusable-module tests live in the Pangu checkout;
host configuration tests live in [tests](../tests).
