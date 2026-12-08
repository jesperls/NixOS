{
  stdenv,
  lib,
  kernel,
  kernelModuleMakeFlags,
}:

stdenv.mkDerivation {
  pname = "rtw89-debugfs";
  version = kernel.version;

  __structuredAttrs = true;
  strictDeps = true;
  enableParallelBuilding = true;

  src = kernel.src;

  nativeBuildInputs = kernel.moduleBuildDependencies;

  hardeningDisable = [
    "format"
    "pic"
  ];

  unpackPhase = ''
    runHook preUnpack
    mkdir -p source
    tar -xf "$src" --strip-components=6 -C source --wildcards "*/drivers/net/wireless/realtek/rtw89/*"
    sourceRoot=source
    runHook postUnpack
  '';

  postPatch = ''
    # 5/6 GHz-only dongles (Steam Frame 28de:2432) have bands[NL80211_BAND_2GHZ] == NULL when idle.
    substituteInPlace phy.c \
      --replace-fail \
        'sband = rtwdev->hw->wiphy->bands[nl_band];' \
        $'sband = rtwdev->hw->wiphy->bands[nl_band];\n\tif (!sband)\n\t\tgoto out;'

    # Steam Frame advertises a 6 GHz VLP AP, which caps ETSI 2TX 160 MHz to 4/1 dBm; use indoor LPI on desktop.
    substituteInPlace regd.c \
      --replace-fail \
        $'case IEEE80211_REG_VLP_AP:\n\t\t\trtwvif_link->reg_6ghz_power = RTW89_REG_6GHZ_POWER_VLP;' \
        $'case IEEE80211_REG_VLP_AP:\n\t\t\trtwvif_link->reg_6ghz_power = RTW89_REG_6GHZ_POWER_LPI;'

    {
      echo "CONFIG_RTW89_DEBUG := y"
      echo "CONFIG_RTW89_DEBUGFS := y"
      echo "ccflags-y += -DCONFIG_RTW89_DEBUG=1 -DCONFIG_RTW89_DEBUGFS=1"
      cat Makefile
    } > Makefile.new
    mv Makefile.new Makefile
  '';

  makeFlags = kernelModuleMakeFlags ++ [
    "KERNELRELEASE=${kernel.modDirVersion}"
  ];

  buildPhase = ''
    runHook preBuild
    make -j"$NIX_BUILD_CORES" -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$(pwd) "''${makeFlags[@]}" modules
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$(pwd) \
      "''${makeFlags[@]}" \
      DEPMOD=true \
      INSTALL_MOD_PATH="$out" \
      INSTALL_MOD_DIR=updates/rtw89 \
      modules_install

    mkdir -p "$out/etc/depmod.d"
    echo "search updates built-in" > "$out/etc/depmod.d/rtw89-debugfs.conf"
    runHook postInstall
  '';

  meta = {
    description = "In-tree rtw89 Wi-Fi modules built with CONFIG_RTW89_DEBUGFS enabled";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.linux;
  };
}
