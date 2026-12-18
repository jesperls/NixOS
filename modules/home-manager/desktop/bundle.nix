{ ... }:

{
  imports = [
    ./environment.nix
    ./theme.nix
    ./xdg.nix
    ./mimeapps.nix
    ./hyprland
    ./kitty.nix
    ./klang.nix
    ./shell.nix
    ./mpv.nix
    ./apps.nix

    ../services/desktop-autostarts.nix
  ];
}
