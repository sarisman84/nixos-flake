# Samba file server exporting /mnt/delta — the 1 TB HDD provisioned by
# disko (disk-config.nix: sda1, ext4, mounted at /mnt/delta).
#
# Samba passwords live in its own TDB (/var/lib/samba/private), not the Nix
# store, so they cannot be declared here. One-time setup after deploy:
#
#   ssh root@sp-nixos-lab 'smbpasswd -a spyro'
#
# Client connection instructions (KDE Plasma on two-b): docs/lab-kde-smb.md.
{lib, ...}: {
  services.samba = {
    enable = true;
    openFirewall = true; # TCP 139/445, UDP 137/138

    # NetBIOS and winbind are for AD-domain environments; this is a
    # standalone peer on a plain LAN.
    nmbd.enable = false;
    winbindd.enable = false;

    settings = {
      global = {
        workgroup = "WORKGROUP";
        "server string" = "sp-nixos-lab";
      };

      delta = {
        path = "/mnt/delta";
        "valid users" = "spyro";
        "read only" = "no";
        "browseable" = "yes";
        comment = "Bulk storage (sda)";
      };
    };
  };

  # WS-Discovery so the share appears under "Network" in KDE's Dolphin (and
  # Windows file managers) without typing smb:// addresses by hand.
  services.samba-wsdd = {
    enable = true;
    openFirewall = true; # UDP 3702
  };

  # disko mounts /mnt/delta root:root 0755; make it spyro-writable. tmpfiles
  # re-applies owner/mode on every boot, after the filesystem is mounted.
  systemd.tmpfiles.rules = [
    "d /mnt/delta 0770 spyro users -"
  ];
}
