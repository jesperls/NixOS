{ lib, pkgs, ... }:

let
  linuxFirmwareRev = "f5b443a84fcb2728196f7ec0f872ed5d6d416bf0";
  linuxFirmwareBase = "https://gitlab.com/kernel-firmware/linux-firmware/-/raw/${linuxFirmwareRev}/qcom/x1e80100/LENOVO/83ED";

  cdspDtbs = pkgs.fetchurl {
    url = "${linuxFirmwareBase}/cdsp_dtbs.elf";
    sha256 = "0zd8xnl8invpg17xyycg27mi0xhgwqra4kki8gg100jyf91iz94y";
  };

  qccdsp = pkgs.fetchurl {
    url = "${linuxFirmwareBase}/qccdsp8380.mbn";
    sha256 = "1gmbkiqxddmzjlb81zr6hj4yfqinhwa1py6778mizvjqni6gmkzg";
  };

  slim7xCdspFirmware = lib.hiPrio (
    pkgs.runCommand "lenovo-yoga-slim7x-cdsp-firmware" { } ''
      mkdir -p $out/lib/firmware/qcom/x1e80100/LENOVO/83ED
      cp ${cdspDtbs} $out/lib/firmware/qcom/x1e80100/LENOVO/83ED/cdsp_dtbs.elf
      cp ${qccdsp} $out/lib/firmware/qcom/x1e80100/LENOVO/83ED/qccdsp8380.mbn
    ''
  );
in
{
  hardware.firmware = [ slim7xCdspFirmware ];
}
