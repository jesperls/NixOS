{ config, ... }:

{
  services.tailscale = {
    enable = true;
    openFirewall = true;
    useRoutingFeatures = "client";
    extraSetFlags = [ "--operator=${config.mySystem.user.username}" ];
  };

  networking.firewall.trustedInterfaces = [ config.services.tailscale.interfaceName ];
}
