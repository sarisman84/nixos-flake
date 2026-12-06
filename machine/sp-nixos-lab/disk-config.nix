# Disk layout for sp-nixos-lab, applied by disko during a nixos-anywhere
# install (or `disko --mode destroy,format,mount` from an installer ISO).
# Wired in via `diskoConfig` in host.nix; disko derives fileSystems/boot
# from this, so the host has no hardware-configuration.nix.
#
# WARNING: disko destroys and re-partitions every disk listed here.
#
#   nvme0n1 (NVMe boot drive):
#     p1  1G   vfat ESP, mounted at /boot (systemd-boot)
#     p2  rest ext4, mounted at /
#   sda (HDD, secondary):
#     p1  100% ext4, mounted at /mnt/delta
{...}: {
  disko.devices = {
    disk.nvme = {
      device = "/dev/nvme0n1";
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          boot = {
            size = "1G";
            type = "EF00"; # EFI System Partition
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [
                "fmask=0077"
                "dmask=0077"
              ];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };

    disk.delta = {
      device = "/dev/sda";
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          data = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/mnt/delta";
            };
          };
        };
      };
    };
  };
}
