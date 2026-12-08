{
  inputs,
  pkgs,
  ...
}:

{
  imports = [ inputs.luciole.nixosModules.default ];

  programs.luciole = {
    enable = true;
    package = pkgs.luciole;
  };

  xdg.portal = {
    extraPortals = [ pkgs.luciole ];
    config.common."org.freedesktop.impl.portal.FileChooser" = [
      "luciole"
      "gtk"
    ];
  };

  environment.systemPackages = [ pkgs.ffmpegthumbnailer ];

  services.gvfs.enable = true;
  services.udisks2.enable = true;
}
