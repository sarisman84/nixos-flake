{
  description = "NixOS configuration for two-b — traditional single-host flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.05";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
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
    system = "x86_64-linux";

    # Package-set config shared by the unstable and stable nixpkgs imports
    # (formerly shared/library/pkgs.nix).
    pkgsConfig = {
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
    };

    pkgs = import nixpkgs {
      inherit system;
      config = pkgsConfig;
    };

    pkgsStable = import inputs.nixpkgs-stable {
      inherit system;
      config = pkgsConfig;
    };
  in {
    lib.mkInstaller = import ./provisioning/media.nix {inherit nixpkgs;};
    lib.provisionHost = {
      hostName,
      admin,
      publicKey,
    }:
      import ./provisioning/host.nix {
        inherit nixpkgs admin publicKey;
        target = inputs.self.nixosConfigurations.${hostName};
        layout = import ./hosts/${hostName}/install-layout.nix;
      };

    nixosConfigurations.two-b = lib.nixosSystem {
      inherit pkgs system;

      specialArgs = {
        inherit inputs pkgsStable;
      };

      modules = [
        ./hosts/two-b/configuration.nix
        # Same module order as the retired builder library used
        # (see docs/adr/0004): desktop environment, shared modules, then
        # the NixOS modules contributed by the spyro user.
        ./desktop-env/kde-plasma
        ./shared/modules/general.nix
        ./users/spyro/system

        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "backup";
          home-manager.extraSpecialArgs = {
            inherit inputs pkgsStable;
          };
          home-manager.users.spyro = {
            imports = [./users/spyro/modules];
            home = {
              username = "spyro";
              homeDirectory = "/home/spyro";
              stateVersion = "25.11";
            };
          };
        }
      ];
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
          ];
          shellHook = ''
            echo "nixos-flake devShell — see AGENTS.md for layout, commands, and the check/build/deploy workflow."
          '';
        };
      }
    );
  };
}
