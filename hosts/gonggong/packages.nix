{ pkgs, ... }:

{
  home.packages = with pkgs; [
    docker-compose
    jq
    nodejs
    rsync
    tmux
  ];
}
