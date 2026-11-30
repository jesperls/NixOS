{ pkgs, ... }:

{
  home.packages = with pkgs; [
    antigravity-cli
    nix-add
  ];

  programs.zsh.shellAliases.add = "noglob add";
}
