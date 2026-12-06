{
  description = "NixOS host configurations — one machine/<name> tree per host, assembled by mkHost";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.05";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Machine provisioning: disko does declarative disk partitioning,
    # nixos-anywhere installs NixOS on a remote machine over SSH and drives
    # disko automatically. Hosts opt in via the `diskoConfig` field in
    # machine/<name>/host.nix (wiring: shared/configs/host-config.nix).
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-anywhere = {
      url = "github:nix-community/nixos-anywhere";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.disko.follows = "disko";
    };

    nix-flatpak = {
      url = "github:gmodena/nix-flatpak/?ref=latest";
    };

    nix-citizen = {
      url = "github:LovingMelody/nix-citizen";
      inputs.nix-gaming.follows = "nix-gaming";
    };

    nix-gaming = {
      url = "github:fufexan/nix-gaming";
    };

    openchamber.url = "github:sarisman84/openchamber-nix";

    penpot-mcp = {
      url = "github:sarisman84/penpot-mcp-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    modeldesk.url = "github:sarisman84/modeldesk";
  };

  outputs = inputs @ {
    nixpkgs,
    home-manager,
    ...
  }: let
    lib = nixpkgs.lib;
    root = ./.; # repo root; default module paths hang off this

    # Host assembler — see shared/configs/host-config.nix for the spec. It
    # reads each machine/<name>/host.nix metadata file (system, environment,
    # shared modules). Adding a host: a machine/<name>/ directory (host.nix +
    # configuration.nix + siblings) plus one entry in nixosConfigurations.
    configureHost = import ./shared/configs/host-config.nix {
      inherit inputs lib home-manager root;
    };

    # User wiring: user-config.nix imports each user/<name>/user.nix metadata
    # file and derives the NixOS user declarations, the per-user system
    # modules, and the Home Manager users from it.
    getUserConfig = import ./shared/configs/user-config.nix {
      inherit inputs lib root;
    };
  in {
    nixosConfigurations.two-b = configureHost {
      name = "two-b";
      # No per-host module overrides: spyro gets his full module trees here.
      userConfig = getUserConfig ["spyro"] {};
    };

    # Headless lab machine, installed via nixos-anywhere (disko-managed —
    # see machine/sp-nixos-lab/disk-config.nix). spyro gets the NixOS user
    # declaration (SSH/admin access) but NOT the workstation module trees:
    # the per-host overrides drop user/spyro/system and the Home Manager
    # wiring for this host only.
    nixosConfigurations.sp-nixos-lab = configureHost {
      name = "sp-nixos-lab";
      userConfig = getUserConfig ["spyro"] {
        spyro = {
          systemModules = false;
          homeManager = false;
        };
      };
    };

    devShells = lib.genAttrs ["x86_64-linux" "aarch64-linux"] (
      system: let
        pkgs = nixpkgs.legacyPackages.${system};
      in {
        default = pkgs.mkShell {
          packages = [
            pkgs.nix
            pkgs.git
            pkgs.alejandra
            pkgs.shellcheck
            pkgs.jq
            # Machine provisioning: nixos-anywhere installs a host from this
            # flake over SSH (disko-driven partitioning); disko alone
            # partitions/formats disks when booting from an installer ISO.
            inputs.nixos-anywhere.packages.${system}.default
            inputs.disko.packages.${system}.disko
          ];
          shellHook = ''
            echo "nixos-flake devShell — see AGENTS.md for layout, commands, and the check/build/deploy workflow."
          '';
        };
      }
    );
  };
}
