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
    configuration.nix      #   entry module: users.users, nix.gc, bootloader, security, per-concern imports
    hardware-configuration.nix, locale.nix, networking.nix, bluetooth.nix, audio.nix, fancontrol.nix
user/
  modules/                 # Home Manager modules, imported via the default.nix chain
  system/                  # NixOS modules the user contributes (imported via mkHost)
desktop-env/kde-plasma/    # Desktop environment module
shared/
  modules/                 # Shared NixOS modules (nvidia.nix, general.nix)
  configs/                 # mkHost assembler (host-config.nix), user wiring (user-config.nix), nixpkgs config (pkgs-config.nix)
docs/adr/                  # Architecture decision records
AGENTS.md                  # this file
```

## How it works

- `flake.nix` imports the `mkHost` assembler from `shared/configs/host-config.nix` and declares each host with one call: `nixosConfigurations.two-b = mkHost { name = "two-b"; }`. mkHost assembles the module list — `machine/<name>/configuration.nix`, `desktop-env/kde-plasma`, `shared/modules/general.nix`, `user/system`, extra modules, then the Home Manager wiring. **Keep this order** — module order affects list-option merge order and therefore derivations (see `docs/adr/0004`).
- `machine/<name>/configuration.nix` holds the host-level settings: `networking.hostName`, `users.users.spyro` (groups incl. `video`), `nix.gc.*` + `auto-optimise-store`, bootloader, run0/sudo, stateVersion.
- Adding a host: create `machine/<name>/` (configuration.nix + siblings) and add one `mkHost { name = "<name>"; }` entry to `nixosConfigurations`. Per-host overrides are mkHost args: `system`, `hostEnv` (a `desktop-env/` directory name), `sharedSystemModules` (names resolving to `shared/modules/<name>.nix`), `extraModules`, `extraSpecialArgs` — spec documented at the top of `shared/configs/host-config.nix`. User wiring (NixOS system modules + Home Manager users) is centralized in `shared/configs/user-config.nix`.
- Home Manager wiring lives in mkHost: `home-manager.users` comes from `shared/configs/user-config.nix` (`users` attrset; default: spyro importing `user/modules/`, `stateVersion = "25.11"`), with `useGlobalPkgs`/`useUserPackages`/`backupFileExtension = "backup"`.
- `pkgs` (nixos-unstable) and `pkgsStable` (nixos-26.05) are imported per-system inside mkHost with the shared config from `shared/configs/pkgs-config.nix` (`allowUnfree`, `cudaSupport`, `permittedInsecurePackages`, gtk2 warn handler).
- SpecialArgs on both sides: `inputs` and `pkgsStable` (plus any `extraSpecialArgs`). Home Manager modules reference flake inputs as `inputs` (formerly `flake-inputs`).

## Conventions

- Add a user module → drop a `.nix` file into `user/modules/` **and** reference it in the enclosing `default.nix`'s `imports` (unreferenced files are silently ignored).
- Add a system module → same under `user/system/modules/`; the tree is imported wholesale via mkHost's `userSystemModules`.
- Add a host-level setting → `machine/<name>/configuration.nix` or a new per-concern `.nix` there.
- Add a host → `machine/<name>/` directory + one `mkHost { name = "<name>"; }` entry in `flake.nix`.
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

These are defined in `user/modules/productivity/bash/commands.sh` (loaded via `programs.bash.initExtra`). They only work in an interactive bash shell:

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

### Fresh installs

Fresh installations use [nixos-anywhere](https://github.com/nix-community/nixos-anywhere) against the flake's `two-b` output (the former offline USB installer was removed).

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
- `AGENTS.md` (the persistent agent instructions) is flake-managed: source is `user/modules/productivity/llm-agent/AGENTS.md`, deployed to `~/.config/opencode/AGENTS.md`. Edit the source in the flake, not the deployed copy. Note: `nix flake check` evaluates from a git-derived store path, so **untracked** files won't appear there — commit (or at least `git add`) before checking.
- The module order in `flake.nix`'s `nixosConfigurations.two-b` is load-bearing: folding `desktop-env`/`shared/modules`/`user/system` into `configuration.nix`'s imports reorders module evaluation and changes derivations even though the package set stays identical. See `docs/adr/0004`.
