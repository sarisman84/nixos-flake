# nixos-flake — Agent Guide

## Overview

A NixOS + Home Manager flake managing one host (`two-b`, `x86_64-linux`) and one user (`spyro`) as a traditional single-host flake: `flake.nix` assembles `nixosConfigurations.two-b` directly — there is no builder library. Outputs the NixOS system configuration and a shared devShell.

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues (via the `gh` CLI). See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Repo layout

```
flake.nix                  # flake inputs + outputs; assembles nixosConfigurations.two-b + devShells
flake.lock
hosts/two-b/               # NixOS host config
  configuration.nix        #   entry module: users.users, nix.gc, bootloader, security, per-concern imports
  hardware-configuration.nix, locale.nix, networking.nix, bluetooth.nix, audio.nix, fancontrol.nix
  install-layout.nix       #   offline-install disk layout (provisioning only)
users/spyro/
  modules/                 # Home Manager modules, imported via the default.nix chain
  system/                  # NixOS modules the user contributes (imported from flake.nix)
desktop-env/kde-plasma/    # Desktop environment module
shared/modules/            # Shared NixOS modules (nvidia.nix, general.nix)
provisioning/              # Offline USB install machinery (see docs/provisioning.md)
docs/adr/                  # Architecture decision records
AGENTS.md                  # this file
```

## How it works

- `flake.nix` builds `nixosConfigurations.two-b` with `lib.nixosSystem`; its module list is `hosts/two-b/configuration.nix`, `desktop-env/kde-plasma`, `shared/modules/general.nix`, `users/spyro/system`, then the Home Manager wiring. **Keep this order** — module order affects list-option merge order and therefore derivations (see `docs/adr/0004`).
- `configuration.nix` holds the host-level settings: `networking.hostName`, `users.users.spyro` (groups incl. `video`), `nix.gc.*` + `auto-optimise-store`, bootloader, run0/sudo, stateVersion.
- Home Manager wiring lives in `flake.nix`: `home-manager.users.spyro` imports `users/spyro/modules/`, `useGlobalPkgs`/`useUserPackages`/`backupFileExtension = "backup"`, `stateVersion = "25.11"`.
- `pkgs` (nixos-unstable) and `pkgsStable` (nixos-26.05) are imported in `flake.nix` with the shared `pkgsConfig` (`allowUnfree`, `cudaSupport`, `permittedInsecurePackages`, gtk2 warn handler).
- SpecialArgs on both sides: `inputs` and `pkgsStable`. Home Manager modules reference flake inputs as `inputs` (formerly `flake-inputs`).

## Conventions

- Add a user module → drop a `.nix` file into `users/spyro/modules/` **and** reference it in the enclosing `default.nix`'s `imports` (unreferenced files are silently ignored).
- Add a system module → same under `users/spyro/system/modules/`; the tree is imported wholesale from `flake.nix`.
- Add a host-level setting → `hosts/two-b/configuration.nix` or a new per-concern `.nix` there.
- `pkgs` = nixos-unstable; `pkgsStable` = nixos-26.05.
- Never commit `env/*.env` (gitignored; holds API keys).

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

These are defined in `users/spyro/modules/productivity/bash/commands.sh` (loaded via `programs.bash.initExtra`). They only work in an interactive bash shell:

| Command | What it does |
|---|---|
| `config build two-b` | **Deploy** — `sudo nixos-rebuild switch --flake ~/config/nixos-flake/#two-b --show-trace` (needs password; sudo is run0-aliased) |
| `config update two-b` | `nix flake update` + deploy with `--upgrade` |
| `config clear` | GC + switch boot config |
| `config` | Open the flake in VSCode |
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

### Offline provisioning

- `lib.provisionHost { hostName, admin, publicKey }` returns `system` and `media`. Only fresh installations use `hosts/<name>/install-layout.nix`. See [operator workflow](docs/provisioning.md).
- Run `python3 provisioning/proof/run.py` from the repository root for the offline KVM install proof. It uses disposable images and never opens a physical target disk.

### DevShell

```bash
nix develop .           # enter devShell
```
Packages available: `nix`, `git`, `alejandra`, `shellcheck`, `jq`.
- Format a file: `alejandra --format <file>` (repo is *not* currently alejandra-formatted — only format files you touch).
- Check formatting: `alejandra --check <file>`.
- Validate shell scripts: `shellcheck <file>`.

## Gotchas

- Configure models and native TTL in `~/.config/llama-swap/config.yaml`, then run `systemctl --user restart llama-swap`. The `llama-swap` launcher opens the local web UI.
- `env/*.env` files are gitignored (API keys for figma/stitch). Never commit or read secrets into flake output.
- `sudo` is actually `run0` with `enableSudoAlias` and `wheelNeedsPassword = true` — deploy commands prompt for a password and won't run unattended.
- OpenCode settings, including MCP servers, are user-managed in `~/.config/opencode/`.
- `AGENTS.md` (the persistent agent instructions) is flake-managed: source is `users/spyro/modules/productivity/llm-agent/AGENTS.md`, deployed to `~/.config/opencode/AGENTS.md`. Edit the source in the flake, not the deployed copy. Note: `nix flake check` evaluates from a git-derived store path, so **untracked** files won't appear there — commit (or at least `git add`) before checking.
- The module order in `flake.nix`'s `nixosConfigurations.two-b` is load-bearing: folding `desktop-env`/`shared/modules`/`users/spyro/system` into `configuration.nix`'s imports reorders module evaluation and changes derivations even though the package set stays identical. See `docs/adr/0004`.
