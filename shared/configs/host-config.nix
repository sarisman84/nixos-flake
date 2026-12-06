# mkHost — assemble a nixosSystem from a host spec. This is the derivation
# half of the host pipeline; it mirrors the user pipeline
# (shared/configs/user-config.nix + user/<name>/user.nix): each
# machine/<name>/host.nix is a plain metadata attrset, and mkHost derives the
# system, environment, and shared-module wiring from it.
#
# Imported once from flake.nix:
#
#   mkHost = import ./shared/configs/host-config.nix {
#     inherit inputs lib home-manager;
#     root = ./.;               # repo root; default paths hang off this
#   };
#
#   nixosConfigurations.two-b = mkHost {
#     name = "two-b";
#     inherit userConfig;
#   };
#
# Per-host metadata fields (returned by machine/<name>/host.nix):
#   system        — target system (e.g. "x86_64-linux"); drives the nixpkgs /
#                   nixpkgs-stable imports. Required.
#   environment   — host environment: the name of a directory under
#                   desktop-env/ (e.g. "kde-plasma"), or "headless" for a
#                   machine without a desktop environment. Defaults to
#                   "headless".
#   sharedModules — shared NixOS module names applied to the host; each entry
#                   resolves to shared/modules/<name>.nix. Defaults to
#                   ["general"]. Machine-specific settings belong in the
#                   machine's own configuration.nix imports instead.
#   diskoConfig   — disko config for nixos-anywhere installs. Resolution:
#                   true → machine/<name>/disko.nix (by convention); a string
#                   → resolved relative to the machine directory; a path →
#                   used as-is. When set, disko's NixOS module and the config
#                   join the module list, so `nixos-anywhere --flake .#<name>`
#                   partitions the target disk via disko automatically (it
#                   builds <config>.system.build.diskoScript). Hosts using
#                   disko must NOT import hardware-configuration.nix — disko
#                   derives fileSystems/boot/swapDevices from disko.devices
#                   (disko.enableConfig, true by default). Defaults to null
#                   (no disko wiring).
#   permittedInsecurePackages — nixpkgs config entries permitting packages
#                   marked insecure/broken upstream (e.g. "electron-42.11.18",
#                   "rider-2026.2.4"), applied to both the unstable and stable
#                   nixpkgs imports. A per-machine risk decision; defaults to
#                   [].
#
# Adding a host: create machine/<name>/ with host.nix (metadata),
# configuration.nix, and its hardware/locale/networking/etc. siblings, then
# add one mkHost entry to nixosConfigurations in flake.nix.
#
# User-dependent wiring (the NixOS user declarations, the users' NixOS
# modules, and the Home Manager users) arrives via the userConfig argument —
# flake.nix builds it from user-config.nix, which imports each
# user/<name>/user.nix metadata file and derives the wiring from it. Per-user
# module trees are optional: a user only gets system modules / Home Manager
# wiring when user/<name>/system resp. user/<name>/modules exists (or the
# user.nix metadata overrides it). mkHost wires the Home Manager module at
# all only when at least one user contributes Home Manager config.
#
# Module order is load-bearing (docs/adr/0004): machine configuration →
# disko → host environment → shared system modules → user system modules →
# extra modules → Home Manager wiring last.
{
  inputs,
  lib,
  home-manager,
  root,
}: let
  # Package-set config shared by both nixpkgs imports (allowUnfree, cuda,
  # the gtk2 warning handler, ...). Its own file so every host agrees; the
  # host's permittedInsecurePackages (see below) is merged on top in mkHost.
  pkgsConfigBase = import ./pkgs-config.nix;
in
  {
    # Hostname. Selects machine/<name>/ by convention; must match
    # networking.hostName set inside that configuration, and the directory
    # must contain the host.nix metadata file.
    name,
    # User-dependent wiring: nixosUsers, systemModules, homeManagerUsers.
    # Built in flake.nix from user-config.nix.
    userConfig,
    # --- escape hatches ------------------------------------------------------
    # Extra NixOS modules, appended after the user's system modules (still
    # before the Home Manager wiring).
    extraModules ? [],
    # Extra specialArgs, forwarded to both the NixOS and the Home Manager
    # side (alongside inputs and pkgsStable).
    extraSpecialArgs ? {},
  }: let
    # Per-host metadata: machine/<name>/host.nix is a function of the pipeline
    # context returning a plain attrset (fields documented at the top).
    hostMeta = import (root + /machine/${name}/host.nix) {inherit lib root;};

    # Shared package-set config plus this host's permitted insecure packages.
    pkgsConfig =
      pkgsConfigBase
      // {
        permittedInsecurePackages = hostMeta.permittedInsecurePackages or [];
      };

    system = hostMeta.system;
    environment = hostMeta.environment or "headless";
    sharedModuleNames = hostMeta.sharedModules or ["general"];

    pkgs = import inputs.nixpkgs {
      inherit system;
      config = pkgsConfig;
    };

    pkgsStable = import inputs.nixpkgs-stable {
      inherit system;
      config = pkgsConfig;
    };

    specialArgs =
      {
        inherit inputs pkgsStable;
      }
      // extraSpecialArgs;

    machineConfig = root + /machine/${name}/configuration.nix;
    # "headless" hosts import no desktop-environment module at all.
    hostEnvironment =
      if environment == "headless"
      then null
      else root + /desktop-env/${environment};
    sharedModules = map (entry: root + /shared/modules/${entry}.nix) sharedModuleNames;

    # disko config resolution (see the diskoConfig field docs at the top):
    # true → machine/<name>/disko.nix, string → relative to the machine
    # directory, path → as-is, null/false → no disko.
    diskoConfig = let
      configured = hostMeta.diskoConfig or null;
    in
      if configured == null || configured == false
      then null
      else if configured == true
      then root + /machine/${name}/disko.nix
      else if builtins.isString configured
      then root + /machine/${name}/${configured}
      else configured;
    # The disko module must precede anything that reads the derived
    # fileSystems/boot options; right after the machine config keeps it with
    # the other machine-level infrastructure.
    diskoModules =
      if diskoConfig == null
      then []
      else [inputs.disko.nixosModules.disko diskoConfig];

    # Home Manager is wired only when at least one user actually contributes
    # HM config (user-config.nix includes a user's modules/ dir only when it
    # exists, or when user.nix sets homeManager = true). Hosts whose users are
    # all system-only skip the HM module entirely.
    homeManagerUsers = userConfig.homeManagerUsers;
    enableHomeManager = homeManagerUsers != {};
  in
    lib.nixosSystem {
      inherit pkgs system specialArgs;

      modules =
        ([machineConfig] ++ diskoModules)
        ++ lib.optional (hostEnvironment != null) hostEnvironment
        ++ sharedModules
        ++ userConfig.systemModules
        ++ extraModules
        ++ [
          # NixOS user declarations (isNormalUser, home, extraGroups) derived
          # from user-config.nix's metadata.
          {
            users.users = userConfig.nixosUsers;
          }
        ]
        ++ lib.optionals enableHomeManager [
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.backupFileExtension = "backup";
            home-manager.extraSpecialArgs = specialArgs;
            home-manager.users = homeManagerUsers;
          }
        ];
    }
