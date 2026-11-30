{ ... }:

{
  imports = [
    ./options

    ./core/boot.nix
    ./core/network.nix
    ./core/nix.nix
    ./core/locale.nix
    ./core/ssh.nix

    ./performance/optimizations.nix
    ./performance/scheduling.nix

    ./home-manager.nix
    ./users.nix
  ];
}
