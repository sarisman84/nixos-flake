{ ... }:
{
  host = {
    name = "two-b";
    system = "x86_64-linux";
    desktopEnv = "kde-plasma";
    users = [ "spyro" ];
    utils.permittedInsecurePackages = [ "electron-42.11.18" "rider-2026.2.4" ];
    # Weekly automatic GC, keeping store generations ~10 months (see
    # shared/modules/garbage-collection.nix for the resulting NixOS options).
    utils.nixGC = {
      enable = true;
      dates = "weekly";
      deleteOlderThan = "300d";
    };
  };
}
