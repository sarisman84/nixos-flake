{ lib, ... }:
{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
  };

  # Wrap `ssh` so remote hosts get the xterm-kitty terminfo entry on connect
  # (kitty FAQ: "Copying terminfo files manually"). types.lines merges this
  # with the bash module's initExtra.
  programs.bash.initExtra = builtins.readFile ./terminfo-sync.sh;

  home.file = {
    # home-manager wrongly thinks it doesn't manage (and thus shouldn't clobber) this file due to the activation script
    ".ssh/config".force = true;
  };

  home.activation = {
    # https://github.com/nix-community/home-manager/issues/322
    fixSshPermissions = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      run install -d -m 0700 "$HOME/.ssh"
      if [ -L "$HOME/.ssh/config" ]; then
        src="$(readlink -f "$HOME/.ssh/config")"
        run rm -f "$HOME/.ssh/config"
        run install -m 0600 "$src" "$HOME/.ssh/config"
      fi
    '';
  };
}
