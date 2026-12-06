{ pkgs,inputs, ... }:
{
    imports = [
       inputs.nix-flatpak.homeManagerModules.nix-flatpak
    ];

    home = {
      packages = with pkgs; [
         flatpak
         gnome-software
      ];
    };


    services.flatpak = {
       enable = true;
    };


}
