{ lib, ... }:

{
  imports = [
    ./boot.nix
    ./common.nix
    ./hyprland.nix
    ./shell.nix

    ../services/audio.nix
    ../services/bluetooth.nix
    ../programs/filemanager.nix
    ../programs/fonts.nix
  ];

  mySystem.desktop.shell.enable = lib.mkDefault true;
}
