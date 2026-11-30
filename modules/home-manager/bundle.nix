{ ... }:

{
  imports = [
    ./cli/environment.nix
    ./cli/zsh.nix
    ./cli/ssh.nix
    ./cli/tools.nix
    ./cli/nix-add.nix
    ./cli/git.nix
  ];
}
