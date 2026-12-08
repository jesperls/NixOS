{
  lib,
  pkgs,
  hosts,
  inputs,
}:

let
  home = hosts.pangu.config.home-manager.users.${hosts.pangu.config.mySystem.user.username};
  fuxiHome = hosts.fuxi.config.home-manager.users.${hosts.fuxi.config.mySystem.user.username};
  generatedLua =
    pkgs.writeText "pangu-generated.lua"
      home.xdg.configFile."hypr/pangu/generated.lua".text;
  fuxiGeneratedLua =
    pkgs.writeText "fuxi-generated.lua"
      fuxiHome.xdg.configFile."hypr/pangu/generated.lua".text;
  fontActivation = pkgs.writeText "flatpak-font-cache-activation" home.home.activation.clearFlatpakFontCache.data;
  systemHosts = lib.filterAttrs (
    _: host: host.pkgs.stdenv.hostPlatform.system == pkgs.stdenv.hostPlatform.system
  ) hosts;
in
lib.mapAttrs' (
  hostName: host: lib.nameValuePair "${hostName}-system" host.config.system.build.toplevel
) systemHosts
// {
  desktop-contract = import ./tests/desktop-contract.nix {
    inherit lib pkgs;
  };

  hyprland-lua = inputs.pangu-shell.checks.${pkgs.stdenv.hostPlatform.system}.hyprland;

  hyprland-contract =
    pkgs.runCommand "hyprland-generated-contract" { nativeBuildInputs = [ pkgs.lua ]; }
      ''
        lua ${inputs.pangu-shell.outPath}/tests/hyprland_contract.lua ${generatedLua}
        lua ${inputs.pangu-shell.outPath}/tests/hyprland_contract.lua ${fuxiGeneratedLua}
        touch "$out"
      '';

  home-manager-backups =
    pkgs.runCommand "home-manager-backup-check" { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        python3 ${./tests/test_home_manager_backups.py} ${
          lib.getExe (pkgs.callPackage ./pkgs/hm-rotating-backup.nix { })
        }
        touch "$out"
      '';

  flatpak-font-cache =
    pkgs.runCommand "flatpak-font-cache-check"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.coreutils
        ];
      }
      ''
        python3 ${./tests/test_flatpak_font_cache.py} ${fontActivation} ${lib.escapeShellArg home.home.homeDirectory}
        touch "$out"
      '';

  steamvr-fix-1078 =
    pkgs.runCommand "steamvr-fix-1078-check" { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        python3 ${./tests/test_steamvr_fix_1078.py} ${
          lib.getExe (pkgs.callPackage ./pkgs/steamvr-fix-1078.nix { })
        }
        touch "$out"
      '';

  pufferpanel-lazymc-bridge =
    pkgs.runCommand "pufferpanel-lazymc-bridge-check"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.lazymc
        ];
      }
      ''
        python3 ${./tests/test_pufferpanel_lazymc_bridge.py} ${
          lib.getExe (pkgs.callPackage ./pkgs/pufferpanel-lazymc-bridge.nix { })
        }
        python3 ${./tests/test_mc_host_gate.py} ${lib.getExe (pkgs.callPackage ./pkgs/mc-host-gate.nix { })}
        cfg=${hosts.gonggong.config.environment.etc."lazymc/lazymc.toml".source}
        grep -q '^freeze_process = false$' "$cfg"
        lazymc --config "$cfg" config test
        touch "$out"
      '';
}
