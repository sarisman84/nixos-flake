{ pkgs, ... }:
{
  imports = [
    ./rsi-launcher.nix
    ./maplestory.nix
  ];

  environment.systemPackages = [
    pkgs.crossmacro
  ];
}
