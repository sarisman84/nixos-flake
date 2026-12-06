# User configuration shared across hosts — imported by mkHost
# (shared/configs/host-config.nix). Holds the two user-dependent pieces of
# every nixosSystem: the NixOS modules the user contributes, and the Home
# Manager users wired into each host.
#
# Note: the NixOS-side user declarations (users.users.<name>, groups, ...)
# live in each machine's configuration.nix — this file only covers what the
# user contributes on top of the machine.
{
  inputs,
  lib,
  root,
}: {
  # NixOS modules the user contributes (the user/system tree).
  systemModules = [
    (root + /user/system)
  ];

  # Home Manager users: attrset of username -> Home Manager module. Each
  # value is a full HM module, so a user can import their own module tree,
  # set home.* options, add packages — anything.
  users = {
    spyro = {
      imports = [
        (root + /user/modules)
      ];
      home = {
        username = "spyro";
        homeDirectory = "/home/spyro";
        stateVersion = "25.11";
      };
    };
  };
}
