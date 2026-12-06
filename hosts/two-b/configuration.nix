# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{...}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./locale.nix
    ../../shared/modules/nvidia.nix
    ./networking.nix
    ./bluetooth.nix
    ./audio.nix
    ./fancontrol.nix
  ];

  # Desktop environment, shared system modules, and the NixOS modules
  # contributed by the spyro user are wired in flake.nix, in the same module
  # order the retired builder library used (see docs/adr/0004).

  networking.hostName = "two-b";

  users.users.spyro = {
    isNormalUser = true;
    home = "/home/spyro";
    extraGroups = [
      "wheel"
      "networkmanager"
      "docker"
      # kwin_wayland does DRM atomic commits on /dev/dri/card* (root:video,
      # mode 660) to configure the display. Without video-group membership the
      # commit fails with "Permission denied" and the session lands on a black
      # screen after login.
      "video"
    ];
  };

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

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.kernelModules = ["ntsync"];

  # Enable CUPS to print documents.
  services.printing.enable = true;

  environment.variables.EDITOR = "vim";
  programs.mtr.enable = true;

  security = {
    sudo.enable = false;
    sudo-rs.enable = false;
    run0 = {
      enable = true;
      enableSudoAlias = true;
      wheelNeedsPassword = true;
      # Cache the admin password for the session instead of re-prompting on
      # every sudo/run0 call. A command that shells out to sudo several times
      # (e.g. `config build` + the generation-prune step) then only asks once.
      # The credential stays valid for `polkit.settings.Polkitd.ExpirationSeconds`.
      persistentAuth.enable = true;
    };
    polkit.settings.Polkitd.ExpirationSeconds = 1800;
  };

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  # services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.11"; # Did you read the comment?
}
