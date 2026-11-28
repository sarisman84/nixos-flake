{
  nixpkgs,
  target,
  layout,
  admin,
  publicKey,
}: let
  inherit (nixpkgs) lib;
  name = target.config.networking.hostName;
  partUuid = role: let
    digest = builtins.hashString "sha256" "one-shot:${name}:${role}";
    segment = offset: length: builtins.substring offset length digest;
  in "${segment 0 8}-${segment 8 4}-4${segment 13 3}-8${segment 17 3}-${segment 20 12}";
  plan =
    layout
    // {
      esp = partUuid "esp";
      root = partUuid "root";
    };
  provisioned = target.extendModules {
    modules = [
      ({...}: {
        fileSystems = lib.mkForce {
          "/" = {
            device = "/dev/disk/by-partuuid/${plan.root}";
            fsType = plan.rootFormat;
          };
          "/boot" = {
            device = "/dev/disk/by-partuuid/${plan.esp}";
            fsType = "vfat";
            options = ["umask=0077"];
          };
        };
        boot.loader.systemd-boot.enable = true;
        boot.loader.efi.canTouchEfiVariables = lib.mkForce false;
        services.openssh = {
          enable = true;
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
          };
        };
        users.users.${admin}.openssh.authorizedKeys.keys = [publicKey];
      })
    ];
  };
in
  assert target.pkgs.stdenv.hostPlatform.system == "x86_64-linux";
  assert target.config.users.users.${admin}.isNormalUser;
  assert builtins.match "(ssh-ed25519|ssh-rsa|ecdsa-sha2-[^ ]+) [A-Za-z0-9+/=]+( [^\n]*)?" publicKey != null;
  assert builtins.elem plan.rootFormat ["ext4" "btrfs"];
  assert builtins.isInt plan.espMiB && plan.espMiB >= 256 && plan.espMiB <= 8192; {
    system = provisioned.config.system.build.toplevel;
    media = import ./media.nix {inherit nixpkgs;} {
      target = provisioned;
      extraModules = [
        {
          environment.etc."one-shot/layout.json".text = builtins.toJSON plan;
        }
      ];
    };
  }
