# shellcheck shell=bash
# Completions for custom bash commands defined in commands.sh
# Loaded via initExtra alongside commands.sh

# ── config {build|update|clear} ──────────────────────────────────────────

_config_hosts() {
    local flake_dir="${HOME}/config/nixos-flake"
    if [ -f "$flake_dir/flake.nix" ]; then
        local -a hosts=()
        local name
        # Flake output names under nixosConfigurations, e.g. two-b
        while IFS= read -r name; do
            hosts+=("$name")
        done < <(grep -oE 'nixosConfigurations\.[A-Za-z0-9_-]+' "$flake_dir/flake.nix" | cut -d. -f2 | sort -u)
        COMPREPLY=( "${hosts[@]}" )
    fi
}

_config_subcommands() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    if [ "$COMP_CWORD" -eq 1 ]; then
        local subcommands="build update clear"
        mapfile -t COMPREPLY < <(compgen -W "$subcommands" -- "$cur")
    elif [ "$COMP_CWORD" -eq 2 ]; then
        if [ "${COMP_WORDS[1]}" = "build" ] || [ "${COMP_WORDS[1]}" = "update" ]; then
            _config_hosts
        fi
    fi
    # No completions beyond position 2
}

complete -F _config_subcommands config

# ── branch {create|switch|list|merge} ────────────────────────────────────

_git_branches() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    local -a branches=()
    local -a unique=()
    local -A seen=()
    local b key
    # Local branches
    while IFS= read -r b; do
        branches+=("$b")
    done < <(git branch --format='%(refname:short)' 2>/dev/null)
    # Remote branches (cached — fast, no network call)
    while IFS= read -r b; do
        [[ "$b" != */* ]] && continue
        b="${b#origin/}"
        [ "$b" != "HEAD" ] && branches+=("$b")
    done < <(git branch -r --format='%(refname:short)' 2>/dev/null)
    # Deduplicate (preserve order, case-insensitive), then filter by prefix
    for b in "${branches[@]}"; do
        key="${b,,}"
        if [ -z "${seen[$key]+x}" ]; then
            seen[$key]=1
            unique+=("$b")
        fi
    done
    mapfile -t COMPREPLY < <(compgen -W "${unique[*]}" -- "$cur")
}

_branch_subcommands() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    if [ "$COMP_CWORD" -eq 1 ]; then
        local subcommands="create switch list merge"
        mapfile -t COMPREPLY < <(compgen -W "$subcommands" -- "$cur")
    elif [ "$COMP_CWORD" -eq 2 ]; then
        if [ "${COMP_WORDS[1]}" = "switch" ] || [ "${COMP_WORDS[1]}" = "merge" ]; then
            _git_branches
        fi
    fi
    # No completions beyond position 2
}

complete -F _branch_subcommands branch

# ── repo {link} ──────────────────────────────────────────────────────────

_repo_subcommands() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    if [ "$COMP_CWORD" -eq 1 ]; then
        mapfile -t COMPREPLY < <(compgen -W "link" -- "$cur")
    fi
}

complete -F _repo_subcommands repo

# ── scan / qscan (directory completion) ──────────────────────────────────

_dir_completer() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    mapfile -t COMPREPLY < <(compgen -d -- "$cur")
}

complete -F _dir_completer scan
complete -F _dir_completer qscan
