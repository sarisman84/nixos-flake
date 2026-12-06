# Package-set config shared by the unstable and stable nixpkgs imports
# (formerly shared/library/pkgs.nix, then inline in flake.nix; moved here
# when mkHost took over the per-system nixpkgs imports).
{
  allowUnfree = true;
  cudaSupport = true;
  permittedInsecurePackages = [
    "electron-42.11.18"
    "rider-2026.2.4"
  ];
  # gtk2 is marked broken upstream (removal planned before NixOS 27.05,
  # https://github.com/NixOS/nixpkgs/issues/410814). It is still in the
  # closure via lutris (whose buildFHSEnv rootfs links it), and nixpkgs'
  # default problems matcher turns "broken" into an evaluation error, so
  # downgrade it to a warning until lutris drops gtk2.
  problems.handlers = {
    "gtk+".broken = "warn";
  };
}
