{ pkgs, ... }:

let
  # Matches OpenMouse Desktop's hidraw mouse-interface check (install-linux.sh).
  isMouseHelper = pkgs.writeShellScript "openmouse-desktop-is-mouse" ''
    export PATH="${pkgs.coreutils}/bin"

    dev=$(readlink -f "$1/device") || exit 1
    while [ ! -f "$dev/bNumInterfaces" ]; do
      [ "$dev" != / ] || exit 1
      dev=$(dirname "$dev")
    done
    interfaces="$dev/''${dev##*/}:"
    want=$(($(cat "$dev/bNumInterfaces")))

    is_mouse_descriptor() {
      set -- $(od -An -tu1 -v "$1")
      page=0
      usages=""
      while [ "$#" -gt 0 ]; do
        prefix=$1
        shift
        if [ "$prefix" -eq 254 ]; then
          [ "$#" -ge 2 ] || return 1
          skip=$(($1 + 2))
          [ "$#" -ge "$skip" ] || return 1
          shift "$skip"
          continue
        fi
        size=$((prefix & 3))
        [ "$size" -eq 3 ] && size=4
        [ "$#" -ge "$size" ] || return 1
        value=0
        byte=0
        while [ "$byte" -lt "$size" ]; do
          value=$((value | ($1 << (8 * byte))))
          shift
          byte=$((byte + 1))
        done
        kind=$(((prefix >> 2) & 3))
        case "$kind:$((prefix >> 4))" in
          1:0) page=$value ;;
          2:0)
            if [ "$size" -eq 4 ]; then usages="$usages $value"; else usages="$usages s$value"; fi
            ;;
          0:10)
            if [ "$value" -eq 1 ]; then
              for usage in $usages; do
                case "$usage" in s*) usage=$(((page << 16) | ''${usage#s})) ;; esac
                [ "$usage" -eq 65538 ] && return 0
              done
            fi
            ;;
        esac
        [ "$kind" -eq 0 ] && usages=""
      done
      return 1
    }

    complete() {
      count=0
      for interface in "$interfaces"*; do
        [ -e "$interface" ] || return 1
        count=$((count + 1))
        [ "$(cat "$interface/bInterfaceClass" 2>/dev/null)" = 03 ] || continue
        for descriptor in "$interface"/*/report_descriptor; do
          [ -e "$descriptor" ] || return 1
        done
      done
      [ "$count" -ge "$want" ]
    }
    tries=0
    until complete || [ "$tries" -ge 10 ]; do
      tries=$((tries + 1))
      sleep 0.1
    done

    for interface in "$interfaces"*; do
      [ "$(cat "$interface/bInterfaceClass" 2>/dev/null)" = 03 ] || continue
      [ "$(cat "$interface/bInterfaceProtocol" 2>/dev/null)" = 02 ] && exit 0
      for descriptor in "$interface"/*/report_descriptor; do
        [ -r "$descriptor" ] && is_mouse_descriptor "$descriptor" && exit 0
      done
    done
    exit 1
  '';
  waitForTray = pkgs.writeShellScript "openmouse-wait-for-tray" ''
    for _ in $(${pkgs.coreutils}/bin/seq 1 30); do
      if ${pkgs.systemd}/bin/busctl --user status org.kde.StatusNotifierWatcher >/dev/null 2>&1; then
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 0.5
    done
  '';
in
{
  environment.systemPackages = [ pkgs.openmouse-desktop ];

  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/69-openmouse-desktop.rules" ''
      SUBSYSTEM=="hidraw", SUBSYSTEMS=="usb", PROGRAM="${isMouseHelper} %S%p", TAG+="uaccess"
      KERNEL=="uinput", SUBSYSTEM=="misc", OPTIONS+="static_node=uinput", TAG+="uaccess"
      SUBSYSTEM=="input", KERNEL=="event*", ATTRS{idVendor}=="046d", PROGRAM="${isMouseHelper} %S%p", TAG+="uaccess"
      SUBSYSTEM=="usb", ATTR{idVendor}=="1220", ATTR{idProduct}=="8fe0", TAG+="uaccess"
      SUBSYSTEM=="usb", ATTR{idVendor}=="1220", ATTR{idProduct}=="8fe4", TAG+="uaccess"
    '')
  ];

  systemd.user.services.openmouse-desktop = {
    description = "OpenMouse Desktop";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
    serviceConfig = {
      # Wait for StatusNotifierWatcher so --autostart stays tray-only instead of opening a fallback window.
      ExecStartPre = "${waitForTray}";
      ExecStart = "${pkgs.openmouse-desktop}/bin/openmouse-desktop --autostart";
      Restart = "on-failure";
      RestartSec = 5;
      Slice = "session.slice";
    };
  };
}
