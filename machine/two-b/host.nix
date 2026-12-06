# Host metadata for two-b — the metadata half of the host pipeline, mirroring
# user/<name>/user.nix in the user pipeline. shared/configs/host-config.nix
# (mkHost) imports this file and derives the system assembly from it; the
# machine's actual NixOS settings live in the sibling configuration.nix.
#
# Fields:
#   system        — target system (e.g. "x86_64-linux"); drives the nixpkgs /
#                   nixpkgs-stable imports. Required.
#   environment   — host environment: the name of a directory under
#                   desktop-env/ (e.g. "kde-plasma"), or "headless" for a
#                   machine without a desktop environment. Defaults to
#                   "headless".
#   sharedModules — shared NixOS module names applied to this host; each entry
#                   resolves to shared/modules/<name>.nix (general: nix
#                   settings, flatpak, fonts, common packages; nvidia: GPU
#                   driver + Vulkan userspace). Defaults to ["general"].
#   diskoConfig   — disko config for nixos-anywhere installs (true →
#                   disko.nix in this directory, string → relative to it,
#                   path → as-is). two-b was installed before disko was
#                   adopted, so it keeps hardware-configuration.nix instead.
#                   Defaults to null (unset).
#   permittedInsecurePackages — nixpkgs config entries permitting packages
#                   marked insecure/broken upstream, applied to both nixpkgs
#                   imports. Defaults to [].
{...}: {
  system = "x86_64-linux";
  environment = "kde-plasma";
  sharedModules = [
    "general"
    "nvidia"
  ];
  # electron-based apps and JetBrains Rider ship versions nixpkgs marks
  # insecure; permitted on this host.
  permittedInsecurePackages = [
    "electron-42.11.18"
    "rider-2026.2.4"
  ];
}
