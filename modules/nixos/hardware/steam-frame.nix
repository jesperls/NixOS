{
  config,
  lib,
  pkgs,
  ...
}:

let
  rtw89Debugfs = config.boot.kernelPackages.callPackage ../../../pkgs/rtw89-debugfs.nix { };
  togglesBin = lib.getExe pkgs.holo-realtek-firmware-toggles;

  dispatcherScript = pkgs.writeShellScript "90-steam-frame-dongle" ''
    iface="''${1:-}"
    action="''${2:-}"
    conn_id="''${CONNECTION_ID:-}"

    [[ -n "$iface" ]] || exit 0
    usb_dev="/sys/class/net/''${iface}/device/.."
    [[ -r "''${usb_dev}/idVendor" && -r "''${usb_dev}/idProduct" ]] || exit 0
    [[ "$(${pkgs.coreutils}/bin/cat "''${usb_dev}/idVendor"):$(${pkgs.coreutils}/bin/cat "''${usb_dev}/idProduct")" == "28de:2432" ]] || exit 0

    phy=""
    [[ -r "/sys/class/net/''${iface}/phy80211/name" ]] && phy="$(${pkgs.coreutils}/bin/cat "/sys/class/net/''${iface}/phy80211/name")"
    aqm="/sys/kernel/debug/ieee80211/''${phy}/aqm"

    case "$action" in
      up)
        case "$conn_id" in
          "Steam Frame Wireless Adapter"|frame_*)
            if ${togglesBin} set-low-latency-mode on; then
              if [[ -n "$phy" && -w "$aqm" ]]; then
                # Bound mac80211 TX queue so USB 2.0 / 6 GHz bursts cannot bufferbloat to >500ms.
                echo "fq_limit 48" > "$aqm" || true
                echo "fq_memory_limit 98304" > "$aqm" || true
              fi
              ${pkgs.util-linux}/bin/logger -t steam-frame-dongle "Enabled low-latency mode on $iface ($conn_id)"
            else
              ${pkgs.util-linux}/bin/logger -t steam-frame-dongle "Failed to enable low-latency mode on $iface ($conn_id)"
            fi
            ;;
        esac
        ;;
      down)
        if [[ -n "$phy" && -w "$aqm" ]]; then
          echo "fq_limit 8192" > "$aqm" || true
          echo "fq_memory_limit 16777216" > "$aqm" || true
        fi
        ${togglesBin} set-low-latency-mode off || true
        ${togglesBin} set-powersave off || true # Keep INACTIVE_PS off while idle to avoid scan wake stalls.
        ${pkgs.util-linux}/bin/logger -t steam-frame-dongle "Reset low-latency mode on $iface"
        ;;
    esac
  '';
in
{
  boot.extraModulePackages = [ rtw89Debugfs ];

  boot.extraModprobeConfig = ''
    options rtw89_core disable_ps_mode=y
  '';

  networking.networkmanager = {
    wifi.powersave = false;
    settings."device-steam-frame" = {
      match-device = "driver:rtw89_8852cu";
      "wifi.scan-rand-mac-address" = false; # Avoid MAC-change interface resets during idle scans.
    };
    dispatcherScripts = [
      {
        type = "basic";
        source = dispatcherScript;
      }
    ];
  };

  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="28de", ATTR{idProduct}=="2432", TEST=="power/control", ATTR{power/control}="on"
    ACTION=="add", SUBSYSTEM=="net", ATTRS{idVendor}=="28de", ATTRS{idProduct}=="2432", TAG+="systemd", ENV{SYSTEMD_WANTS}+="steam-frame-dongle-init.service"
  '';

  systemd.services.steam-frame-dongle-init = {
    description = "Disable Steam Frame dongle inactive power save";
    after = [ "sys-kernel-debug.mount" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${togglesBin} set-powersave off";
    };
  };

  environment.systemPackages = [ pkgs.holo-realtek-firmware-toggles ];
}
