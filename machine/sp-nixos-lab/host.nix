{...}: {
  system = "x86_64-linux";
  environment = "headless";
  sharedModules = [
    "general"
    "nvidia"
  ];
  permittedInsecurePackages = [];
  # disko-driven install target: nixos-anywhere partitions the target disks
  # (nvme0n1 = boot + root, sda = /mnt/delta) via disk-config.nix (the
  # convention for diskoConfig = true). No hardware-configuration.nix here.
  diskoConfig = true;
}
