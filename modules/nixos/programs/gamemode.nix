{ ... }:

{
  boot.kernelModules = [ "ntsync" ];

  programs.gamemode = {
    enable = true;
    settings.general = {
      renice = 10;
      ioprio = 0;
      inhibit_screensaver = 1;
    };
  };
}
