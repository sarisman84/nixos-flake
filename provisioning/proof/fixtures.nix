{
  flake,
  publicKey,
}: let
  inherit (flake.inputs) nixpkgs;
  pkgs = nixpkgs.legacyPackages.x86_64-linux;
  base = {modulesPath, ...}: {
    imports = [(modulesPath + "/profiles/minimal.nix")];
    nixpkgs.hostPlatform = "x86_64-linux";
    boot.loader.systemd-boot.enable = true;
    boot.loader.timeout = 0;
    boot.kernelParams = ["console=ttyS0,115200"];
    boot.initrd.availableKernelModules = ["virtio_blk" "virtio_pci"];
    fileSystems."/" = {
      device = "/dev/disk/by-label/previous";
      fsType = "ext4";
    };
    fileSystems."/boot" = {
      device = "/dev/disk/by-label/ESP";
      fsType = "vfat";
      options = ["noauto"];
    };
    users.users.operator.isNormalUser = true;
    system.stateVersion = "26.05";
  };
  host = name:
    nixpkgs.lib.nixosSystem {
      modules = [
        base
        {
          networking.hostName = name;
          systemd.services.boot-witness = {
            wantedBy = ["multi-user.target"];
            script = "echo 'proof boot: ${name}' > /dev/ttyS0";
          };
        }
      ];
    };
  provision = name: layout: extra:
    import ../host.nix {
      inherit nixpkgs layout publicKey;
      target = (host name).extendModules {modules = extra;};
      admin = "operator";
    };
in {
  previous = import (nixpkgs + "/nixos/lib/make-disk-image.nix") {
    inherit pkgs;
    inherit (nixpkgs) lib;
    config = (host "previous").config;
    name = "previous-os";
    label = "previous";
    deterministic = false;
    partitionTableType = "efi";
    copyChannel = false;
  };
  first = provision "proof-a" {
    rootFormat = "ext4";
    espMiB = 320;
  } [];
  second =
    provision "proof-b" {
      rootFormat = "btrfs";
      espMiB = 512;
    } [
      {
        services.xserver.enable = true;
        services.xserver.desktopManager.xfce.enable = true;
      }
    ];
  inherit (pkgs) mtools;
  e2fsprogs = pkgs.e2fsprogs.bin;
  qemu = pkgs.qemu_kvm;
  firmware = pkgs.OVMF.fd;
}
