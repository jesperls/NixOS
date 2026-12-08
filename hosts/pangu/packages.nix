{
  pkgs,
  ...
}:
{
  home.packages = with pkgs; [
    vscode
    rustup
    ratty
    mission-center
    (reaper.override { jackLibrary = pipewire.jack; })
    scrcpy
    krita
    unrar
    umu-launcher
    protonplus
    (limo.override { withUnrar = true; })
    bs-manager
    wowup-cf
    dbeaver-bin
    alsa-scarlett-gui
    phoronix-test-suite
    ungoogled-chromium
  ];
}
