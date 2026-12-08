{
  pkgs,
  ...
}:

let
  shared = import ../lib/gaming.nix { inherit pkgs; };

  # Launches WayVR outside Steam's FHS sandbox only while vrserver is active;
  # wayvr --wait probes OpenXR when idle and tries to spawn host vrserver.
  wayvrWatcher = pkgs.writeShellScript "wayvr-steamvr-watch" ''
    set -u
    last_vr_pid=""
    wayvr_pid=""

    cleanup() {
      trap - EXIT INT TERM
      if [[ -n "$wayvr_pid" ]] && kill -0 "$wayvr_pid" 2>/dev/null; then
        kill "$wayvr_pid" 2>/dev/null || true
        wait "$wayvr_pid" 2>/dev/null || true
      fi
      exit 0
    }
    trap cleanup EXIT INT TERM

    while true; do
      vr_pid="$(${pkgs.procps}/bin/pgrep -x vrserver | ${pkgs.coreutils}/bin/head -n1 || true)"

      if [[ -n "$vr_pid" ]]; then
        if [[ "$vr_pid" != "$last_vr_pid" ]] && ${pkgs.procps}/bin/pgrep -x vrcompositor >/dev/null; then
          ${pkgs.coreutils}/bin/sleep 2 &
          wait "$!" || true
          if ${pkgs.procps}/bin/pgrep -x vrserver >/dev/null && ${pkgs.procps}/bin/pgrep -x vrcompositor >/dev/null && ! ${pkgs.procps}/bin/pgrep -x '(\.)?wayvr(-wrapped)?' >/dev/null; then
            last_vr_pid="$vr_pid"
            ${pkgs.wayvr}/bin/wayvr &
            wayvr_pid="$!"
          fi
        fi
      else
        last_vr_pid=""
        if [[ -n "$wayvr_pid" ]] && kill -0 "$wayvr_pid" 2>/dev/null; then
          kill "$wayvr_pid" 2>/dev/null || true
          wait "$wayvr_pid" 2>/dev/null || true
        fi
        wayvr_pid=""
      fi

      ${pkgs.coreutils}/bin/sleep 2 &
      wait "$!" || true
    done
  '';
in
{
  boot.kernelModules = [ "ntsync" ];
  boot.kernelParams = [ "split_lock_detect=off" ]; # Avoid kernel traps on unaligned locks in Wine/Proton games.
  boot.kernel.sysctl."kernel.split_lock_mitigate" = 0; # Disables bus_lock_detect throttling on AMD CPUs.

  programs.steam = {
    enable = true;
    protontricks.enable = true;
    extest.enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
    extraCompatPackages = with pkgs; [ proton-ge-bin ];

    package = pkgs.steam.override {
      extraArgs = "-pipewire";
      extraEnv = {
        QT_QPA_PLATFORM = "xcb"; # SteamVR bundles only libqxcb.so and crashes on "wayland;xcb"
      };
      extraLibraries =
        p:
        (import ../lib/gaming.nix { pkgs = p; }).wineRuntimeLibs
        ++ (with p; [
          stdenv.cc.cc.lib
          libkrb5
          keyutils
        ]);
    };

    extraPackages = shared.gamingTools;
  };

  environment.systemPackages = with pkgs; [
    lutris
    mangohud
    steamvr-fix-1078
    wayvr
    winetricks

    mgba
    melonds
    ryubing
    snes9x-gtk
    xemu
  ];

  programs.gamemode = {
    enable = true;
    settings = {
      general = {
        renice = 10;
        ioprio = 0;
        inhibit_screensaver = 1;
      };
    };
  };

  programs.gamescope = {
    enable = true;
    enableWsi = true;
    capSysNice = false; # setcap wrapper sets AT_SECURE, stripping LD_PRELOAD for Steam Overlay/MangoHud
  };

  hardware.xpadneo.enable = true;

  systemd.user.services.wayvr-autostart = {
    description = "Start WayVR alongside SteamVR";
    after = [
      "hyprland-session.target"
      "pipewire.service"
      "wireplumber.service"
    ];
    partOf = [ "hyprland-session.target" ];
    wantedBy = [ "hyprland-session.target" ];
    unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
    serviceConfig = {
      Slice = "session.slice";
      ExecStart = "${wayvrWatcher}";
      Restart = "on-failure";
      RestartSec = 3;
      TimeoutStopSec = 5;
    };
  };

  systemd.user.services.steamvr-fix-1078 = {
    description = "Re-apply SteamVR vrcompositor #1078 DestroyTexture fix";
    wantedBy = [ "default.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.steamvr-fix-1078}/bin/steamvr-fix-1078 apply --auto";
    };
  };

  systemd.user.paths.steamvr-fix-1078 = {
    description = "Watch SteamVR vrcompositor updates for #1078 fix";
    wantedBy = [ "default.target" ];
    pathConfig.PathChanged = "%h/.local/share/Steam/steamapps/common/SteamVR/bin/linux64/vrcompositor";
  };
}
