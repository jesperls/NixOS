{ pkgs, ... }:

let
  steamFex = pkgs.writeShellApplication {
    name = "steam-fex";
    runtimeInputs = with pkgs; [
      fex
      bubblewrap
      curl
      dpkg
      coreutils
      findutils
      gawk
      squashfuse
      erofs-utils
      fuse3
      jq
    ];
    text = ''
      set -euo pipefail

      FEX_CONFIG_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/fex-emu"
      FEX_DATA_DIR="''${XDG_DATA_HOME:-$HOME/.local/share}/fex-emu"
      ROOTFS_DIR="$FEX_DATA_DIR/RootFS"
      CONFIG_FILE="$FEX_CONFIG_DIR/Config.json"
      STEAM_DIR="$HOME/.local/share/steam-fex"

      mkdir -p "$FEX_CONFIG_DIR/AppConfig" "$ROOTFS_DIR"

      # Work around FEX #5336: Multiblock JIT intermittently crashes Chromium/CEF steamwebhelper.
      # Scoped to steamwebhelper only so games keep full Multiblock JIT speed.
      if [ ! -f "$FEX_CONFIG_DIR/AppConfig/steamwebhelper.json" ]; then
        cat > "$FEX_CONFIG_DIR/AppConfig/steamwebhelper.json" <<'EOF'
      {
        "Config": {
          "Multiblock": "0"
        }
      }
      EOF
      fi

      if [ -z "$(ls -A "$ROOTFS_DIR" 2>/dev/null)" ]; then
        echo "steam-fex: no FEX x86_64 RootFS found; launching FEXRootFSFetcher..."
        FEXRootFSFetcher -y -a --distro-name=ubuntu --distro-version=24.04 --distro-list-first
      fi

      if [ ! -f "$CONFIG_FILE" ] || ! jq -e '.Config.RootFS | length > 0' "$CONFIG_FILE" >/dev/null 2>&1; then
        rootfs_path=$(find "$ROOTFS_DIR" -mindepth 1 -maxdepth 1 -print -quit)
        if [ -z "$rootfs_path" ]; then
          echo "steam-fex: no RootFS image found in $ROOTFS_DIR" >&2
          exit 1
        fi
        rootfs_name=$(basename "$rootfs_path")
        printf '{\n  "Config": {\n    "RootFS": %s\n  }\n}\n' "$(jq -Rn --arg r "$rootfs_name" '$r')" > "$CONFIG_FILE"
      fi

      if [ ! -x "$STEAM_DIR/usr/bin/steam" ]; then
        echo "steam-fex: fetching Valve Steam bootstrap..."
        mkdir -p "$STEAM_DIR"
        deb=$(mktemp --suffix=.deb)
        trap 'rm -f "$deb"' EXIT
        curl -fL "https://cdn.fastly.steamstatic.com/client/installer/steam.deb" -o "$deb"
        dpkg-deb -x "$deb" "$STEAM_DIR"
        rm -f "$deb"
        trap - EXIT
      fi

      if [ ! -f "$HOME/.local/share/icons/hicolor/256x256/apps/steam.png" ] && [ -d "$STEAM_DIR/usr/share/icons/hicolor" ]; then
        mkdir -p "$HOME/.local/share/icons/hicolor"
        cp -rn "$STEAM_DIR/usr/share/icons/hicolor/." "$HOME/.local/share/icons/hicolor/" 2>/dev/null || true
      fi

      # Raise soft FD limit (host hard limit is 524288) for Chromium/CEF and Proton esync.
      ulimit -n 524288 2>/dev/null || true

      # Mount RootFS via FEXServer outside bwrap (PR_SET_NO_NEW_PRIVS blocks fusermount3),
      # then bind RootFS /usr onto host /usr so srt-bwrap and SteamRT3 pressure-vessel see FHS /usr/{bin,lib,share}.
      fex_sock="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$(id -u).FEXServer.Socket"
      if [ ! -S "$fex_sock" ]; then
        FEXServer -p 30 </dev/null >/dev/null 2>&1 || true
        for _ in $(seq 1 30); do
          [ -S "$fex_sock" ] && break
          sleep 0.1
        done
      fi
      FEXBash -c true

      rootfs_name=$(jq -r '.Config.RootFS' "$CONFIG_FILE")
      if [ -d "$ROOTFS_DIR/$rootfs_name" ]; then
        fex_mount="$ROOTFS_DIR/$rootfs_name"
      else
        mount_prefix="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/.FEXMount"
        fex_mount=$(awk -v pfx="$mount_prefix" 'index($2, pfx) == 1 { m = $2 } END { print m }' /proc/mounts)
      fi
      if [ -z "$fex_mount" ] || [ ! -d "$fex_mount/usr" ]; then
        echo "steam-fex: failed to locate mounted FEX RootFS" >&2
        exit 1
      fi

      # Isolate guest env from NixOS aarch64 paths so Ubuntu RootFS Mesa 26.1 Turnip/Freedreno loads cleanly.
      # -no-cef-sandbox prevents Chromium's zygote namespace from losing FEXServer socket access.
      # -cef-disable-gpu avoids XWayland EGL_BAD_NATIVE_WINDOW GPU-process crashes in Steam UI (games still use Turnip/Freedreno).
      exec bwrap --dev-bind / / --ro-bind "$fex_mount/usr" /usr \
        FEXBash -c '
          export PATH="/usr/local/bin:/usr/bin:/bin"
          export XDG_DATA_DIRS="/usr/local/share:/usr/share"
          export STEAM_RUNTIME=1
          unset LD_LIBRARY_PATH VK_ICD_FILENAMES VK_DRIVER_FILES LIBGL_DRIVERS_PATH \
                QT_PLUGIN_PATH QML2_IMPORT_PATH QML_IMPORT_PATH GIO_EXTRA_MODULES \
                ALSA_CONFIG_UCM2 NIX_LD NIX_LD_LIBRARY_PATH
          exec "'"$STEAM_DIR"'/usr/bin/steam" -no-cef-sandbox -cef-disable-gpu "$@"
        ' -- "$@"
    '';
  };

  # Expose `steam` alongside `steam-fex` so Steam-generated game shortcuts (`Exec=steam steam://...`) work.
  steamCompatBin = pkgs.runCommand "steam-fex-compat" { } ''
    mkdir -p $out/bin
    ln -s ${steamFex}/bin/steam-fex $out/bin/steam
  '';

  steamFexDesktop = pkgs.makeDesktopItem {
    name = "steam";
    desktopName = "Steam";
    genericName = "Gaming Platform";
    comment = "Run Steam via FEX-Emu (Adreno Turnip/Freedreno)";
    exec = "steam-fex %U";
    icon = "steam";
    categories = [ "Game" ];
    keywords = [
      "steam"
      "fex"
      "games"
    ];
    mimeTypes = [
      "x-scheme-handler/steam"
      "x-scheme-handler/steamlink"
    ];
    terminal = false;
  };
in
{
  boot.kernelModules = [ "ntsync" ];

  # Exact magic/mask from fex's binfmt.d; wrapInterpreterInShell must stay false for POCF binfmt flags.
  boot.binfmt.registrations = {
    "FEX-x86_64" = {
      recognitionType = "magic";
      offset = 0;
      magicOrExtension = ''\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x3e\x00'';
      mask = ''\xff\xff\xff\xff\xff\xfe\xfe\x00\x00\x00\x00\xff\xff\xff\xff\xff\xfe\xff\xff\xff'';
      interpreter = "${pkgs.fex}/bin/FEX";
      preserveArgvZero = true;
      openBinary = true;
      matchCredentials = true;
      fixBinary = true;
      wrapInterpreterInShell = false;
    };
    "FEX-x86" = {
      recognitionType = "magic";
      offset = 0;
      magicOrExtension = ''\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x03\x00'';
      mask = ''\xff\xff\xff\xff\xff\xfe\xfe\x00\x00\x00\x00\xff\xff\xff\xff\xff\xfe\xff\xff\xff'';
      interpreter = "${pkgs.fex}/bin/FEX";
      preserveArgvZero = true;
      openBinary = true;
      matchCredentials = true;
      fixBinary = true;
      wrapInterpreterInShell = false;
    };
  };

  programs.gamemode = {
    enable = true;
    settings.general = {
      renice = 10;
      ioprio = 0;
      inhibit_screensaver = 1;
    };
  };

  services.udev.packages = [ pkgs.steam-devices-udev-rules ];

  environment.systemPackages = with pkgs; [
    fex
    squashfuse
    erofs-utils
    fuse3
    vulkan-tools
    steamFex
    steamCompatBin
    steamFexDesktop
  ];
}
