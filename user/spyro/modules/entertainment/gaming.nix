{ pkgs, inputs, ... }:
let
  patched-moonlight = (pkgs.callPackage ./moonlight-qt-patched.nix { inherit pkgs; });

  nix-citizen = with pkgs.stdenv.hostPlatform; inputs.nix-citizen.packages.${system};
  nix-gaming = with pkgs.stdenv.hostPlatform; inputs.nix-gaming.packages.${system};
in
{

  imports = [
    inputs.nix-flatpak.homeManagerModules.nix-flatpak
  ];

  programs = {
    lutris.enable = true;
    # rsi-launcher = {
    #   enable = true;
    #   preCommands = ''
    #     export DXVK_NVAPI_SET_NGX_DEBUG_OPTIONS="DLSSIndicator=1,DLSSGIndicator=1"
    #     export VK_LOADER_LAYERS_ENABLE=VK_LAYER_MESA_vram_report_limit
    #     export VK_VRAM_REPORT_LIMIT_HEAP_SIZE=9216
    #     export VK_VRAM_REPORT_LIMIT_DEVICE_ID=0x10de:0x2208
    #   '';
    # };
  };

  home = {
    packages = with pkgs; [
      #moonlight-qt
      #patched-moonlight
      steam
      wineWow64Packages.stable
      winetricks
      protontricks
      wine-staging
      rusty-path-of-building
      (pkgs.callPackage ./exiled-exchange-2.nix {})
      #awakened-poe-trade
      prismlauncher
      jre
      crossmacro
      heroic
      packwiz
      #pcsx2
      # nix-citizen.rsi-launcher
      wowup-cf
    ];
  };

  services.flatpak.packages = [
    "com.modrinth.ModrinthApp"
    "community.pathofbuilding.PathOfBuilding"
    "sh.ppy.osu"
  ];

}
