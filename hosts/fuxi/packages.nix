{ pkgs, ... }:

{
  home.packages = with pkgs; [
    moonlight-qt
    libcamera
    v4l-utils
    alsa-utils
    usbutils
    pciutils
  ];
}
