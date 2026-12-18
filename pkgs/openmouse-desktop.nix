{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  makeDesktopItem,
  copyDesktopItems,
  systemdLibs,
  libxcb,
  libxkbcommon,
  wayland,
  vulkan-loader,
  fontconfig,
  libpulseaudio,
  curl,
}:

let
  runtimeLibs = [
    systemdLibs
    libxcb
    libxkbcommon
    wayland
    vulkan-loader
    fontconfig
    libpulseaudio
  ];
in
stdenv.mkDerivation rec {
  pname = "openmouse-desktop";
  version = "1.10.1";

  src = fetchurl {
    url = "https://github.com/OpenMouse-Project/Desktop/releases/download/v${version}/openmouse-desktop-linux-x86_64.tar.gz";
    hash = "sha256-mvCRYBWTrj+oqSrXlFo0c5doKLSNxC/okqGUGJPeG+A=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
    copyDesktopItems
  ];

  buildInputs = [
    stdenv.cc.cc.lib
    systemdLibs
    libxcb
    libxkbcommon
    libpulseaudio
  ];

  desktopItems = [
    (makeDesktopItem {
      name = "app.openmouse.desktop";
      desktopName = "OpenMouse Desktop";
      comment = "Configure gaming mice and keyboards";
      exec = "openmouse-desktop";
      icon = "app.openmouse.desktop";
      startupWMClass = "app.openmouse.desktop";
      categories = [
        "Utility"
        "Settings"
        "HardwareSettings"
      ];
    })
  ];

  installPhase = ''
    runHook preInstall

    install -Dm755 openmouse-desktop "$out/bin/openmouse-desktop"
    install -Dm644 openmouse-app-icon.png "$out/share/pixmaps/app.openmouse.desktop.png"

    wrapProgram "$out/bin/openmouse-desktop" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}" \
      --prefix PATH : "${lib.makeBinPath [ curl ]}"

    runHook postInstall
  '';

  meta = {
    description = "Open-source desktop configuration app for gaming mice and keyboards";
    homepage = "https://openmouse.app";
    license = lib.licenses.gpl3Plus;
    mainProgram = "openmouse-desktop";
    platforms = [ "x86_64-linux" ];
  };
}
