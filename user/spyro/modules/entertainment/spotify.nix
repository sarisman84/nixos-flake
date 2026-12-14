{ pkgs, ... }:
{
  home = {
    packages = with pkgs; [
      # spotify-qt
      # # librespot-based playback daemon that spotify-qt shells out to as a
      # # Spotify Connect device. Must be reachable via an absolute path in
      # # ~/.config/kraxarn/spotify-qt.json (Spotify.path); adding it here keeps
      # # it on PATH and out of GC reach.
      # spotifyd
      spotify
    ];
  };
}
