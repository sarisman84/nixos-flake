# shellcheck shell=bash
# NixOS flake deployment commands.

# Dispatches to the appropriate config subcommand.
config() {
    local cmd="$1"
    shift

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
        -h | --help)
            echo "Usage: config {build|update|clear} [args...]"
            echo ""
            echo "  build [-k|--no-prune] [-r|--remote] <host> [<user@ip>]"
            echo "                        Deploy locally; prunes to the newest"
            echo "                        NIXOS_KEEP_GENERATIONS (3) unless"
            echo "                        --no-prune is given. With -r/--remote,"
            echo "                        installs <host> on <user@ip> via"
            echo "                        nixos-anywhere (disko partitions the"
            echo "                        target disks — they get WIPED). For"
            echo "                        password-auth targets, export SSHPASS"
            echo "                        first (--env-password is then used)."
            echo "  update [-r|--remote] <host> [<user@ip>]"
            echo "                        nix flake update + deploy (no prune)."
            echo "                        With -r/--remote, re-runs nixos-anywhere"
            echo "                        against the target — a full reinstall"
            echo "                        (disks WIPED)."
            echo "  clear                 GC + switch to the booted config."
            return 1
            ;;
        *)
            _config_edit "$@"
            ;;
    esac
}

# Parse the shared flags for build/update. Flags may appear anywhere; the
# positional args are <host> [<user@ip>], and the target is only accepted
# with --remote. Results land in the _cfg_* globals: _cfg_host, _cfg_target,
# _cfg_remote (0/1), _cfg_no_prune (0/1).
_config_parse_args() {
    _cfg_host=""
    _cfg_target=""
    _cfg_remote=0
    _cfg_no_prune=0

    local -a positional=()
    local arg
    for arg in "$@"; do
        case "$arg" in
            -k | --no-prune | --keep-all)
                _cfg_no_prune=1
                ;;
            -r | --remote)
                _cfg_remote=1
                ;;
            *)
                positional+=("$arg")
                ;;
        esac
    done

    if [ "${#positional[@]}" -eq 0 ]; then
        echo "  ✘  Missing host — usage: config {build|update} [-r|--remote] <host> [<user@ip>]"
        return 1
    fi
    _cfg_host="${positional[0]}"

    if [ "${#positional[@]}" -gt 1 ]; then
        if [ "$_cfg_remote" -ne 1 ]; then
            echo "  ✘  '${positional[1]}' is only valid with -r/--remote"
            echo "      (config {build|update} -r <host> <user@ip>)"
            return 1
        fi
        _cfg_target="${positional[1]}"
    elif [ "$_cfg_remote" -eq 1 ]; then
        echo "  ✘  -r/--remote needs a target — usage: config {build|update} -r <host> <user@ip>"
        return 1
    fi

    return 0
}

# Install <host> on a remote machine with nixos-anywhere (set via
# _config_parse_args). Runs inside `nix develop` from the repo directory,
# so nixos-anywhere is on PATH even outside the devShell and .#<host>
# resolves. For hosts with diskoConfig = true, disko partitions/formats the
# target disks from the host's disk-config.nix — this WIPES the target
# disks. Generation pruning stays a local-machine concern and is skipped.
#
# Password auth: nixos-anywhere creates a temporary SSH key and prompts for
# the target's password on every connection unless told otherwise. When
# SSHPASS is set in the environment it is handed over with --env-password,
# so sshpass feeds it non-interactively (nixos-anywhere quickstart §6).
# Set it without leaving it in shell history, e.g.:
#   read -rs SSHPASS && export SSHPASS
_config_deploy_remote() {
    local host="$_cfg_host"
    local target="$_cfg_target"
    local start status elapsed

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  ⚙  Installing ${host} on ${target} (nixos-anywhere)"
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
        echo "  ✘  Remote install failed (exit ${status})"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    fi

    return $status
}

# Evaluate the flake and switch the system to the given host config.
# Pass --no-prune (or -k) to keep every deployed generation instead of
# pruning down to NIXOS_KEEP_GENERATIONS — useful when you want to preserve
# rollback options (e.g. right after a recovery).
# Pass -r/--remote plus a <user@ip> target to install the host on a remote
# machine with nixos-anywhere instead of switching locally.
_config_build() {
    _config_parse_args "$@" || return $?
    local host="$_cfg_host"
    local start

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
        if [ "$_cfg_no_prune" -eq 0 ]; then
            _config_prune_generations
        else
            echo ""
            echo "  🔒 Kept all generations (pruning skipped)"
        fi
    else
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "  ✘  Deploy failed (exit ${status})"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    fi

    return $status
}

# Delete all but the newest N NixOS system generations.
# N is read from $NIXOS_KEEP_GENERATIONS (default 3). No-op when there are
# fewer than N+1 generations to prune.
_config_prune_generations() {
    local keep="${NIXOS_KEEP_GENERATIONS:-3}"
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
# With -r/--remote plus a <user@ip> target, re-runs the install on the
# remote machine with nixos-anywhere instead — note this is a full
# reinstall (disko WIPES the target disks), not an incremental switch.
_config_update() {
    _config_parse_args "$@" || return $?
    local host="$_cfg_host"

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
