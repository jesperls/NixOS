{ lib, osConfig, ... }:

{
  programs.vesktop = {
    enable = true;
    mutableSettings = true;

    settings = {
      appBadge = false;
      arRPC = true;
      checkUpdates = false;
      customTitleBar = false;
      discordBranch = "stable";
      hardwareAcceleration = true;
      hardwareVideoAcceleration = !osConfig.mySystem.hardware.nvidia.enable; # nvidia-vaapi-driver stalls Chromium's VA-API decoder.
      minimizeToTray = true;
      tray = true;
    };

    vencord = {
      mutableSettings = true;
      settings = {
        autoUpdate = true;
        autoUpdateNotification = false;
        notifyAboutUpdates = false;
        enabledThemes = lib.optional osConfig.mySystem.desktop.shell.enable "pangu.css";
        plugins = {
          AlwaysTrust.enabled = true;
          BetterGifPicker.enabled = true;
          BiggerStreamPreview.enabled = true;
          ClearURLs.enabled = true;
          CrashHandler.enabled = true;
          FixYoutubeEmbeds.enabled = true;
          GameActivityToggle.enabled = true;
          ImageZoom.enabled = true;
          NoTypingAnimation.enabled = true;
          ReadAllNotificationsButton.enabled = true;
          SendTimestamps.enabled = true;
          WebKeybinds.enabled = true;
          WebScreenShareFixes.enabled = true;
          YoutubeAdblock.enabled = true;
        };
      };
    };
  };

  xdg.mimeApps.defaultApplications."x-scheme-handler/discord" = "vesktop.desktop";
}
