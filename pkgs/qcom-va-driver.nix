{
  lib,
  stdenv,
  fetchFromGitHub,
  meson,
  ninja,
  pkg-config,
  libva,
  libdrm,
  libgbm,
  libglvnd,
  vulkan-headers,
  vulkan-loader,
  glslang,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "qcom-va-driver";
  version = "1.2.0-unstable-2026-12-11";

  src = fetchFromGitHub {
    owner = "radxa-pkg";
    repo = "qcom-va-driver";
    rev = "f71edf3e38431fc23644f52c6f9db9772535cbe6";
    hash = "sha256-jbPdMjonNDDZ498qI8D++48HVm5T2hu13mHllJHuJM8=";
  };

  nativeBuildInputs = [
    meson
    ninja
    pkg-config
    glslang
  ];

  buildInputs = [
    libva
    libdrm
    libgbm
    libglvnd
    vulkan-headers
    vulkan-loader
  ];

  mesonFlags = [
    (lib.mesonEnable "cdsp_vpp" false) # Avoids Hexagon SDK downloads and GHC build-time deps.
    (lib.mesonEnable "gpu_copy" true)
    (lib.mesonEnable "vulkan_vpp" true)
    (lib.mesonOption "vpp_backend" "vulkan")
  ];

  passthru.mkKernelModule =
    kernel:
    stdenv.mkDerivation {
      pname = "qcom-iris-vaapi";
      version = "${finalAttrs.version}-${kernel.version}";
      src = kernel.src;

      nativeBuildInputs = kernel.moduleBuildDependencies;

      patches = [
        "${finalAttrs.src}/patches/0001-media-iris-support-decode-order-output-on-HFI-gen2.patch"
        "${finalAttrs.src}/patches/0002-media-iris-allow-larger-capture-buffer-pools-on-HFI-.patch"
        "${finalAttrs.src}/patches/0003-media-iris-Add-deblocking-filter-controls-for-HFI-ge.patch"
        "${finalAttrs.src}/patches/0004-media-iris-Preserve-timestamps-on-error-buffers.patch"
        "${finalAttrs.src}/patches/0005-media-iris-Recycle-decoder-buffers-for-non-display-p.patch"
      ];

      buildPhase = ''
        runHook preBuild
        make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build \
          M="$PWD/drivers/media/platform/qcom/iris" \
          CONFIG_VIDEO_QCOM_IRIS=m \
          -j"$NIX_BUILD_CORES" \
          modules
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build \
          M="$PWD/drivers/media/platform/qcom/iris" \
          CONFIG_VIDEO_QCOM_IRIS=m \
          INSTALL_MOD_PATH="$out" \
          INSTALL_MOD_DIR=updates \
          modules_install
        runHook postInstall
      '';

      meta = {
        description = "Patched qcom_iris module with decode-order and VA-API fixes for qcom-va-driver";
        license = lib.licenses.gpl2Only;
        platforms = lib.platforms.linux;
      };
    };

  meta = {
    description = "VA-API driver backed by Qualcomm Iris V4L2 stateful M2M";
    homepage = "https://github.com/radxa-pkg/qcom-va-driver";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
})
