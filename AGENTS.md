# nixos-flake — Agent Guide

## Overview

A NixOS + Home Manager flake managing one host (`two-b`, `x86_64-linux`) and one user (`spyro`). Outputs NixOS system configurations and a shared devShell.

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues (via the `gh` CLI). See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Repo layout

```
flake.nix                  # flake inputs + outputs (nixosConfigurations, devShells)
flake.lock
hosts/<host>/              # NixOS host configs
  two-b/                   #   host.nix, configuration.nix, per-concern .nix
users/<user>/              # Home Manager user configs
  spyro/
    user.nix               #   declares spyroFlake.users.spyro
    modules/               #   Home Manager modules auto-imported (general, bash, llm-agent, vscode, git, ...)
desktop-env/               # Desktop environment modules (kde-plasma, niri)
shared/library/            # Shared library
  builder.nix              #   orchestrator: assembles nixosSystem per host
  pkgs.nix                 #   mkPkgs: builds unstable + stable nixpkgs sets
  hosts.nix                #   getHosts, getDesktopEnv, mkSharedImports
  users.nix                #   getUsers, mkNixosUsers, mkHomeManagerUsers
  project-types.nix        #   option schemas (host, spyroFlake.users)
  utilities.nix            #   getDirectoryNames, getNixFileNames
shared/modules/            # Shared NixOS modules (nvidia.nix, general.nix, garbage-collection.nix)
AGENTS.md                  # this file
```

## How it evaluates

- `builder.nix` reads `hosts/*` → for each host, reads its `users/*` → builds a `lib.nixosSystem` + home-manager config.
- Each `hosts/<host>/host.nix` declares `host.{name,system,users,desktopEnv}` and `host.utils.{permittedInsecurePackages,nixGC}`. The directory, declared name, flake output and hostname must match.
- Each `users/<user>/user.nix` declares `spyroFlake.users.<user>` with `{ groups, home, pfp, system-modules }`.
- SpecialArgs passed to modules: `pkgs` (unstable), `pkgsStable` (26.05), `sharedImports` (from `shared/modules/`), `inputs`, and `nixGC` (the host's GC config; consumed by `shared/modules/garbage-collection.nix`).
- Per-host flags from `host.nix` are **not** visible as NixOS `config.*` options — they're extracted via `evalModules` in `hosts.nix`. To use one inside a NixOS module, thread it through `specialArgs` in `builder.nix` (as `nixGC` is).
- Home Manager modules use `{ pkgs, lib, config, ... }`. NixOS modules use `{ pkgs, sharedImports, ... }`.

## Conventions

- Add a host → `hosts/<name>/` with `host.nix` (declare `host.name = "<name>";`) + `configuration.nix` + any `.nix` modules; list the users under `host.users`.
- Add a user module → drop a `.nix` file into `users/<user>/modules/`; it's auto-imported by `builder.nix` via `getNixFileNames`.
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

- Neovim project profiles live in `users/spyro/modules/productivity/neovim/profiles/`. To add a stack, copy a profile and use the headless check in [the editor guide](docs/neovim.md).

- Configure models and native TTL in `~/.config/llama-swap/config.yaml`, then run `systemctl --user restart llama-swap`. The `llama-swap` launcher opens the local web UI.
- `env/*.env` files are gitignored (API keys for figma/stitch). Never commit or read secrets into flake output.
- `sudo` is actually `run0` with `enableSudoAlias` and `wheelNeedsPassword = true` — deploy commands prompt for a password and won't run unattended.
- OpenCode settings, including MCP servers, are user-managed in `~/.config/opencode/`.
- `AGENTS.md` (the persistent agent instructions) is flake-managed: source is `users/spyro/modules/productivity/llm-agent/AGENTS.md`, deployed to `~/.config/opencode/AGENTS.md`. Edit the source in the flake, not the deployed copy. Note: `nix flake check` evaluates from a git-derived store path, so **untracked** files won't appear there — commit before checking.
