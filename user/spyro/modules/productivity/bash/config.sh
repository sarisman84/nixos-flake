# shellcheck shell=bash
# NixOS flake deployment commands.

# Dispatches to the appropriate config subcommand.
config() {
    local cmd="${1:-}"
    [ $# -gt 0 ] && shift

    case "$cmd" in
        build)
            _config_build "$@"
            ;;
        update)
            _config_update "$@"
            ;;
        clear)
            _config_clear "$@"
            ;;
        edit)
            _config_edit
            ;;
        prune)
            _config_prune_cmd "$@"
            ;;
        -h | --help | help)
            _config_help
            return 1
            ;;
        "")
            # Bare `config` shows the help instead of acting.
            _config_help
            return 1
            ;;
        *)
            echo "  ✘  Unknown command: '$cmd'"
            echo "      Run 'config --help' to see the available commands."
            return 1
            ;;
    esac
}

# Print help for the config subcommands and the other shell shortcuts
# defined alongside them (git-commands.sh, system-tools.sh, services.sh).
_config_help() {
    echo "Usage: config {build|update|clear|edit|prune} [args...]"
    echo ""
    echo "  build [-l|--list] [-r|--remote|--fresh-install] <host> [<user@ip>]"
    echo "                        Deploy locally. -l/--list lists the"
    echo "                        available hosts and exits (no host needed)."
    echo "                        With -r/--remote, remotely"
    echo "                        deploys <host> onto an existing system at"
    echo "                        <user@ip> (nixos-rebuild switch over"
    echo "                        SSH; the target user needs passwordless"
    echo "                        sudo). With --fresh-install, runs a"
    echo "                        full nixos-anywhere install on"
    echo "                        <user@ip> — disko partitions and WIPES"
    echo "                        the target disks. For password-auth"
    echo "                        install targets, export SSHPASS first"
    echo "                        (--env-password is then used)."
    echo "  update [-l|--list] [-r|--remote|--fresh-install] <host> [<user@ip>]"
    echo "                        nix flake update + deploy (no prune)."
    echo "                        -l/--list lists the available hosts and"
    echo "                        exits. -r/--remote and --fresh-install"
    echo "                        behave as above (remote deploy / full wipe"
    echo "                        reinstall)."
    echo "  clear                 GC + switch to the booted config."
    echo "  edit                  Open the nixos-flake repo in VSCode."
    echo "  prune [N]             Delete all but the newest N local system"
    echo "                        generations. With no N, keeps only the"
    echo "                        latest; otherwise defaults to"
    echo "                        \$NIXOS_KEEP_GENERATIONS."
    echo ""
    echo "Other commands:"
    echo "  check                 git status"
    echo "  commit [message]      git add . && git commit -m"
    echo "  push / pull           git push / git pull --rebase"
    echo "  branch {create|switch|list|merge} [args]"
    echo "  repo link <url>       add origin as the remote"
    echo "  scan / qscan          interactive (ncdu) / quick (dust) disk usage"
    echo "  oc <openchamber|opencode|both>"
    echo "                        restart the OpenChamber / opencode services"
    return 1
}

# Parse the shared flags for build/update. Flags may appear anywhere; the
# positional args are <host> [<user@ip>], and the target is only accepted
# with --remote or --fresh-install. --list lists the flake's hosts and
# needs no host. Results land in the _cfg_* globals: _cfg_host, _cfg_target,
# _cfg_remote (0/1), _cfg_fresh_install (0/1), _cfg_list (0/1).
_config_parse_args() {
    _cfg_host=""
    _cfg_target=""
    _cfg_remote=0
    _cfg_fresh_install=0
    _cfg_list=0

    local -a positional=()
    local arg
    for arg in "$@"; do
        case "$arg" in
            -l | --list)
                _cfg_list=1
                ;;
            -r | --remote)
                _cfg_remote=1
                ;;
            --fresh-install)
                _cfg_fresh_install=1
                ;;
            *)
                positional+=("$arg")
                ;;
        esac
    done

    if [ "$_cfg_remote" -eq 1 ] && [ "$_cfg_fresh_install" -eq 1 ]; then
        echo "  ✘  -r/--remote and --fresh-install are mutually exclusive"
        echo "      (-r deploys onto an existing system; --fresh-install wipes"
        echo "      and reinstalls from scratch)"
        return 1
    fi

    # --list only shows the available hosts; no host/target validation.
    if [ "$_cfg_list" -eq 1 ]; then
        return 0
    fi

    if [ "${#positional[@]}" -eq 0 ]; then
        echo "  ✘  Missing host — usage: config {build|update} [-r|--remote|--fresh-install] <host> [<user@ip>]"
        return 1
    fi
    _cfg_host="${positional[0]}"

    if [ "${#positional[@]}" -gt 1 ]; then
        if [ "$_cfg_remote" -ne 1 ] && [ "$_cfg_fresh_install" -ne 1 ]; then
            echo "  ✘  '${positional[1]}' is only valid with -r/--remote or --fresh-install"
            echo "      (config {build|update} -r <host> <user@ip>)"
            return 1
        fi
        _cfg_target="${positional[1]}"
    elif [ "$_cfg_remote" -eq 1 ] || [ "$_cfg_fresh_install" -eq 1 ]; then
        echo "  ✘  -r/--remote and --fresh-install need a target — usage: config {build|update} <-r|--fresh-install> <host> <user@ip>"
        return 1
    fi

    return 0
}

# Remotely deploy <host> onto an existing NixOS system at <user@ip> with
# nixos-rebuild over SSH. Builds the closure locally (on this machine),
# copies it to the target, and switches. The target user needs SSH key
# access and passwordless sudo (--use-remote-sudo). No local sudo, no
# devShell needed. Generation pruning stays a local-machine concern and
# is skipped.
_config_deploy_remote() {
    local host="$_cfg_host"
    local target="$_cfg_target"
    local start status elapsed

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  ⚙  Deploying ${host} to ${target} (remote)"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "  Target user must have passwordless sudo (--use-remote-sudo)."
    echo ""

    echo "  Building & switching ${target} over SSH..."
    start=$SECONDS

    nixos-rebuild switch --flake ~/config/nixos-flake/#"$host" \
        --target-host "$target" --use-remote-sudo --show-trace
    status=$?

    elapsed=$((SECONDS - start))
    echo ""
    if [ $status -eq 0 ]; then
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "  ✔  ${host} deployed to ${target} in ${elapsed}s"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    else
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "  ✘  Remote deploy failed (exit ${status})"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    fi

    return $status
}

# Fresh-install <host> on a remote machine with nixos-anywhere (selected
# via --fresh-install in _config_parse_args). Runs inside `nix develop` from
# the repo directory, so nixos-anywhere is on PATH even outside the devShell
# and .#<host> resolves. For hosts with diskoConfig = true, disko
# partitions/formats the target disks from the host's disk-config.nix — this
# WIPES the target disks. Generation pruning stays a local-machine concern
# and is skipped.
#
# Password auth: nixos-anywhere creates a temporary SSH key and prompts for
# the target's password on every connection unless told otherwise. When
# SSHPASS is set in the environment it is handed over with --env-password,
# so sshpass feeds it non-interactively (nixos-anywhere quickstart §6).
# Set it without leaving it in shell history, e.g.:
#   read -rs SSHPASS && export SSHPASS
_config_fresh_install() {
    local host="$_cfg_host"
    local target="$_cfg_target"
    local start status elapsed

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  ⚙  Fresh-installing ${host} on ${target} (nixos-anywhere)"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "  ⚠  Full install — disko WIPES the target disks."
    echo ""

    # Password-auth targets: forward SSHPASS to nixos-anywhere when present.
    local -a extra_args=()
    if [ -n "${SSHPASS:-}" ]; then
        extra_args+=(--env-password)
        echo "  🔑 SSHPASS is set — using it for SSH password prompts"
        echo ""
    fi

    echo "  Building & copying to ${target}..."
    start=$SECONDS

    (
        cd ~/config/nixos-flake || exit 1
        nix develop -c nixos-anywhere --flake ".#$host" --target-host "$target" "${extra_args[@]}"
    )
    status=$?

    elapsed=$((SECONDS - start))
    echo ""
    if [ $status -eq 0 ]; then
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "  ✔  ${host} installed on ${target} in ${elapsed}s"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    else
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "  ✘  Fresh install failed (exit ${status})"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    fi

    return $status
}

# List the hosts declared in the flake's nixosConfigurations (the
# authoritative source — one machine/<name>/ directory per host).
_config_list_hosts() {
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  ⚙  Available hosts in nixos-flake"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    local hosts
    if ! hosts=$(nix eval --raw ~/config/nixos-flake#nixosConfigurations \
        --apply 'hosts: builtins.concatStringsSep "\n" (builtins.attrNames hosts)' 2>/dev/null); then
        echo "  ✘  Could not evaluate the flake — is the repo intact?"
        return 1
    fi
    # Word-splitting is avoided: print one line per host via a read loop.
    local h
    while IFS= read -r h; do
        [ -n "$h" ] && echo "  →  $h"
    done <<< "$hosts"
    echo ""
    echo "  Usage: config build <host>   (deploy)"
    echo "         config build -r <host> <user@ip>   (remote deploy)"
    return 0
}

# Evaluate the flake and switch the system to the given host config.
# Generation pruning is NOT part of a deploy — use `config prune [N]`
# explicitly when generations should be trimmed.
# Pass -r/--remote plus a <user@ip> target to remotely deploy the host onto
# an existing system there (nixos-rebuild over SSH).
# Pass --fresh-install plus a <user@ip> target to wipe and fresh-install the
# host on that machine with nixos-anywhere instead.
_config_build() {
    _config_parse_args "$@" || return $?
    local host="$_cfg_host"
    local start

    if [ "$_cfg_list" -eq 1 ]; then
        _config_list_hosts
        return $?
    fi

    if [ "$_cfg_fresh_install" -eq 1 ]; then
        _config_fresh_install
        return $?
    fi

    if [ "$_cfg_remote" -eq 1 ]; then
        _config_deploy_remote
        return $?
    fi

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  ⚙  Deploying ${host}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "  Evaluating flake & building system..."
    start=$SECONDS

    sudo nixos-rebuild switch --flake ~/config/nixos-flake/#"$host" --show-trace
    local status=$?

    local elapsed=$((SECONDS - start))
    echo ""

    if [ $status -eq 0 ]; then
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "  ✔  ${host} deployed in ${elapsed}s"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    else
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "  ✘  Deploy failed (exit ${status})"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    fi

    return $status
}

# `config prune [N]` — delete all but the newest N local NixOS system
# generations. With no argument, keeps only the latest generation; N can
# also be configured via $NIXOS_KEEP_GENERATIONS.
_config_prune_cmd() {
    local keep="${NIXOS_KEEP_GENERATIONS:-1}"

    if [ $# -gt 0 ]; then
        case "$1" in
            '' | *[!0-9]* | 0*)
                echo "  ✘  prune expects a positive integer — usage: config prune [N]"
                return 1
                ;;
            *)
                keep="$1"
                ;;
        esac
        if [ $# -gt 1 ]; then
            echo "  ✘  prune takes at most one argument — usage: config prune [N]"
            return 1
        fi
    fi

    _config_prune_generations "$keep"
}

# Delete all but the newest N NixOS system generations (N is the first
# argument). No-op when there are fewer than N+1 generations to prune.
_config_prune_generations() {
    local keep="$1"
    local profile="/nix/var/nix/profiles/system"
    local gens total
    local -a toDelete=()

    gens=$(sudo nix-env -p "$profile" --list-generations 2>/dev/null | awk '{print $1}')
    total=$(echo "$gens" | grep -c .)

    # Nothing to prune unless we have more than 'keep' generations.
    [ "$total" -le "$keep" ] && return 0

    # Oldest (total - keep) generation numbers, newest 'keep' preserved.
    while IFS= read -r gen; do
        toDelete+=("$gen")
    done < <(echo "$gens" | sort -n | head -n -"$keep")

    if [ "${#toDelete[@]}" -gt 0 ]; then
        echo ""
        echo "  🧹 Pruning system generations (keeping newest ${keep}): ${toDelete[*]}"
        # --delete-generations removes the listed generations and automatically
        # reclaims their store paths. Do NOT also run a full `nix-collect-garbage
        # -d` here — that sweeps *every* unreferenced path (including the
        # generations we want to keep), collapsing the profile to one build.
        sudo nix-env -p "$profile" --delete-generations "${toDelete[@]}"
    fi
}

# Update flake inputs, then build and switch to the given host config.
# With -r/--remote plus a <user@ip> target, remotely deploys the updated
# config onto that machine (nixos-rebuild over SSH). With --fresh-install
# plus a target, re-runs the full nixos-anywhere install instead — note this
# is a full reinstall (disko WIPES the target disks), not an incremental
# switch.
_config_update() {
    _config_parse_args "$@" || return $?
    local host="$_cfg_host"

    if [ "$_cfg_list" -eq 1 ]; then
        _config_list_hosts
        return $?
    fi

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  ↻  Updating & deploying ${host}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "  Updating flake inputs..."

    if ! nix flake update --flake ~/config/nixos-flake/; then
        echo ""
        echo "  ✘  Flake update failed"
        return 1
    fi

    if [ "$_cfg_fresh_install" -eq 1 ]; then
        _config_fresh_install
        return $?
    fi

    if [ "$_cfg_remote" -eq 1 ]; then
        _config_deploy_remote
        return $?
    fi

    echo ""
    echo "  Building & switching..."

    sudo nixos-rebuild switch --flake ~/config/nixos-flake/#"$host" --show-trace --upgrade
    local status=$?

    echo ""
    if [ $status -eq 0 ]; then
        echo "  ✔  ${host} updated & deployed"
    else
        echo "  ✘  Deploy failed (exit ${status})"
    fi

    return $status
}

# Open the nixos-flake repo in VSCode.
_config_edit() {
    code ~/config/nixos-flake
}

# Collect Nix garbage and reboot into the last known good config.
_config_clear() {
    sudo nix-collect-garbage -d
    sudo /run/current-system/bin/switch-to-configuration boot
}
