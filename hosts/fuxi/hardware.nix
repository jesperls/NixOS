{
  config,
  lib,
  pkgs,
  ...
}:

let
  kernel = config.boot.kernelPackages.kernel;

  # Recompile only the Slim 7x DTB with upstream 7.4 EC node, OV02C10 camera nodes, and speaker routing fix.
  slim7xDtb =
    pkgs.runCommand "x1e80100-lenovo-yoga-slim7x-dtb"
      {
        nativeBuildInputs = [
          pkgs.buildPackages.dtc
          pkgs.buildPackages.stdenv.cc
        ];
      }
      ''
        mkdir -p work $out/qcom
        tar -xf ${kernel.src} -C work --wildcards \
          '*/include/dt-bindings/*' \
          '*/include/uapi/linux/input-event-codes.h' \
          '*/scripts/dtc/include-prefixes/*' \
          '*/arch/arm64/boot/dts/qcom/hamoa*' \
          '*/arch/arm64/boot/dts/qcom/x1e80100-lenovo-yoga-slim7x.dts' \
          '*/arch/arm64/boot/dts/qcom/pm*' \
          '*/arch/arm64/boot/dts/qcom/qcom*'
        src=$(echo work/linux-*)
        cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
          -I "$src/scripts/dtc/include-prefixes" \
          -I "$src/include" \
          -I "$src/arch/arm64/boot/dts/qcom" \
          ${./slim7x-dtb.dts} -o work/slim7x.dts.pre
        dtc -I dts -O dtb -b 0 -o "$out/qcom/x1e80100-lenovo-yoga-slim7x.dtb" work/slim7x.dts.pre
      '';
  slim7xCameraIpa = pkgs.runCommand "slim7x-libcamera-ipa" { } ''
    mkdir -p $out/softisp $out/simple
    cat > $out/softisp/ov02c10.yaml <<'EOF'
    # SPDX-License-Identifier: CC0-1.0
    %YAML 1.1
    ---
    version: 1
    algorithms:
      - BlackLevel:
          blackLevel: 4096 # OV02C10 BLC target is 0x40 (64/1024); libcamera 0.8 lacks a sensor helper and under-guesses 48/1024.
      - Awb:
      - Ccm:
          ccms:
            - ct: 3000
              ccm: [  1.50, -0.30, -0.20,
                     -0.25,  1.50, -0.25,
                     -0.06, -0.39,  1.45 ]
            - ct: 4500
              ccm: [  1.55, -0.35, -0.20,
                     -0.25,  1.50, -0.25,
                     -0.05, -0.38,  1.43 ]
            - ct: 6500
              ccm: [  1.60, -0.38, -0.22,
                     -0.22,  1.52, -0.30,
                     -0.05, -0.40,  1.45 ]
      - Adjust:
      - Agc:
    ...
    EOF
    cp $out/softisp/ov02c10.yaml $out/simple/ov02c10.yaml
  '';
in
{
  # Override x1e-nixos-config's 6.19 qcom_iris blacklist without wiping nftables's ip_tables blacklist.
  boot.blacklistedKernelModules = lib.mkForce (
    lib.optional config.networking.nftables.enable "ip_tables"
  );

  boot.extraModulePackages = [
    (pkgs.qcom-va-driver.mkKernelModule kernel)
  ];

  boot.initrd.extraFirmwarePaths = [
    "qcom/gen70500_sqe.fw"
    "qcom/gen70500_gmu.bin"
    "qcom/x1e80100/LENOVO/83ED/qcdxkmsuc8380.mbn"
  ];

  # libcamera 0.8+ looks in softisp/ rather than x1e-nixos-config's simple/ path.
  environment.sessionVariables.LIBCAMERA_IPA_CONFIG_PATH = lib.mkForce [ "${slim7xCameraIpa}" ];

  hardware.deviceTree.dtbSource = slim7xDtb;
  hardware.graphics.extraPackages = [ pkgs.qcom-va-driver ];

  # On-demand V4L2 bridge so V4L2-only apps (Vesktop/Discord, Qt6 Pangu Mirror) see the libcamera OV02C10 sensor.
  services.v4l2-relayd.instances.slim7x = {
    enable = true;
    cardLabel = "Yoga Slim 7x Camera";
    extraPackages = [ pkgs.libcamera ];
    input = {
      pipeline = "libcamerasrc ! videoflip video-direction=180"; # OV02C10 is mounted 180° rotated without HW flip controls.
      format = "RGBA";
      width = 1920;
      height = 1080;
      framerate = 30;
    };
    output.format = "YUY2";
  };

  systemd.services.v4l2-relayd-slim7x = {
    environment.LIBCAMERA_IPA_CONFIG_PATH = "${slim7xCameraIpa}";
    serviceConfig.LimitNPROC = lib.mkForce "infinity"; # Upstream LimitNPROC=1 blocks libcamera/EGL worker threads.
  };

  services.udev.extraRules = ''
    # Prevent accidental wakes from touchpad and PCIe root ports while keeping lid/power/keyboard wake.
    ACTION=="add", SUBSYSTEM=="i2c", KERNEL=="1-002c", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
    ACTION=="add", SUBSYSTEM=="pci", KERNEL=="0004:00:00.0|0006:00:00.0", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
    # Prevent SoundWire bus clash / speaker detachment on runtime suspend (WSA1 & WSA2).
    ACTION=="add", SUBSYSTEM=="platform", KERNEL=="6ab0000.soundwire|6b10000.soundwire", TEST=="power/control", ATTR{power/control}="on"
  '';
}
