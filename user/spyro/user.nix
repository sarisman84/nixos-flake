{...}: {
  groups = [
    "networkmanager"
    "docker"
    "video"
  ];
  isNormalUser = true;
  # wheel (the admin group) is granted by isAdmin.
  isAdmin = true;
}
