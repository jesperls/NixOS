{
  config,
  inputs,
  pkgs,
  ...
}:

{
  imports = [ inputs.klang.homeManagerModules.klangd ];

  services.klangd = {
    enable = true;
    package = pkgs.klangd;
    cliPackage = pkgs.klang;
    environment = {
      RUST_LOG = "info";
      CLAP_PATH = "/etc/profiles/per-user/${config.home.username}/lib/clap"; # klang-dsp only checks ~/.nix-profile and /run/current-system
      LV2_PATH = "${config.home.homeDirectory}/.lv2:/etc/profiles/per-user/${config.home.username}/lib/lv2:/run/current-system/sw/lib/lv2";
    };
  };

  systemd.user.tmpfiles.rules = [
    "d ${config.xdg.configHome}/klang 0755 - - -"
    "f ${config.xdg.configHome}/klang/gui.toml 0644 - - - theme = \\\"pangu\\\"\\n" # seed writable file; klang-gui refuses read-only Nix symlinks
  ];

  home.packages = [ pkgs.klang-gui ];
}
