{
  stdenvNoCC,
  lib,
  fetchurl,
  bash,
  coreutils,
  findutils,
  gnugrep,
  gnused,
  iw,
  makeWrapper,
}:

let
  rev = "a49f24b1f9900f53300e1ae690f8a2e2728b3c84";
  oldWlanLine = ''WLAN_NAME="$(basename "$(compgen -G "$(dirname "''${DEBUGFS_DIR}")/netdev:*" | grep -E -v -- '(^|-)p2p(-|$)' | cut -d: -f2-)" )"'';
  newWlanLine = ''WLAN_NAME="$(compgen -G "$(dirname "''${DEBUGFS_DIR}")/netdev:*" | sed 's|.*/netdev:||' | grep -E -v -- '(^|-)p2p(-|$)' | head -n1)"'';
in
stdenvNoCC.mkDerivation {
  pname = "holo-realtek-firmware-toggles";
  version = "1.4-1";

  src = fetchurl {
    url = "https://raw.githubusercontent.com/evlaV/holo/${rev}/holo-realtek-firmware-toggles/holo-realtek-firmware-toggles";
    hash = "sha256-BTQnPrUyWTv+l3g1Zm+IqfUPXy7djWeS9VIC9lunV/g=";
  };

  dontUnpack = true;
  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall

    install -Dm755 "$src" "$out/bin/holo-realtek-firmware-toggles"
    substituteInPlace "$out/bin/holo-realtek-firmware-toggles" \
      --replace-fail '#!/bin/bash' '#!${bash}/bin/bash' \
      --replace-fail ${lib.escapeShellArg oldWlanLine} ${lib.escapeShellArg newWlanLine} \
      --replace-fail '"$0" set-feature HW_SCAN off' '#"$0" set-feature HW_SCAN off' \
      --replace-fail '"$0" set-pd-thresh -75' '#"$0" set-pd-thresh -75' \
      --replace-fail '#"$0" set-aggressive-edca on' '"$0" set-aggressive-edca on' \
      --replace-fail \
        'iw dev "''${WLAN_NAME}" set tidconf tids 0xff amsdu on' \
        'iw dev "''${WLAN_NAME}" set tidconf tids 0xff amsdu on 2>/dev/null || true'

    wrapProgram "$out/bin/holo-realtek-firmware-toggles" \
      --prefix PATH : "${
        lib.makeBinPath [
          coreutils
          findutils
          gnugrep
          gnused
          iw
        ]
      }:/run/wrappers/bin"

    runHook postInstall
  '';

  meta = {
    description = "Valve SteamOS low-latency firmware toggle helper for Realtek rtw89 adapters";
    homepage = "https://github.com/evlaV/holo";
    license = lib.licenses.mit;
    mainProgram = "holo-realtek-firmware-toggles";
    platforms = lib.platforms.linux;
  };
}
