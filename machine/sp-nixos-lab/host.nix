{...}: {
  system = "x86_64-linux";
  environment = "headless";
  sharedModules = [
    "general"
    "nvidia"
  ];
  permittedInsecurePackages = [];
  # disko-driven install target: nixos-anywhere partitions the target disks
  # (nvme0n1 = boot + root, sda = /mnt/delta) via this config; see
  # disk-config.nix. No hardware-configuration.nix on this host.
  diskoConfig = "disk-config.nix";
}
