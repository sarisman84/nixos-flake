{pkgs, ...}: {
  imports = [
    ./remarkable-tablet.nix
  ];

  virtualisation.docker = {
    enable = true;
  };
}
