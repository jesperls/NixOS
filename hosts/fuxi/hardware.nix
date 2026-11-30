{ lib, ... }:

{
  # Override x1e-nixos-config's 6.19 qcom_iris blacklist; V4L2 decode is stable on 7.3.x.
  boot.blacklistedKernelModules = lib.mkForce [ ];

  services.udev.extraRules = ''
    # Prevent accidental wakes from touchpad and PCIe root ports while keeping lid/power/keyboard wake.
    ACTION=="add", SUBSYSTEM=="i2c", KERNEL=="1-002c", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
    ACTION=="add", SUBSYSTEM=="pci", KERNEL=="0004:00:00.0|0006:00:00.0", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
  '';
}
