# nixos-flake

[![NixOS](https://img.shields.io/badge/NixOS-flake-6f79c1?style=for-the-badge&logo=nixos&logoColor=white)](https://nixos.org/)
[![Home Manager](https://img.shields.io/badge/Home%20Manager-included-92845c?style=for-the-badge&logo=home-assistant&logoColor=white)](https://github.com/nix-community/home-manager)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](./LICENSE)
[![GitHub last commit](https://img.shields.io/github/last-commit/sarisman84/nixos-flake?style=for-the-badge)](./)
[![NixOS channel](https://img.shields.io/badge/nixpkgs-nixos--unstable-4479c1?style=for-the-badge)](https://github.com/NixOS/nixpkgs/tree/nixos-unstable)

A [Nix](https://nixos.org/) flake for declaratively managing a [NixOS](https://nixos.org/) host and its users. System configuration, Home Manager user configs, and the desktop environment all live in a single, version-controlled flake assembled directly in `flake.nix` — a traditional single-host layout.

Currently manages the `two-b` host (`x86_64-linux`, KDE Plasma) and the `spyro` user.

## Table of Contents

- [Repository layout](#repository-layout)
- [How it works](#how-it-works)
- [Installation](#installation)
  - [NixOS](#nixos)
  - [Nix (non-NixOS systems)](#nix-non-nixos-systems)
- [Development](#development)
- [Garbage collection](#garbage-collection)
- [Adding a user module](#adding-a-user-module)
  - [System-specific (NixOS) modules](#system-specific-nixos-modules)
- [License](#license)

## Repository layout

```
flake.nix                  # flake inputs + outputs; assembles nixosConfigurations.two-b
flake.lock
hosts/two-b/               # NixOS host config
  configuration.nix        #   entry module: users, GC, bootloader, security
  hardware-configuration.nix, locale.nix, networking.nix, bluetooth.nix,
  audio.nix, fancontrol.nix, install-layout.nix (provisioning)
users/spyro/
  modules/                 # Home Manager modules, imported via default.nix chain
  system/                  # NixOS modules this user contributes
desktop-env/kde-plasma/    # Desktop environment module
shared/modules/            # Shared NixOS modules (nvidia, general)
provisioning/              # Offline USB install machinery (see docs/provisioning.md)
docs/adr/                  # Architecture decision records
```

## How it works

- `flake.nix` defines `nixosConfigurations.two-b` with `lib.nixosSystem`, importing `hosts/two-b/configuration.nix` plus the desktop environment, shared modules, and the user's system modules — in that order (module order affects list-option merge order; see [ADR-0004](./docs/adr/0004-single-host-traditional-flake.md)).
- Home Manager is wired in the same file: `home-manager.users.spyro` imports `users/spyro/modules/`, with `useGlobalPkgs`, `useUserPackages`, and `stateVersion = "25.11"`.
- `pkgs` (nixos-unstable) and `pkgsStable` (nixos-26.05) are imported in `flake.nix` with the shared package config (`allowUnfree`, `cudaSupport`, `permittedInsecurePackages`, the gtk2 warning handler).
- Special args passed to modules: `inputs` and `pkgsStable` — on both the NixOS and Home Manager sides.
- NixOS users live in `hosts/two-b/configuration.nix` (`users.users.spyro`); the offline installer uses `lib.provisionHost` — see [provisioning](./docs/provisioning.md).

## Installation

### NixOS

This flake is a NixOS system configuration. Deploy the host with:

```bash
sudo nixos-rebuild switch --flake github:sarisman84/nixos-flake#two-b --show-trace
```

or, from a local clone:

```bash
sudo nixos-rebuild switch --flake ~/config/nixos-flake/#two-b --show-trace
```

Update the flake inputs and deploy in one step:

```bash
sudo nixos-rebuild switch --flake ~/config/nixos-flake/#two-b --upgrade --show-trace
```

### Nix (non-NixOS systems)

On a non-NixOS system with [Nix](https://nixos.org/download) (multi-user or single-user) installed, you can still use the flake's devShell:

```bash
nix develop github:sarisman84/nixos-flake
```

The devShell provides `nix`, `git`, `alejandra` (formatter), and `shellcheck`.

> [!NOTE]
> The `nixosConfigurations` outputs are NixOS-specific and cannot be applied on a non-NixOS system. For pure Home Manager usage, use the [home-manager flake](https://github.com/nix-community/home-manager) pattern directly against `users/spyro/modules/`.

## Development

Enter the devShell:

```bash
nix develop .
```

Verify your changes (fastest first):

1. `nix flake check` — catches evaluation/syntax errors, no sudo needed.
2. `sudo nixos-rebuild build --flake .#two-b` — dry build (no switch).
3. `sudo nixos-rebuild switch --flake .#two-b --show-trace` — actual deploy.

Format Nix files with `alejandra --format <file>`; check shell scripts with `shellcheck <file>`.

## Garbage collection

Automatic Nix store garbage collection is configured directly in `hosts/two-b/configuration.nix`:

- `nix.gc.automatic = true` — installs the `nix-gc` systemd service + timer.
- `nix.gc.dates = "weekly"` — the timer's cron schedule.
- `nix.gc.options = "--delete-older-than 300d"` — retention window (~10 months). Passed to `nix-collect-garbage`.
- `nix.settings.auto-optimise-store = true` — dedupes store paths.

> [!NOTE]
> The GC timer runs unattended, so `--delete-older-than` (not a bare `--delete-older-than 300`) is the safe choice: it prunes only generations older than the window, leaving recent rollbacks available.

## Adding a user module

User modules are Home Manager modules loaded per user. The `home-manager.users.spyro` wiring in `flake.nix` imports the user's `modules/` **directory**, which resolves to `modules/default.nix`; that file's `imports` list is what actually pulls each module in. So a new module must be both created **and** referenced in the right `default.nix`.

The current structure:

```
users/spyro/modules/
  default.nix            # imports the top-level modules below
  general.nix
  browser.nix
  communication.nix
  flatpak.nix
  entertainment/         # subcategory — has its own default.nix
    default.nix
  productivity/          # subcategory — has its own default.nix
    default.nix
    git.nix
    vscode/
    ...
```

To add a module:

1. **Create the file** in the appropriate place:
   - Top-level concern → `users/spyro/modules/<name>.nix`
   - Belongs under an existing category (e.g. `productivity/`) → `users/spyro/modules/productivity/<name>.nix`
   - New category → create `users/spyro/modules/<category>/default.nix` and put modules inside it.

2. **Reference it** in the `imports` list of the enclosing `default.nix`:
   - Top-level file → add `./<name>.nix` to `users/spyro/modules/default.nix`
   - File inside a category → add `./<name>.nix` to that category's `default.nix` (e.g. `users/spyro/modules/productivity/default.nix`)
   - A new category directory → add `./<category>` to `users/spyro/modules/default.nix`

3. **Write the module** as a Home Manager module:

   ```nix
   { pkgs, ... }:
   {
     home.packages = with pkgs; [
       # ...
     ];
   }
   ```

   Flake inputs are available as the `inputs` special arg (passed via `home-manager.extraSpecialArgs` in `flake.nix`); `pkgsStable` is available alongside it.

4. Run `nix flake check`, then deploy with the `nixos-rebuild` command above.

> [!WARNING]
> A file that is created but not added to a `default.nix` `imports` list is silently ignored — only the `default.nix` chain is followed.

### System-specific (NixOS) modules

The `modules/` directory above holds **Home Manager** modules (per-user, `home.*` options). If a user needs to affect the **system** itself — NixOS options like `services.*`, `environment.*`, `boot.*`, `hardware.*` — they add a **system module** under `users/spyro/system/`.

These are wired in via the `flake.nix` module list (`./users/spyro/system`), whose `default.nix` chain pulls them in:

```
users/spyro/system/
  default.nix            # imports ./modules
  modules/
    default.nix          # imports the modules below
    entertainment/
      default.nix
      rsi-launcher.nix
```

To add a system module:

1. Create the file under `users/spyro/system/modules/` (top-level or in a subcategory, same rules as Home Manager modules).
2. Reference it in the enclosing `system/modules/.../default.nix` `imports` list.
3. Write it as a **NixOS** module (note the different options and special args):

   ```nix
   { pkgs, ... }:
   {
     services.example.enable = true;
     environment.systemPackages = with pkgs; [ pkgs.example ];
   }
   ```

4. Run `nix flake check`, then deploy.

System modules receive the same special args as the rest of the system config (`inputs`, `pkgsStable`).

## License

This project is licensed under the [MIT License](./LICENSE).
