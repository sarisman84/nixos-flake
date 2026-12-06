{
  description = "NixOS host configurations — one machine/<name> tree per host, assembled by mkHost";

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

    # Host assembler — see shared/configs/host-config.nix for the spec.
    # Adding a host: a machine/<name>/ directory plus one entry in
    # nixosConfigurations; module assembly, the nixpkgs imports, and the
    # Home Manager wiring all live there now.
    mkHost = import ./shared/configs/host-config.nix {
      inherit inputs lib home-manager;
      root = ./.; # repo root; mkHost's default module paths hang off this
    };
  in {
    nixosConfigurations.two-b = mkHost {
      name = "two-b";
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
