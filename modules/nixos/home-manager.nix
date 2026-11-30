{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  rotatingBackup = pkgs.callPackage ../../pkgs/hm-rotating-backup.nix { };
in
{
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupCommand = lib.getExe rotatingBackup;
    extraSpecialArgs = { inherit inputs; };
  };

  systemd.services = lib.mapAttrs' (
    name: _:
    lib.nameValuePair "home-manager-${name}" {
      # Prevent dconf activation from spawning gvfsd-fuse into ~/.gvfs without XDG_RUNTIME_DIR.
      environment.GIO_USE_VFS = "local";
    }
  ) config.home-manager.users;
}
