{ ... }:

{
  imports = [
    ../../modules/home-manager/bundle.nix
    ../../modules/home-manager/desktop/bundle.nix

    ../../modules/home-manager/programs/firefox.nix
    ../../modules/home-manager/programs/vesktop.nix
    ../../modules/home-manager/programs/flatpak.nix

    ./packages.nix
  ];

  home.stateVersion = "26.05";

  programs.mpv.config.hwdec = "vaapi,v4l2m2m-copy,auto-safe"; # auto-safe skips Iris VA-API/V4L2 M2M

  programs.pangu.hyprland.preset.settings = {
    theme.animations.workspace_style = "slide";
    input.touchpad = {
      natural_scroll = true;
      tap_to_click = true;
      tap_and_drag = true;
      disable_while_typing = true;
      clickfinger_behavior = true;
      scroll_factor = 0.6;
    };
    gestures = {
      workspace_swipe = true;
      workspace_swipe_direction = "horizontal";
      workspace_swipe_fingers = 3;
      overview_swipe = true;
      scratchpad_swipe = true;
    };
    apps.shortcuts = [
      {
        key = "D";
        command = "vesktop";
        description = "Apps: Vesktop";
      }
      {
        key = "M";
        command = "klang-gui";
        description = "Apps: Klang";
      }
    ];
  };
}
