{ pkgs, pkgsStable, ... }:
{
  programs = {
    chromium = {
      package = pkgs.chromium;
      enable = true;
      extensions = [
        { id = "nngceckbapebfimnlniiiahkandclblb"; } # Bitwarden
        { id = "ddkjiahejlhfcafbddmgiahcphecmpfh"; } # Ublock Origin Lite
        { id = "mmioliijnhnoblpgimnlajmefafdfilb"; } # Shazam
        { id = "fmkadmapgofadopljbjfkapdkoienihi"; } # React Developer Tools
      ];
    };
  };
}
