{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./locale.nix
    ./networking.nix
    ./dns.nix # dnsmasq (*.lab.internal) + avahi (mDNS); see file header
    ./caddy.nix # reverse proxy for the container stacks
    ./samba.nix # /mnt/delta share + KDE/Network discovery
    ./containers # declarative docker-compose stacks (services.labStacks)
    ./containers/stacks.nix # the actual stack declarations
  ];

  # NOTE: no hardware-configuration.nix — this host is disko-managed
  # (diskoConfig in host.nix → disk-config.nix). disko derives
  # fileSystems/boot/swapDevices from disko.devices; the initrd picks up the
  # storage kernel modules it needs (nvme, ahci, sd_mod, ...) from
  # boot.initrd.includeDefaultModules, which defaults to true.
  #
  # nixos-generate-config normally sets hostPlatform via hardware-
  # configuration.nix; with no such file here, set it explicitly (same
  # value mkHost passes as the nixosSystem `system` argument).
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  # Bootloader (UEFI). The 1G EF00 partition in disk-config.nix is the
  # EFI System Partition, mounted at /boot.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Intel CPU microcode updates.
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  # Compressed swap in RAM (32 GB RAM; no disk-backed swap, no hibernation).
  zramSwap.enable = true;

  # Headless host: the shared "general" module enables the Flatpak runtime,
  # but Flatpak asserts xdg.portal.enable, which only a desktop environment
  # provides — disable it here. (Re-enable together with xdg.portal if GUI
  # apps are ever needed on this machine.)
  services.flatpak.enable = lib.mkForce false;

  boot.kernelModules = [ "ntsync" ];

  networking.hostName = "sp-nixos-lab";

  # Automatic Nix store garbage collection (inlined from the retired builder's
  # shared/modules/garbage-collection.nix; formerly the nixGC flag in host.nix).
  # --delete-older-than (not a bare prune) keeps recent generations available
  # for rollback, which matters since the timer runs unattended.
  nix.gc = {
    automatic = true; # enables nix-gc.service + the systemd timer
    dates = "weekly"; # timer schedule (cron expression)
    options = "--delete-older-than 300d"; # retention window (~10 months)
  };
  # Dedupe identical store paths on every GC run.
  nix.settings.auto-optimise-store = true;

  # OpenSSH
  services.openssh.enable = true;
  services.openssh.settings.PermitRootLogin = "yes";
  # Remote access: root via the SSH key below, and spyro via getUserConfig in
  # flake.nix (NixOS user declaration + docker/wheel groups; the workstation
  # module trees are dropped for this headless host — see the overrides there).
  users.users.root.initialPassword = "changeme";
  users.users.root.openssh.authorizedKeys.keys = [
    #   "ssh-ed25519 AAAA... change-me"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJiL1oaePV9jssKnTf/jKrFcQJ6c7KtnOxwgVpwocypZ spyro-nixos-homelab"
  ];

  # Docker daemon. The docker/docker-compose packages below are just the
  # CLIs; the daemon normally comes from spyro's system module tree
  # (user/spyro/system/modules/productivity/default.nix), but this host drops
  # that tree via the flake.nix user overrides — so enable it here. spyro is
  # in the docker group (user/spyro/user.nix), so the socket works without
  # sudo once he logs in after this deploy.
  virtualisation.docker.enable = true;

  environment.systemPackages =
    with pkgs;
    map lib.lowPrio [
      # Important Stuff
      docker
      docker-compose
      curl
      git

      # Editors
      neovim
      nano
    ];

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.11"; # Did you read the comment?
}
