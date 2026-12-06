# nixos-flake

[![NixOS](https://img.shields.io/badge/NixOS-flake-6f79c1?style=for-the-badge&logo=nixos&logoColor=white)](https://nixos.org/)
[![Home Manager](https://img.shields.io/badge/Home%20Manager-included-92845c?style=for-the-badge&logo=home-assistant&logoColor=white)](https://github.com/nix-community/home-manager)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](./LICENSE)
[![GitHub last commit](https://img.shields.io/github/last-commit/sarisman84/nixos-flake?style=for-the-badge)](./)
[![NixOS channel](https://img.shields.io/badge/nixpkgs-nixos--unstable-4479c1?style=for-the-badge)](https://github.com/NixOS/nixpkgs/tree/nixos-unstable)

A [Nix](https://nixos.org/) flake for declaratively managing [NixOS](https://nixos.org/) hosts and their users. Each machine lives under `machine/<name>/`; `flake.nix` turns each one into a `nixosConfigurations` entry with a single `mkHost` call (assembler: `shared/configs/host-config.nix`).

Currently manages the `two-b` host (`x86_64-linux`, KDE Plasma) and the `spyro` user.

## Table of Contents

- [Repository layout](#repository-layout)
- [How it works](#how-it-works)
- [Installation](#installation)
  - [NixOS](#nixos)
  - [Nix (non-NixOS systems)](#nix-non-nixos-systems)
- [Development](#development)
- [Garbage collection](#garbage-collection)
- [Adding a host](#adding-a-host)
- [Adding a user module](#adding-a-user-module)
  - [System-specific (NixOS) modules](#system-specific-nixos-modules)
- [License](#license)

## Repository layout

```
flake.nix                  # flake inputs + outputs; nixosConfigurations via mkHost
flake.lock
machine/                   # one directory per host
  two-b/
    host.nix               #   host metadata (system, environment, sharedModules, diskoConfig, ...)
    configuration.nix      #   entry module: users, GC, bootloader, security
    hardware-configuration.nix, locale.nix, networking.nix, bluetooth.nix,
    audio.nix, fancontrol.nix
user/
  spyro/
    user.nix               # per-user metadata module (groups, isNormalUser, ...)
    modules/               # Home Manager modules (optional), imported via default.nix chain
    system/                # NixOS modules this user contributes (optional)
desktop-env/kde-plasma/    # Desktop environment module
shared/
  modules/                 # Shared NixOS modules (nvidia, general)
  configs/                 # mkHost assembler, user wiring, nixpkgs config
docs/adr/                  # Architecture decision records
```

## How it works

- `flake.nix` defines each host with one `mkHost` call — `nixosConfigurations.two-b = mkHost { name = "two-b"; }`. The assembler (`shared/configs/host-config.nix`) reads `machine/<name>/host.nix` (metadata: `system`, `environment`, `sharedModules`, `diskoConfig`, `permittedInsecurePackages`) and imports `machine/two-b/configuration.nix` plus disko (if configured), the desktop environment, shared modules, and the users' system modules — in that order (module order affects list-option merge order; see [ADR-0004](./docs/adr/0004-single-host-traditional-flake.md)).
- Home Manager is wired by `mkHost` — but only when at least one user contributes HM config: `home-manager.users` gets `homeManagerUsers` from the user pipeline — `shared/configs/user-config.nix` imports each `user/<name>/user.nix` metadata file (default: spyro, importing `user/spyro/modules/`, `stateVersion = "25.11"`) and derives the wiring, with `useGlobalPkgs` and `useUserPackages`.
- Per-user module trees are optional: a user gets system modules / Home Manager config only when `user/<name>/system` / `user/<name>/modules` exists (auto-detected; overridable via the `systemModules` / `homeManager` metadata bools in `user.nix`, or per host via the `overrides` argument of `getUserConfig` — precedence: host overrides > `user.nix` metadata > auto-detection). A user with neither directory still gets their `users.users.<name>` declaration. The `overrides` argument is keyed by username and takes a bool (both trees) or `{ systemModules, homeManager }` bools — e.g. a headless host declares its users but drops their workstation module trees: `getUserConfig ["spyro"] { spyro = { systemModules = false; homeManager = false; }; }`.
- Disk provisioning for fresh installs is handled by [disko](https://github.com/nix-community/disko) + [nixos-anywhere](https://github.com/nix-community/nixos-anywhere): a host opts in via `diskoConfig` in `host.nix`, and `nixos-anywhere --flake .#<name>` then partitions the target disk via disko automatically. Both tools are in the devShell.
- `pkgs` (nixos-unstable) and `pkgsStable` (nixos-26.05) are imported per-system inside `mkHost` with the shared package config from `shared/configs/pkgs-config.nix` (`allowUnfree`, `cudaSupport`, the gtk2 warning handler) merged with the host's `permittedInsecurePackages` from `machine/<name>/host.nix`.
- Special args passed to modules: `inputs` and `pkgsStable` (plus any `extraSpecialArgs`) — on both the NixOS and Home Manager sides.
- NixOS user declarations (`users.users.<name>`) come from the same pipeline: `user/<name>/user.nix` metadata (`groups`, `isNormalUser`, `isAdmin` — grants the `wheel` admin group — optional `homeDirectory`) → `users.users.<name>` (`isNormalUser`, `home`, `extraGroups`; `home` defaults to `/home/<name>`).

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

For fresh installs on a bare machine, use [nixos-anywhere](https://github.com/nix-community/nixos-anywhere) against this flake — hosts that declare a `diskoConfig` in `machine/<name>/host.nix` get their disk partitioned via [disko](https://github.com/nix-community/disko) automatically:

```bash
nix develop -c nixos-anywhere --flake .#<name> --target-host root@<ip>
```

See [Adding a host](#adding-a-host) for the disko setup.

### Nix (non-NixOS systems)

On a non-NixOS system with [Nix](https://nixos.org/download) (multi-user or single-user) installed, you can still use the flake's devShell:

```bash
nix develop github:sarisman84/nixos-flake
```

The devShell provides `nix`, `git`, `alejandra` (formatter), `shellcheck`, `jq`, `nixos-anywhere`, and `disko`.

> [!NOTE]
> The `nixosConfigurations` outputs are NixOS-specific and cannot be applied on a non-NixOS system. For pure Home Manager usage, use the [home-manager flake](https://github.com/nix-community/home-manager) pattern directly against `user/spyro/modules/`.

## Development

Enter the devShell:

```bash
nix develop .
```

Verify your changes (fastest first):

1. `nix flake check` — catches evaluation/syntax errors, no sudo needed.
2. `sudo nixos-rebuild build --flake .#two-b` — dry build (no switch).
3. `sudo nixos-rebuild switch --flake .#two-b --show-trace` — actual deploy.

Format Nix files with `alejandra <file>`; check shell scripts with `shellcheck <file>`.

## Garbage collection

Automatic Nix store garbage collection is configured directly in `machine/two-b/configuration.nix`:

- `nix.gc.automatic = true` — installs the `nix-gc` systemd service + timer.
- `nix.gc.dates = "weekly"` — the timer's cron schedule.
- `nix.gc.options = "--delete-older-than 300d"` — retention window (~10 months). Passed to `nix-collect-garbage`.
- `nix.settings.auto-optimise-store = true` — dedupes store paths.

> [!NOTE]
> The GC timer runs unattended, so `--delete-older-than` (not a bare `--delete-older-than 300`) is the safe choice: it prunes only generations older than the window, leaving recent rollbacks available.

## Adding a host

1. Create `machine/<name>/` with:
   - `host.nix` — host metadata (required fields: `system`; optional: `environment` — a `desktop-env/` directory name or `"headless"`, `sharedModules`, `diskoConfig`, `permittedInsecurePackages`).
   - `configuration.nix` plus its sibling modules (`locale.nix`, `networking.nix`, ...). For a machine you can reach, generate the hardware scan with `nixos-generate-config` and copy the files in.
2. Add one entry to `flake.nix`:

```nix
nixosConfigurations.<name> = mkHost {
  name = "<name>";
  userConfig = userConfig; # built once in flake.nix; see shared/configs/user-config.nix
  # Optional overrides: extraModules, extraSpecialArgs.
};
```

The full argument and metadata spec, with defaults and rationale, is documented at the top of `shared/configs/host-config.nix`.

### Disk provisioning with disko (for nixos-anywhere installs)

Instead of copying a `hardware-configuration.nix`, a host can declare its disk layout declaratively with [disko](https://github.com/nix-community/disko):

1. Add `machine/<name>/disk-config.nix` with a `disko.devices` config (GPT/LVM/LUKS/btrfs/... — see the [disko examples](https://github.com/nix-community/disko/tree/master/example)).
2. Set `diskoConfig = true;` in `machine/<name>/host.nix` — explicit opt-in; the config file name is fixed by convention (`disk-config.nix`).
3. Do **not** import `hardware-configuration.nix` — disko derives `fileSystems`, `boot`, and `swapDevices` from `disko.devices`.

`mkHost` then wires disko's NixOS module into the host, and `nixos-anywhere --flake .#<name> --target-host root@<ip>` partitions and formats the target disk automatically (it builds the host's `system.build.diskoScript`). From a NixOS installer ISO you can run the same layout manually: `disko --mode destroy,format,mount --flake .#<name>`.

## Adding a user module

User modules are Home Manager modules loaded per user. The user pipeline maps each user in `user/<name>/user.nix` (default: spyro) to that user's `user/<name>/modules/` **directory**, which resolves to `modules/default.nix`; that file's `imports` list is what actually pulls each module in. So a new module must be both created **and** referenced in the right `default.nix`.

> [!NOTE]
> The `modules/` directory is **optional**. A user without it (and without `system/`) still gets their `users.users.<name>` declaration, just no modules — useful for service accounts or users configured entirely from elsewhere. Set `homeManager = false;` in `user.nix` to keep the directory but drop the user from Home Manager wiring globally, or drop the user's module trees for a *single* host with the `overrides` argument in that host's `getUserConfig` call (see "How it works"). If no user contributes HM config, `mkHost` skips the Home Manager module entirely.

The current structure:

```
user/spyro/modules/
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
   - Top-level concern → `user/spyro/modules/<name>.nix`
   - Belongs under an existing category (e.g. `productivity/`) → `user/spyro/modules/productivity/<name>.nix`
   - New category → create `user/spyro/modules/<category>/default.nix` and put modules inside it.

2. **Reference it** in the `imports` list of the enclosing `default.nix`:
   - Top-level file → add `./<name>.nix` to `user/spyro/modules/default.nix`
   - File inside a category → add `./<name>.nix` to that category's `default.nix` (e.g. `user/spyro/modules/productivity/default.nix`)
   - A new category directory → add `./<category>` to `user/spyro/modules/default.nix`

3. **Write the module** as a Home Manager module:

   ```nix
   { pkgs, ... }:
   {
     home.packages = with pkgs; [
       # ...
     ];
   }
   ```

   Flake inputs are available as the `inputs` special arg (passed via `home-manager.extraSpecialArgs` by `mkHost`); `pkgsStable` is available alongside it.

4. Run `nix flake check`, then deploy with the `nixos-rebuild` command above.

> [!WARNING]
> A file that is created but not added to a `default.nix` `imports` list is silently ignored — only the `default.nix` chain is followed.

### System-specific (NixOS) modules

The `modules/` directory above holds **Home Manager** modules (per-user, `home.*` options). If a user needs to affect the **system** itself — NixOS options like `services.*`, `environment.*`, `boot.*`, `hardware.*` — they add a **system module** under `user/spyro/system/`.

These are wired in via `shared/configs/user-config.nix`'s `systemModules` (one entry per user that has a `user/<name>/system` directory — optional, auto-detected; overridable via the `systemModules` bool in `user.nix` or the per-host `overrides` argument), whose `default.nix` chain pulls them in:

```
user/spyro/system/
  default.nix            # imports ./modules
  modules/
    default.nix          # imports the modules below
    entertainment/
      default.nix
      rsi-launcher.nix
```

To add a system module:

1. Create the file under `user/spyro/system/modules/` (top-level or in a subcategory, same rules as Home Manager modules).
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
