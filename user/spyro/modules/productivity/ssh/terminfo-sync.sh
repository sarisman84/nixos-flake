#!/usr/bin/env bash
# Keep remote hosts aware of the kitty terminal (TERM=xterm-kitty).
#
# When ssh'ing from kitty, the remote host usually has no xterm-kitty
# terminfo entry, so programs like `clear`, `vim`, `top`, ... fail with
#   'xterm-kitty': unknown terminal type.
# This wraps `ssh` so that, before connecting, it applies the fix from the
# kitty FAQ ("Copying terminfo files manually"):
#   https://sw.kovidgoyal.net/kitty/kittens/ssh/#copying-terminfo-files-manually
#     infocmp -a xterm-kitty | ssh host tic -x -o ~/.terminfo /dev/stdin
#
# The entry is installed into the *remote user's* ~/.terminfo, which ncurses
# searches before any system directory — no root needed on the remote.
#
# The check is best-effort and cheap:
#   - only runs from a kitty session (KITTY_WINDOW_ID is set by kitty),
#   - runs at most once per host per week (cached under
#     ${XDG_CACHE_HOME:-~/.cache}/ssh-kitty-terminfo; failures are retried),
#   - probes non-interactively (BatchMode): unreachable hosts, missing key
#     auth, missing `tic`, ... are silently ignored and ssh proceeds unchanged.
#
# Set SSH_KITTY_TERMINFO_SYNC_DISABLE=1 to turn the wrapper off, or
# SSH_KITTY_TERMINFO_SYNC_DEBUG=1 to log what it does to stderr.

ssh_kitty_terminfo_sync() {
  [[ -n "${KITTY_WINDOW_ID:-}" ]] || return 0
  [[ -z "${SSH_KITTY_TERMINFO_SYNC_DISABLE:-}" ]] || return 0

  # Best-effort parse of the ssh arguments: the destination is the first
  # non-option argument; options that take a value (-o, -i, -p, -J, ...) are
  # skipped, both as "-X value" and "-Xvalue".
  local -a args=("$@")
  local host="" arg opt
  # Options that consume the next argument as their value (ssh(1) man page).
  local -A takes_value=(
    [B]=1 [b]=1 [c]=1 [D]=1 [E]=1 [e]=1 [F]=1 [i]=1 [I]=1 [J]=1
    [l]=1 [L]=1 [m]=1 [O]=1 [o]=1 [p]=1 [P]=1 [Q]=1 [R]=1 [S]=1
    [w]=1 [W]=1
  )
  # Options that do not open a connection at all.
  local -A no_connection=( [G]=1 [V]=1 [Z]=1 [h]=1 )

  while ((${#args[@]})); do
    arg="${args[0]}"
    args=("${args[@]:1}")
    if [[ "$arg" == -?* ]]; then
      opt="${arg:1:1}"
      if [[ -n "${no_connection[$opt]:-}" ]]; then
        return 0
      fi
      if [[ -n "${takes_value[$opt]:-}" ]]; then
        if ((${#arg} > 2)); then
          : # value attached to the option flag (-oFoo=bar, -i/path, ...)
        elif ((${#args[@]})); then
          args=("${args[@]:1}") # skip the separate value
        else
          return 0
        fi
      fi
      # Otherwise: a boolean flag — keep scanning.
    else
      host="$arg"
      break
    fi
  done
  [[ -n "$host" ]] || return 0

  # Skip the probe if this host was synced within the last week.
  local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/ssh-kitty-terminfo"
  local cache_file="$cache_dir/${host//[^A-Za-z0-9._-]/_}"
  if [[ -f "$cache_file" ]]; then
    local mtime
    mtime="$(stat -c %Y "$cache_file" 2>/dev/null)" || mtime=0
    if (( $(date +%s) - mtime < 604800 )); then
      return 0
    fi
  fi

  # Local terminfo source for xterm-kitty (empty if kitty is not installed
  # here or the entry is missing — nothing to push in that case).
  local terminfo_src
  terminfo_src="$(infocmp -a xterm-kitty 2>/dev/null)" || return 0
  [[ -n "$terminfo_src" ]] || return 0

  if [[ -n "${SSH_KITTY_TERMINFO_SYNC_DEBUG:-}" ]]; then
    printf 'ssh-kitty-terminfo: syncing %s\n' "$host" >&2
  fi

  # Push the entry to the remote user's ~/.terminfo. The remote checks
  # whether it already knows the entry and only compiles it when missing;
  # `|| true` keeps the exit status about reachability/auth, not about the
  # remote's terminfo state.
  printf '%s\n' "$terminfo_src" |
    command ssh -o BatchMode=yes -o ConnectTimeout=3 "$host" '
      if ! infocmp xterm-kitty >/dev/null 2>&1; then
        if command -v tic >/dev/null 2>&1; then
          tic -x -o "$HOME/.terminfo" /dev/stdin >/dev/null 2>&1 || true
        fi
      fi
    ' >/dev/null 2>&1 &&
    {
      mkdir -p "$cache_dir" 2>/dev/null && touch "$cache_file" 2>/dev/null || true
    }

  return 0
}

ssh() {
  ssh_kitty_terminfo_sync "$@"
  command ssh "$@"
}
