{ pkgs, ... }:

{
  home.packages = with pkgs; [
    nixd
    zed-editor
    uv
    nodejs
    gcc
    openjdk25
    ncdu
    _7zz
    parted
    yt-dlp
    trash-cli
    aria2
    pwvucontrol
    qpwgraph
    overskride
    audacity
    obsidian
    gnome-text-editor
    gimp
    prismlauncher
    qbittorrent
    pear-desktop
    papers
    imv
    evtest
    helix
    lazygit
    herdr-desktop
    nvme-cli
    wget
  ];

  programs.zsh.shellAliases = {
    trash = "trash-put";
    del = "trash-put";
    yt-dlp = "noglob yt-dlp";
  };
}
