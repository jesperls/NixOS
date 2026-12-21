{ pkgs, ... }:

{
  home.packages = with pkgs; [
    moonlight-qt
    libcamera
    libva-utils
    v4l-utils
    cameractrls-gtk4
    alsa-utils
    usbutils
    pciutils
  ];
}
