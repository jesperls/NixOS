{
  config,
  inputs,
  pkgs,
  ...
}:

{
  imports = [
    inputs.x1e-nixos-config.nixosModules.x1e

    ./hardware-configuration.nix
    ./audio.nix
    ./fex.nix
    ./firmware.nix
    ./hardware.nix
    ./monitors.nix

    ../../modules/nixos/bundle.nix
    ../../modules/nixos/desktop/bundle.nix

    ../../modules/nixos/programs/filemanager.nix
  ];

  hardware.lenovo-yoga-slim7x.enable = true;

  boot.kernelPackages = pkgs.linuxPackages_latest; # Resolves duplicate mkDefault from core/boot.nix and x1e80100.nix.
  boot.loader = {
    timeout = 5;
    efi.efiSysMountPoint = "/efi";
    systemd-boot = {
      editor = true;
      xbootldrMountPoint = "/boot";
    };
  };

  mySystem = {
    system = {
      hostName = "fuxi";
      regionalLocale = "sv_SE.UTF-8";
      autoLogin = true;
      passwordlessSudo = true;
    };

    network.hosts = {
      nuwa = {
        address = "192.168.1.49";
        sshUser = "jesper";
        sshTty = true;
      };
      oracle = {
        address = "132.145.48.11";
        sshUser = "ubuntu";
      };
      gonggong = {
        address = "192.168.50.96";
        sshUser = "jesperls";
        sshTty = true;
      };
    };

    theme.preset = "deep-space";
    desktop.input.numlockByDefault = false;
    performance.transparentHugepages = "madvise";
    performance.zram.memoryPercent = 50;
  };

  services.flatpak.enable = true;
  services.logind.settings.Login.HandlePowerKey = "suspend";

  home-manager.users.${config.mySystem.user.username}.imports = [ ./home.nix ];

  system.stateVersion = "26.05";
}
