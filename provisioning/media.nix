{nixpkgs}:
# The selected closure is a store reference of the installer, not something
# the target downloads. Building this image never grants an install attempt.
{
  target,
  extraModules ? [],
}: let
  system = target.pkgs.stdenv.hostPlatform.system;
  pkgs = nixpkgs.legacyPackages.${system};
  payload = target.config.system.build.toplevel;
  rootUuid = "88329893-de1e-4d61-9859-9324a43720be";
  installer = nixpkgs.lib.nixosSystem {
    inherit system;
    modules =
      extraModules
      ++ [
        ({modulesPath, ...}: {
          imports = [(modulesPath + "/profiles/minimal.nix")];
          networking.hostName = "provisioning-media";
          nixpkgs.hostPlatform = system;
          networking.useDHCP = false;
          boot.loader.systemd-boot.enable = true;
          boot.loader.timeout = 0;
          boot.loader.efi.canTouchEfiVariables = false;
          boot.kernelParams = ["console=tty0" "console=ttyS0,115200" "systemd.gpt_auto=0" "rd.systemd.gpt_auto=0" "noresume"];
          boot.swraid.enable = false;
          boot.initrd.availableKernelModules = ["xhci_pci" "usb_storage" "uas" "sd_mod" "virtio_blk" "virtio_pci" "ahci" "nvme"];
          fileSystems."/" = {
            device = "/dev/disk/by-uuid/${rootUuid}";
            fsType = "ext4";
          };
          # The service mounts the ESP of the actual boot device, never a generic ESP label.
          fileSystems."/boot" = {
            device = "/dev/disk/by-label/ESP";
            fsType = "vfat";
            options = ["noauto"];
          };
          environment.etc."one-shot/system".source = payload;
          systemd.services.one-shot-install = {
            wantedBy = ["multi-user.target"];
            after = ["local-fs.target" "systemd-udev-settle.service"];
            path = [pkgs.util-linux pkgs.systemd pkgs.nix pkgs.gptfdisk pkgs.parted pkgs.e2fsprogs pkgs.btrfs-progs pkgs.dosfstools pkgs.nixos-install-tools pkgs.efibootmgr];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${pkgs.python3}/bin/python3 ${pkgs.runCommand "one-shot-runtime" {} ''
                mkdir $out
                cp ${./attempt.py} $out/attempt.py
                cp ${./install.py} $out/install.py
              ''}/attempt.py";
              StandardOutput = "journal+console";
              StandardError = "journal+console";
            };
          };
          environment.systemPackages = [pkgs.nixos-install-tools pkgs.gptfdisk pkgs.dosfstools pkgs.e2fsprogs pkgs.btrfs-progs];
          system.stateVersion = "26.05";
        })
      ];
  };
in
  import (nixpkgs + "/nixos/lib/make-disk-image.nix") {
    inherit pkgs;
    inherit (nixpkgs) lib;
    config = installer.config;
    name = "one-shot-${target.config.networking.hostName}";
    partitionTableType = "efi";
    rootFSUID = rootUuid;
    # Upstream uses the same ESP GUID for every deterministic EFI disk image.
    # Distinguish provisioning media from an existing NixOS image on the target.
    postVM = ''
      ${pkgs.gptfdisk}/bin/sgdisk --partition-guid=1:a0de9c23-53ef-4468-8b5a-e41cc81832eb "$diskImage"
    '';
    copyChannel = false;
    additionalSpace = "128M";
    memSize = 3072;
  }
