{ config, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./monitors.nix
    ./audio.nix

    ../../modules/nixos/bundle.nix
    ../../modules/nixos/desktop/bundle.nix
    ../../modules/nixos/core/lan-hosts.nix

    ../../modules/nixos/hardware/nvidia.nix
    ../../modules/nixos/hardware/openmouse.nix
    ../../modules/nixos/hardware/sensors.nix
    ../../modules/nixos/hardware/steam-frame.nix
    ../../modules/nixos/hardware/vial.nix
    ../../modules/nixos/hardware/webcam.nix

    ../../modules/nixos/programs/gaming.nix

    ../../modules/nixos/services/dlna.nix
    ../../modules/nixos/services/sunshine.nix
    ../../modules/nixos/services/tailscale.nix
  ];

  mySystem = {
    system = {
      hostName = "pangu";
      autoLogin = true;
      passwordlessSudo = true;
    };

    network.allowedUDPPorts = [
      27870
    ];
    desktop.tearing.enable = true;
    desktop.layouts.centered.fullHeight = true;
    desktop.input.accelProfile = "flat";
    theme.preset = "deep-space";
    performance.transparentHugepages = "madvise";
    performance.zram.memoryPercent = 25;
    performance.cpuVendor = "amd";
    performance.scheduler = "scx_lavd";
    performance.earlyoom.freeSwapThreshold = 100;
    performance.earlyoom.freeSwapKillThreshold = 100;

    hardware.nvidia.enable = true;
  };

  environment.sessionVariables.AQ_DRM_DEVICES = "/dev/dri/nvidia-card"; # Colon-free udev symlink keeps Aquamarine off the unused Radeon 610M iGPU.

  boot.kernelModules = [
    "k10temp"
    "nct6775"
  ];

  boot.extraModprobeConfig = ''
    # Set wireless regulatory domain at boot so 6 GHz channels are available
    options cfg80211 ieee80211_regdom=SE
  '';

  services.minidlna.settings = {
    friendly_name = "DLNA MEDIA";
    media_dir = [ "V,/srv/media/videos" ];
  };

  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };

  services.flatpak.enable = true;
  programs.coolercontrol.enable = true;

  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/70-nuphy.rules" ''
      SUBSYSTEM=="hidraw", ATTRS{idVendor}=="19f5", TAG+="uaccess"
    '')
    (pkgs.writeTextDir "lib/udev/rules.d/70-nvidia-drm-symlink.rules" ''
      KERNEL=="card[0-9]*", KERNEL!="card*-*", KERNELS=="0000:01:00.0", SUBSYSTEM=="drm", SUBSYSTEMS=="pci", SYMLINK+="dri/nvidia-card"
    '')
  ];

  swapDevices = [
    {
      device = "/swap/swapfile";
      size = 40 * 1024;
    }
  ];

  systemd.tmpfiles.rules = [ "v /swap 0700 root root -" ];
  systemd.services.mkswap-swap-swapfile = {
    after = [ "systemd-remount-fs.service" ];
    preStart = ''
      ${pkgs.systemd}/bin/systemd-tmpfiles --create --prefix=/swap
      ${pkgs.btrfs-progs}/bin/btrfs subvolume show /swap >/dev/null
    '';
  };

  nix.settings = {
    max-jobs = 4;
    cores = 8;
  };

  networking.networkmanager.connectionConfig."ethernet.wake-on-lan" = 64; # magic (0x40); avoids scripted network-interfaces units alongside NetworkManager

  home-manager.users.${config.mySystem.user.username}.imports = [ ./home.nix ];

  system.stateVersion = "26.05";
}
