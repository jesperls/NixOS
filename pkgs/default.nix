_: prev:
{
  holo-realtek-firmware-toggles = prev.callPackage ./holo-realtek-firmware-toggles.nix { };
  openmouse-desktop = prev.callPackage ./openmouse-desktop.nix { };
  qcom-va-driver = prev.callPackage ./qcom-va-driver.nix { };
  krita = prev.symlinkJoin {
    # Wayland/NVIDIA EGL probe (0x3009) and HM qt5ct plugin mismatch prevent launch
    name = "krita-wrapped";
    paths = [ prev.krita ];
    nativeBuildInputs = [ prev.makeWrapper ];
    inherit (prev.krita) meta;
    postBuild = ''
      rm "$out/bin/krita"
      makeWrapper "${prev.krita}/bin/krita" "$out/bin/krita" \
        --set QT_QPA_PLATFORM xcb \
        --unset QT_QPA_PLATFORMTHEME \
        --unset QT_PLUGIN_PATH \
        --unset QML2_IMPORT_PATH
    '';
  };
  vesktop = prev.vesktop.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./vesktop-h264-payload-type.patch ]; # Chromium 156 varies H.264 PTs across m-sections (Vencord/Vesktop#1393).
  });
  wayvr = prev.symlinkJoin {
    # SteamVR's FHS vrclient.so needs host nix-ld and OpenGL libs when dlopened by OpenXR
    name = "wayvr-wrapped";
    paths = [ prev.wayvr ];
    nativeBuildInputs = [ prev.makeWrapper ];
    inherit (prev.wayvr) meta;
    postBuild = ''
      rm "$out/bin/wayvr" "$out/share/applications/wayvr.desktop"
      makeWrapper "${prev.wayvr}/bin/wayvr" "$out/bin/wayvr" \
        --suffix LD_LIBRARY_PATH : "/run/current-system/sw/share/nix-ld/lib:/run/opengl-driver/lib"
      substitute "${prev.wayvr}/share/applications/wayvr.desktop" "$out/share/applications/wayvr.desktop" \
        --replace-fail "Terminal=true" "Terminal=false"
    '';
  };
}
// import ./emulators.nix { pkgs = prev; }
