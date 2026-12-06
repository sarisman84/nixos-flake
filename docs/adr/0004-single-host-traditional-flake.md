# Single-host traditional flake replaces the builder library

The flake managed exactly one host (`two-b`), yet assembled its `nixosSystem` at eval time through `shared/library/`: a directory-scanning builder read `host.nix`/`user.nix` metadata and synthesized the module list, specialArgs, and Home Manager wiring. We deleted the library and made `flake.nix` the traditional assembly point — explicit `nixosConfigurations.two-b`, host/user metadata dissolved into real NixOS options (`users.users`, `nix.gc`, the `nixpkgs` import config), Home Manager wiring inline. The module list in `flake.nix` keeps the builder's original order (configuration → desktop-env → shared modules → user system modules), because module order affects list-option merge order; with it preserved, the toplevel derivation is byte-identical to the pre-conversion one (verified by `toplevel.drvPath` equality).

## Consequences

- Adding a second host now means editing `flake.nix` and duplicating wiring — accepted: multi-host reuse was never exercised, and the traditional layout is easier to read.
- The builder's directory/name validation (`hosts/<dir>` must agree with `host.name`) disappeared with the scanner; `provisioning/proof/host.sh` lost its mismatch test and keeps only the public-boundary assertions.
- Dead weight removed in the same pass: the unused `anime-launchers`, `noctalia`, and `nuhxboard` inputs, the unreferenced `niri` desktop environment, the commented-out nuhxboard module import, and the unused `pfp` user option.
- Do not "simplify" `flake.nix` by folding the module list into `configuration.nix`'s imports: that reorders module evaluation and changes derivations (system-path manifest order, `etc`, systemd unit aggregation) even though the package set stays the same.

## Update

The provisioning machinery referenced above (`provisioning/`, `install-layout.nix`, `proof/host.sh`) was removed entirely afterwards in favor of `nixos-anywhere` for fresh installs; the host/user trees were flattened to root-level `host/` and `user/`. The toplevel derivation stayed byte-identical through both changes.
