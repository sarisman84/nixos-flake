{ pkgs,lib, inputs , ... }:
{
    imports = [
       inputs.nix-flatpak.homeManagerModules.nix-flatpak
    ];
    programs = {
        obsidian.enable = true;
    };

    home = {
        packages = with pkgs; [
           godot
           figma-linux
           pandoc
           p7zip
           rar
           blender
           krita
        ];
    };
}