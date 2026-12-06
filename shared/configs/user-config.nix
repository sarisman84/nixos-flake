# User configuration shared across hosts — the derivation half of the user
# pipeline. Curried like host-config.nix: the pipeline context
# ({ inputs, lib, root }) is supplied at import time, then the result is
# called with the `names` list:
#
#   getUserConfig = import ./shared/configs/user-config.nix {
#     inherit inputs lib root;
#   };
#   ...
#   userConfig = getUserConfig ["spyro"];
#
# Each user/<name>/user.nix returns that user's metadata (a plain attrset),
# and everything user-dependent is derived from it:
#
#   nixosUsers        users.users.<name> declarations (isNormalUser, home,
#                     extraGroups) — wired into the module list by mkHost
#   systemModules     each user's user/<name>/system NixOS module tree, for
#                     users that have one
#   homeManagerUsers  Home Manager modules (user/<name>/modules), keyed by
#                     username, for users that have one
#
# Per-user metadata fields (returned by user/<name>/user.nix):
#   groups        — supplementary groups (users.users.<name>.extraGroups).
#                   The groups themselves must exist system-wide (e.g.
#                   users.groups or the base system). Defaults to [].
#   isNormalUser  — defaults to true.
#   isAdmin       — defaults to false; grants wheel membership (the NixOS
#                   admin group: sudo/run0) on top of `groups`.
#   homeDirectory — optional; defaults to /home/<name>. Used for both the
#                   NixOS user's home and home.homeDirectory.
#   systemModules — optional bool; overrides auto-detection of
#                   user/<name>/system. Defaults to: true when that directory
#                   exists.
#   homeManager   — optional bool; overrides auto-detection of
#                   user/<name>/modules. Defaults to: true when that directory
#                   exists.
#
# A user does NOT need a system-module tree or Home Manager config: both are
# optional. With neither directory present the user still gets their NixOS
# user declaration (users.users.<name>), just no modules — e.g. a service
# account or a user configured entirely from elsewhere. mkHost then skips the
# Home Manager wiring entirely if no user contributes HM config.
#
# To add a user: create user/<name>/ with user.nix (required) plus modules/
# and/or system/ as needed, then add the name to `names` in flake.nix.
{
  inputs,
  lib,
  root,
}:
# names: list of usernames (e.g. ["spyro"]); each must have a user/<name>/
# directory with at least user.nix. The modules/ and system/ trees are
# optional — see the field docs above.
names: let
  # Per-user metadata: user/<name>/user.nix is a function of the pipeline
  # context returning a plain attrset (fields documented at the top).
  users = lib.listToAttrs (
    map (name: {
      name = name;
      value = import (root + /user/${name}/user.nix) {inherit lib root;};
    })
    names
  );

  # Defaults to /home/<name> unless overridden in the user's metadata (the
  # schema defaults homeDirectory to null).
  homeDirectory = name: let
    configured = users.${name}.homeDirectory or null;
  in
    if configured == null
    then "/home/${name}"
    else configured;

  # Both per-user module trees are optional. Auto-detection: the directory
  # must exist (user/<name>/system, user/<name>/modules). The user.nix
  # metadata fields `systemModules` / `homeManager` (bools) override the
  # auto-detection — e.g. homeManager = false keeps the modules/ directory
  # but drops the user from home-manager.users.
  hasSystemModules = name: users.${name}.systemModules or builtins.pathExists (root + /user/${name}/system);
  hasHomeManager = name: users.${name}.homeManager or builtins.pathExists (root + /user/${name}/modules);

  # NixOS modules each user contributes: user/<name>/system (when present).
  systemModules = map (name: root + /user/${name}/system) (lib.filter hasSystemModules names);

  # users.users.<name> declarations, built from the metadata.
  nixosUsers = lib.listToAttrs (
    map (name: {
      name = name;
      value = {
        isNormalUser = users.${name}.isNormalUser or true;
        home = homeDirectory name;
        # isAdmin grants wheel — the NixOS admin group (sudo/run0 access) —
        # on top of the explicit groups; unique keeps an explicit "wheel"
        # alongside isAdmin from duplicating the entry.
        extraGroups = lib.unique (
          (users.${name}.groups or []) ++ lib.optional (users.${name}.isAdmin or false) "wheel"
        );
      };
    })
    names
  );

  # Home Manager users: username -> Home Manager module, but only for users
  # that actually contribute HM config (hasHomeManager above). map builds the
  # { name, value } pairs; listToAttrs turns them into the attrset
  # home-manager.users expects. Each value is a full HM module, so a user
  # can import their own module tree, set home.* options, add packages —
  # anything. When the result is empty, mkHost skips the Home Manager wiring
  # entirely.
  homeManagerUsers = lib.listToAttrs (
    map (name: {
      name = name;
      value = {
        imports = [
          (root + /user/${name}/modules)
        ];
        home = {
          username = name;
          homeDirectory = homeDirectory name;
          stateVersion = "25.11";
        };
      };
    }) (lib.filter hasHomeManager names)
  );
in {
  inherit systemModules nixosUsers homeManagerUsers;
}
