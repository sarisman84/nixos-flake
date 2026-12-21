{...}: {
  groups = [
    "networkmanager"
    "docker"
    "video"
    # reMarkable tablet bridge: write access to /dev/uinput (see
    # user/spyro/system/modules/productivity/remarkable-tablet.nix).
    "input"
  ];
  isNormalUser = true;
  # wheel (the admin group) is granted by isAdmin.
  isAdmin = true;
}
