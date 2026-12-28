# nixos-flake — Agent Guide

## Overview

A NixOS + Home Manager flake managing one host (`two-b`, `x86_64-linux`) and one user (`spyro`), multi-host ready via `mkHost`: `flake.nix` declares each host with one `mkHost { name = ...; }` call (assembler: `shared/configs/host-config.nix`) — there is no directory-scanning builder. Outputs the NixOS system configurations and a shared devShell.

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues (via the `gh` CLI). See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Repo layout

```
flake.nix                  # flake inputs + outputs; nixosConfigurations via mkHost + devShells
flake.lock
machine/                   # one directory per host
  two-b/
    host.nix               #   host metadata (system, environment, sharedModules, diskoConfig, ...)
    configuration.nix      #   entry module: users.users, nix.gc, bootloader, security, per-concern imports
    hardware-configuration.nix, locale.nix, networking.nix, bluetooth.nix, audio.nix, fancontrol.nix
  sp-nixos-lab/
    host.nix               #   disko-managed install target (diskoConfig = true)
    configuration.nix, locale.nix, networking.nix
    disk-config.nix        #   disko layout: nvme0n1 = 1G ESP (/boot) + ext4 root; sda = ext4 /mnt/delta
    dns.nix                #   dnsmasq (*.lab.internal wildcard) + avahi + resolved self-delegation
    caddy.nix              #   reverse proxy for the lab's container stacks (tls internal) + public pack-host vhost
    samba.nix              #   /mnt/delta share + WS-Discovery
    containers/            #   declarative docker-compose stacks (services.labStacks): default.nix = module, stacks.nix = declarations
user/
  spyro/
    user.nix               # per-user metadata attrset (groups, isNormalUser, isAdmin, homeDirectory)
    modules/               # Home Manager modules (optional), imported via the default.nix chain
    system/                # NixOS modules the user contributes (optional; imported via mkHost)
desktop-env/kde-plasma/    # Desktop environment module
shared/
  modules/                 # Shared NixOS modules (nvidia.nix, general.nix)
  configs/                 # mkHost assembler (host-config.nix), user wiring (user-config.nix), nixpkgs config (pkgs-config.nix)
docs/                      # guides (sp-nixos-lab.md, lab-kde-smb.md), ADRs (adr/), research notes (research/)
AGENTS.md                  # this file
```

## How it works

- `flake.nix` imports the `mkHost` assembler from `shared/configs/host-config.nix` and declares each host with one call: `nixosConfigurations.two-b = mkHost { name = "two-b"; userConfig = ...; }`. mkHost reads `machine/<name>/host.nix` (metadata: `system`, `environment`, `sharedModules`, `diskoConfig`, `permittedInsecurePackages`) and assembles the module list — `machine/<name>/configuration.nix`, disko (if configured), `desktop-env/<environment>`, `shared/modules/<name>.nix`, `user/<name>/system`, extra modules, then the Home Manager wiring. **Keep this order** — module order affects list-option merge order and therefore derivations (see `docs/adr/0004`).
- `machine/<name>/configuration.nix` holds the host-level settings: `networking.hostName`, `nix.gc.*` + `auto-optimise-store`, bootloader, run0/sudo, stateVersion. NixOS user declarations (`users.users.<name>`) come from the user pipeline instead — see below.
- Adding a host: create `machine/<name>/` (host.nix + configuration.nix + siblings) and add one `mkHost { name = "<name>"; userConfig = ...; }` entry to `nixosConfigurations` (`name` and `userConfig` are required; `extraModules`, `extraSpecialArgs` have defaults — spec at the top of `shared/configs/host-config.nix`).
- Disk provisioning (nixos-anywhere + disko): a host opts in by setting `diskoConfig = true` in `host.nix` — explicit opt-in; unset/false means no disko, and the config file is expected at `machine/<name>/disk-config.nix` (by convention). mkHost then adds disko's NixOS module + the config, so `nixos-anywhere --flake .#<name> --target-host root@<ip>` partitions the target disk automatically (it builds `config.system.build.diskoScript`). Hosts using disko must NOT import `hardware-configuration.nix` — disko derives `fileSystems`/`boot`/`swapDevices` from `disko.devices`. `two-b` was installed before disko and keeps `hardware-configuration.nix`.
- User wiring is a pipeline built in `flake.nix`: it passes a `names` list to `shared/configs/user-config.nix`, which imports each `user/<name>/user.nix` metadata file (a plain attrset: `groups`, `isNormalUser`, `isAdmin` — grants `wheel`, the admin group — optional `homeDirectory`, `systemModules`/`homeManager` bool overrides) and derives `nixosUsers` (`users.users.<name>`: `isNormalUser`, `home`, `extraGroups`; `homeDirectory` defaults to `/home/<name>`), `systemModules` (`user/<name>/system`), and `homeManagerUsers` from it. The second argument, `overrides` (pass `{}` for none), is a per-host module override keyed by username: a bool (applies to both trees) or `{ systemModules, homeManager }` bools, taking precedence over the `user.nix` metadata — e.g. `sp-nixos-lab` declares spyro but drops both module trees (headless machine). The result is passed to mkHost as `userConfig`.
- Home Manager and system modules are **optional per user**: `user/<name>/system` and `user/<name>/modules` only need to exist for the user to contribute them (auto-detected; overridable via the `systemModules`/`homeManager` metadata bools or the per-host `overrides` argument — precedence: host overrides > user.nix metadata > auto-detection). A user with neither directory still gets their `users.users.<name>` declaration. mkHost wires the Home Manager module at all only when at least one user contributes HM config; otherwise `home-manager.users` is skipped entirely. HM wiring itself: `home-manager.users` gets `homeManagerUsers` (each user maps to `user/<name>/modules/`, `stateVersion = "25.11"`), with `useGlobalPkgs`/`useUserPackages`/`backupFileExtension = "backup"`.
- `pkgs` (nixos-unstable) and `pkgsStable` (nixos-26.05) are imported per-system inside mkHost with the shared config from `shared/configs/pkgs-config.nix` (`allowUnfree`, `cudaSupport`, gtk2 warn handler) merged with the host's `permittedInsecurePackages` from `machine/<name>/host.nix`.
- SpecialArgs on both sides: `inputs` and `pkgsStable` (plus any `extraSpecialArgs`). Home Manager modules reference flake inputs as `inputs` (formerly `flake-inputs`).

## Conventions

- Add a user module → drop a `.nix` file into `user/spyro/modules/` **and** reference it in the enclosing `default.nix`'s `imports` (unreferenced files are silently ignored).
- Add a system module → same under `user/spyro/system/modules/`; the tree is imported wholesale via user-config.nix's `systemModules`.
- Add a user → create `user/<name>/` with `user.nix` (metadata attrset: `groups`, `isNormalUser`, optional `isAdmin`/`homeDirectory`), then add the name to `names` in `flake.nix`. `modules/` (Home Manager) and `system/` (NixOS modules) are **optional** — include only what the user needs; a user with neither still gets their `users.users.<name>` declaration.
- Add a host-level setting → `machine/<name>/configuration.nix` or a new per-concern `.nix` there.
- Add a host → `machine/<name>/` directory (host.nix + configuration.nix + siblings) + one `mkHost` entry in `flake.nix` (required: `name`, `userConfig`). For nixos-anywhere installs, set `diskoConfig = true` in host.nix and add `disk-config.nix`; don't import `hardware-configuration.nix` there.
- `pkgs` = nixos-unstable; `pkgsStable` = nixos-26.05.
- Never commit `env/*.env` (gitignored; holds API keys).
- Add a lab container stack → declare it in `machine/sp-nixos-lab/containers/stacks.nix` (loopback-only ports, named/absolute volumes, no secrets) + add the Caddy vhost in `machine/sp-nixos-lab/caddy.nix`. Stacks auto-start on boot and are re-applied on every deploy — semantics in `machine/sp-nixos-lab/containers/default.nix`, overview in `docs/sp-nixos-lab.md`.

## Version Control

- Commits should be concise and use an appropriate prefix (e.g. `feat:`, `fix:`, `chore:`, `refactor:`, `docs:`).
- Always ask the user to validate your work before committing or pushing to the repo.
- When the user asks you to create a pull request, query them about how to describe the changes made thus far in the current branch. Ensure that you list all of the additions, removals and overall changes made on the current working branch as well as all of the tests that you have done. Furthermore, ensure that the metadata is set appropriately, assigning the user as an owner of the PR as well as giving the correct label for said PR.
- **Always update existing PRs** when new commits are pushed to the branch. Update the PR body to reflect all changes, tests, and validation steps.

### PR Labels

| Label | Description |
|---|---|
| `bug` | Something isn't working |
| `fix` | Fixes a bug or deprecation |
| `enhancement` | New feature or request |
| `refactor` | Code restructuring without changing behavior |
| `documentation` | Improvements or additions to documentation |

## Commands

### Deploy / config (bash functions — interactive shell only)

These are defined in `user/spyro/modules/productivity/bash/commands.sh` (loaded via `programs.bash.initExtra`). They only work in an interactive bash shell:

| Command | What it does |
|---|---|
| `config build two-b` | **Deploy** — `sudo nixos-rebuild switch --flake ~/config/nixos-flake/#two-b --show-trace` (needs password; sudo is run0-aliased) |
| `config build -r two-b user@<ip>` | **Remote deploy** — `nixos-rebuild switch --target-host user@<ip> --use-remote-sudo`: builds locally, switches an *existing* remote system over SSH (target user needs passwordless sudo; no disk wipe) |
| `config build --fresh-install two-b user@<ip>` | **Fresh install** — nixos-anywhere full install on `<user@ip>` (disko WIPES the target disks) |
| `config update two-b` | `nix flake update` + deploy with `--upgrade` |
| `config update -r two-b user@<ip>` | `nix flake update` + remote deploy |
| `config update --fresh-install two-b user@<ip>` | `nix flake update` + full nixos-anywhere reinstall (disks WIPED) |
| `config build -l` / `config update -l` | List the hosts declared in the flake's `nixosConfigurations` (no host needed) |
| `config clear` | GC + switch boot config |
| `config prune [N]` | Delete all but the newest N local system generations. With no N, keeps only the latest deployment; `N` can also be set via `$NIXOS_KEEP_GENERATIONS`. Not run by `config build` anymore |
| `config edit` | Open the flake in VSCode |
| `config --help` / `config -h` / bare `config` | Show all commands (config subcommands + other shortcuts) |
| `check` | `git status` |
| `commit -m "msg"` | `git add . && git commit -m` |
| `push` / `pull --rebase` | Git push/pull |
| `branch create/switch/list` | Branch shortcuts |
| `repo link <url>` | Add remote |

**For non-interactive / automated use** (e.g. an agent shell), call the underlying command directly:
```bash
sudo nixos-rebuild switch --flake ~/config/nixos-flake/#two-b --show-trace
```

### Verification workflow (3 tiers)

1. **`nix flake check`** — fast, read-only, no sudo. Run after *every* edit. Catches evaluation/syntax errors.
2. **`sudo nixos-rebuild build --flake .#two-b`** — dry build (no switch). Proves the system builds. Use before committing.
3. **`config build two-b`** (or the sudo equivalent) — actual deploy. Only when you want it live.

**Caveat:** `check`/`build` prove evaluation/build, not runtime correctness; a real deploy is the final test.

### Fresh installs

Fresh installations use [nixos-anywhere](https://github.com/nix-community/nixos-anywhere) against this flake (the former offline USB installer was removed). Both `nixos-anywhere` and `disko` are in the devShell:

```bash
# Remote install over SSH (target must be reachable + kexec-capable).
# If the host has diskoConfig set in machine/<name>/host.nix, nixos-anywhere
# partitions the disk via disko automatically — no extra flags needed.
nix develop -c nixos-anywhere --flake .#<name> --target-host root@<ip>

# Booting from a NixOS installer ISO instead: run disko manually, then install.
disko --mode destroy,format,mount --flake .#<name>   # or a plain disko config file
```

Hosts that want disko-driven installs set `diskoConfig = true` (config at `machine/<name>/disk-config.nix`), and must not import `hardware-configuration.nix`. `two-b` keeps its hardware-configuration.nix (installed before disko). `sp-nixos-lab` is disko-managed via `machine/sp-nixos-lab/disk-config.nix` (nvme0n1 = 1G ESP + ext4 root; sda = ext4 /mnt/delta):

```bash
nix develop -c nixos-anywhere --flake .#sp-nixos-lab --target-host root@<ip>
```

The interactive `config build --fresh-install <host> <user@ip>` / `config update --fresh-install <host> <user@ip>` commands wrap exactly this invocation (via `nix develop -c` from the repo dir), so they also work outside the devShell. Both are full installs — disko wipes the target disks. For password-auth targets (no SSH key on the installer yet), `export SSHPASS` first (e.g. `read -rs SSHPASS && export SSHPASS` to keep it out of history) — the commands detect `SSHPASS` and pass nixos-anywhere `--env-password`.

**Deploy vs. fresh install:** `-r/--remote` does NOT install anything — it remotely *deploys* onto a system that already runs NixOS: `nixos-rebuild switch --flake .#<host> --target-host <user@ip> --use-remote-sudo` (closure built locally, switched over SSH; the target user needs SSH key access + passwordless sudo). The destructive nixos-anywhere path lives only behind `--fresh-install`. `-r` and `--fresh-install` are mutually exclusive. Generation pruning stays local-only and is skipped for both remote paths.

### DevShell

```bash
nix develop .           # enter devShell
```
Packages available: `nix`, `git`, `alejandra`, `shellcheck`, `jq`, `nixos-anywhere`, `disko`.
- Format a file: `alejandra <file>` (repo is *not* currently alejandra-formatted — only format files you touch).
- Check formatting: `alejandra --check <file>`.
- Validate shell scripts: `shellcheck <file>`.

## Gotchas

- Configure models and native TTL in `~/.config/llama-swap/config.yaml`, then run `systemctl --user restart llama-swap`. The `llama-swap` launcher opens the local web UI.
- `env/*.env` files are gitignored (API keys for figma/stitch). Never commit or read secrets into flake output.
- `sudo` is actually `run0` with `enableSudoAlias` and `wheelNeedsPassword = true` — deploy commands prompt for a password and won't run unattended.
- OpenCode settings, including MCP servers, are user-managed in `~/.config/opencode/`.
- `AGENTS.md` (the persistent agent instructions) is flake-managed: source is `user/spyro/modules/productivity/llm-agent/AGENTS.md`, deployed to `~/.config/opencode/AGENTS.md`. Edit the source in the flake, not the deployed copy. Note: `nix flake check` evaluates from a git-derived store path, so **untracked** files won't appear there — commit (or at least `git add`) before checking.
- The module order in `flake.nix`'s `nixosConfigurations.two-b` is load-bearing: folding `desktop-env`/`shared/modules`/`user/spyro/system` into `configuration.nix`'s imports reorders module evaluation and changes derivations even though the package set stays identical. See `docs/adr/0004`.
- sp-nixos-lab services: the `lab.internal` DNS zone, the lab's DHCP address, and two-b's resolver delegate must stay in sync — `labIPv4` in `machine/sp-nixos-lab/dns.nix` and `DNS=` in `machine/two-b/networking.nix` (both currently `192.168.10.157`; the lab itself is DHCP, so the router needs a reservation). Docker's published ports bypass the host firewall via DNAT — that's why lab stacks bind to `127.0.0.1` and Caddy fronts them. Samba passwords are out-of-band (`smbpasswd -a spyro` on the lab). Full guide: `docs/sp-nixos-lab.md`.
- The `binsh` activation snippet keeps `/bin` as a symlink to `usr/bin`. A leftover `/.bin.tmp` **directory** at `/` (from an old failed activation) breaks it: `ln -sfn usr/bin /.bin.tmp` then creates `/.bin.tmp/bin` inside the directory, and the following `mv` refuses directory-onto-symlink (`mv: cannot overwrite non-directory '/bin' with directory '/.bin.tmp'`). If activation dies on that mv, check `ls -ld /.bin.tmp`; a directory there is leftover garbage — remove it (`sudo rm -rf /.bin.tmp`) and redeploy.
- reMarkable Paper Pro drawing tablet: `services.remarkable-tablet` (module in `user/spyro/system/modules/productivity/remarkable-tablet.nix`, enabled on two-b) streams the tablet's pen events over SSH and re-injects them via `uinput` as a virtual pen tablet — nothing installed on the tablet. Tablet prerequisites: Developer Mode (factory-resets the device) + two-b's public key (`~/.ssh/remarkable_tablet_ed25519.pub`) in the tablet's `/root/.ssh/authorized_keys`; USB gadget address is `10.11.99.1`. Upstream's Paper Pro profile is experimental — axis ranges may need calibrating against the real device (capture with `evtest` over SSH). Krita on Wayland needs `QT_QPA_PLATFORM=xcb`.
