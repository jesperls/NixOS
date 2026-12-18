{
  pkgs,
  ...
}:

{
  xdg.portal = {
    extraPortals = [ pkgs.luciole ];
    config.common."org.freedesktop.impl.portal.FileChooser" = [
      "luciole"
      "gtk"
    ];
  };

  environment.systemPackages = with pkgs; [
    luciole
    ffmpegthumbnailer
  ];

  services.gvfs.enable = true;
  services.udisks2.enable = true;
}
