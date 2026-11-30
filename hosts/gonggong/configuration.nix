{
  config,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    ./power.nix

    ../../modules/nixos/bundle.nix

    ../../modules/nixos/services/docker.nix
    ../../modules/nixos/services/pufferpanel-lazymc.nix
  ];

  mySystem = {
    system = {
      hostName = "gonggong";
      regionalLocale = "sv_SE.UTF-8";
      passwordlessSudo = true;
    };

    network.allowedTCPPorts = [
      80
      443
      8080
      5657
      25565
    ];
    network.allowedUDPPorts = [
      24454
    ];

    performance.cpuVendor = "intel";

    services.pufferpanelLazymc = {
      serverId = "36324fc3";
      serverDirectory = "/var/lib/pufferpanel/servers/36324fc3";
      allowedHostnames = [ "bonecontrol.com" ];
      wakeOnlyWhitelist = true;
      mcVersion = "1.21.1";
      protocol = 767;
      sleepAfter = 1800;
      holdTimeout = 15;
      motd = {
        sleeping = "§5§kaaa§r §nAll the Mods X Aeronautics§r §5§kaaa§r\n§7Sleeping — §aJoin to wake (~1 min)";
        starting = "§5§kaaa§r §nAll the Mods X Aeronautics§r §5§kaaa§r\n§eWaking up... please wait (~1 min)";
        stopping = "§5§kaaa§r §nAll the Mods X Aeronautics§r §5§kaaa§r\n§7Entering standby...";
      };
      kickMessage = {
        starting = "§6ATM 10 Aeronautics is waking up!§r\n\n§7Cold start takes about 60 seconds.\nPlease reconnect in a moment.";
        stopping = "§7ATM 10 Aeronautics is entering standby.§r\n\nPlease reconnect in a moment to wake it again.";
      };
    };
  };

  networking.interfaces.enp2s0.wakeOnLan = {
    enable = true;
    policy = [ "magic" ];
  };

  security.acme = {
    acceptTerms = true;
    defaults.email = config.mySystem.user.email;
  };

  services.nginx = {
    enable = true;
    recommendedTlsSettings = true;
    recommendedOptimisation = true;
    recommendedProxySettings = true;
    clientMaxBodySize = "100m"; # Panel file uploads exceed nginx's 1m default.

    virtualHosts."bonecontrol.com" = {
      forceSSL = true;
      enableACME = true;
      locations."/".proxyPass = "http://127.0.0.1:8080";
      locations."/".proxyWebsockets = true;
    };
  };

  home-manager.users.${config.mySystem.user.username}.imports = [ ./home.nix ];

  system.stateVersion = "26.05";
}
