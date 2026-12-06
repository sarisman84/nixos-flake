# mkHost — assemble a nixosSystem from a small host spec.
#
# Imported once from flake.nix:
#
#   mkHost = import ./shared/configs/host-config.nix {
#     inherit inputs lib home-manager;
#     root = ./.;               # repo root; default paths hang off this
#   };
#
#   nixosConfigurations.two-b = mkHost { name = "two-b"; };
#
# Adding a host: create machine/<name>/configuration.nix (plus its
# hardware/locale/networking/etc. siblings), then add one mkHost entry to
# nixosConfigurations in flake.nix. Everything else has a default.
#
# User-dependent wiring (the user's NixOS modules and the Home Manager
# users) is centralized in user-config.nix, not in mkHost's arguments.
#
# Module order is load-bearing (docs/adr/0004): machine configuration →
# host environment → shared system modules → user system modules →
# extra modules → Home Manager wiring last.
{
  inputs,
  lib,
  home-manager,
  root,
}: let
  # Package-set config shared by both nixpkgs imports (allowUnfree, cuda,
  # the gtk2 warning handler, ...). Its own file so every host agrees.
  pkgsConfig = import ./pkgs-config.nix;

  # User-dependent wiring: systemModules + users. See user-config.nix.
  userConfig = import ./user-config.nix {
    inherit inputs lib root;
  };
in
  {
    # Hostname. Selects machine/<name>/configuration.nix by convention; must
    # match networking.hostName set inside that configuration.
    name,
    # Target system; drives the nixpkgs / nixpkgs-stable imports.
    system ? "x86_64-linux",
    # Host environment: the name of a directory under desktop-env/ (e.g.
    # "kde-plasma").
    hostEnv ? "kde-plasma",
    # Shared NixOS module names applied to every host; each entry resolves to
    # shared/modules/<name>.nix (general: nix settings, flatpak, fonts, common
    # packages). Machine-specific extras like nvidia belong in the machine's
    # own configuration.nix imports instead.
    sharedSystemModules ? ["general"],
    # --- escape hatches ------------------------------------------------------
    # Extra NixOS modules, appended after the user's system modules (still
    # before the Home Manager wiring).
    extraModules ? [],
    # Extra specialArgs, forwarded to both the NixOS and the Home Manager
    # side (alongside inputs and pkgsStable).
    extraSpecialArgs ? {},
  }: let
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
    hostEnvironment = root + /desktop-env/${hostEnv};
    sharedModules = map (entry: root + /shared/modules/${entry}.nix) sharedSystemModules;
  in
    lib.nixosSystem {
      inherit pkgs system specialArgs;

      modules =
        [
          machineConfig
          hostEnvironment
        ]
        ++ sharedModules
        ++ userConfig.systemModules
        ++ extraModules
        ++ [
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.backupFileExtension = "backup";
            home-manager.extraSpecialArgs = specialArgs;
            home-manager.users = userConfig.users;
          }
        ];
    }
