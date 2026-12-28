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

  # Self-hosted GitHub Actions runner that publishes the Create SMP modpack
  # to the public pack host (/srv/pack-host, served by the caddy.nix vhost —
  # https://create-smp.spyridon-passas.com). Official nixpkgs runner package
  # + module (nixos/modules/services/continuous-integration/github-runners).
  # Runs as root: the publish workflows build with `nix shell` and check out
  # with git; this lab is a single-purpose host.
  #
  # One-time setup — the registration token is a root-owned out-of-band file
  # (same convention as the homarr encryption key: no secrets in the Nix
  # store), kept OUTSIDE the module-managed state dir
  # (/var/lib/github-runner/create-smp), which the module purges whenever the
  # configuration changes:
  #
  #   1. GitHub → repo Settings → Actions → Runners → New self-hosted
  #      runner; copy the registration token.
  #   2. On the lab:
  #        install -d -m 700 /var/lib/github-runner
  #        install -m 600 /dev/stdin /var/lib/github-runner/registration-token
  #        systemctl restart github-runner-create-smp
  #
  # The token file must STAY in place afterwards. The module re-registers
  # (purging state) when the config or the token file's content changes, and
  # re-registration with an expired registration token fails — so before any
  # change that could trigger re-registration (labels, url, token content),
  # drop a fresh token into the same file. A classic/fine-grained PAT would
  # make re-registration durable instead (see the module's `tokenFile`
  # option); the registration token is the simpler one-time setup.
  services.github-runners.create-smp = {
    enable = true;
    url = "https://github.com/CthulhuCabinet/create-smp";
    tokenFile = "/var/lib/github-runner/registration-token";
    extraLabels = [ "create-smp" ];
    # The runner registers as the hostname; re-registration (config change)
    # must replace that existing registration instead of failing on it.
    replace = true;
    user = "root"; # explicit — jobs need the nix daemon (and the docker socket)

    # HOME (the work dir) is wiped on every service start, so toolchain
    # caches must live outside it: keep the Go caches persistent (the publish
    # workflow builds packwiz with `go install`).
    extraEnvironment = {
      GOCACHE = "/var/cache/github-runner";
      GOPATH = "/var/lib/github-runner-go";
      XDG_CACHE_HOME = "/var/cache/github-runner";
    };

    # The service PATH already carries bash/coreutils/git/gnutar/gzip/nix;
    # the pack scripts (create-smp repo, scripts/pack-host.sh) and workflows
    # additionally need these. `go` builds the pinned packwiz in the publish
    # workflow (`go install …@<commit>`) — with GOCACHE/GOPATH above it is a
    # one-time compile, and the workflow needs no nix registry access.
    extraPackages = with pkgs; [
      go
      gnused
      gnugrep
      gawk
      findutils
      diffutils
      which
      curl
    ];

    # Module default for persistent runners is Restart = "no" (a failed
    # registration usually needs a human); on this single-purpose host a
    # crashed listener should come back on its own instead of silently
    # blocking the next publish. mkForce: the module's own definition is
    # unconditional, so the override has to win by priority.
    serviceOverrides = {
      Restart = lib.mkForce "on-failure";
      RestartSec = "30s";
      # The module's ProtectSystem=strict default makes everything except
      # its State/Runtime/Logs dirs read-only for jobs. Jobs need writable
      # paths outside those: the publish workflow writes snapshots to
      # /srv/pack-host, and the persistent Go caches above (GOPATH/GOCACHE,
      # deliberately outside the wiped work dir) must be writable for the
      # `go install` of the pinned packwiz.
      ReadWritePaths = [
        "/srv/pack-host"
        "/var/cache/github-runner"
        "/var/lib/github-runner-go"
      ];
      # Same story for file modes: the module hardens jobs with
      # UMask=0066 (everything the job creates is owner-only), which would
      # make published pack files unreadable to Caddy. The publish scripts
      # set umask 022 themselves as well; this keeps the whole job
      # consistent, so any future step writing to the pack host is correct.
      UMask = lib.mkForce "0022";
    };
  };

  # Host firewall: OFF — the posture the running system actually has:
  # firewall.service is active but installs no rules (empty nft ruleset;
  # verified on the host). The lab sits on a trusted LAN; WAN filtering is
  # the router's job, and docker's published ports reach containers via
  # DNAT. Stating it explicitly keeps a deploy from flipping the NixOS
  # default (ON) silently and starting to filter mid-verification. The
  # allowlist declarations in the modules (ssh 22, dnsmasq 53, caddy 80/443,
  # samba 139/445, wsdd, avahi) stay ready for a deliberate re-enablement.
  networking.firewall.enable = false;

  # Cloudflare Tunnel token (services.labStacks.cloudflared in
  # containers/stacks.nix): root-owned and out of the Nix store, following
  # the homarr encryption-key convention. Created empty at boot; content
  # survives switches. The ExecStartPre below gates the stack unit on it.
  systemd.tmpfiles.rules = [
    "d /var/lib/cloudflared 0700 root root -"
    "f /var/lib/cloudflared/tunnel-token 0600 root root -"
    # Persistent Go caches for the create-smp runner (serviceOverrides
    # ReadWritePaths above; the runner's work dir is wiped on every start).
    "d /var/cache/github-runner 0755 root root -"
    "d /var/lib/github-runner-go 0755 root root -"
  ];

  # Gate the cloudflared stack on its out-of-band secret: the unit stays
  # "activating" until /var/lib/cloudflared/tunnel-token has content, then
  # converts the raw token to the TUNNEL_TOKEN= env file the compose service
  # injects — the cloudflared image is scratch-based (no shell), so nothing
  # inside the container can read or poll the file itself. The generated
  # unit caps the start phase at 10min (first-run image pulls), which would
  # fail the unit if the token is pasted later than that; the wait must
  # outlive the cap. /run is tmpfs, so the env file is regenerated on every
  # unit start.
  systemd.services.docker-stack-cloudflared.serviceConfig = {
    TimeoutStartSec = lib.mkForce "infinity";
    ExecStartPre = [
      (pkgs.writeShellScript "cloudflared-token-env" ''
        until [ -s /var/lib/cloudflared/tunnel-token ]; do sleep 5; done
        install -d -m 755 /run/cloudflared
        umask 077
        printf 'TUNNEL_TOKEN=%s\n' "$(cat /var/lib/cloudflared/tunnel-token)" \
          > /run/cloudflared/tunnel.env
      '')
    ];
  };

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
