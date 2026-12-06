#!/usr/bin/env bash
# Public flake boundary for the two-b configuration. No switch.
set -euo pipefail
nix eval --json .#nixosConfigurations.two-b --apply 'x: let c = x.config; in
  assert c.networking.hostName == "two-b" && x.pkgs.stdenv.hostPlatform.system == "x86_64-linux";
  assert c.services.desktopManager.plasma6.enable && c.users.users.spyro.isNormalUser;
  assert !c.services.openssh.enable && c.boot.loader.systemd-boot.enable;
  assert x.pkgs.config.permittedInsecurePackages == ["electron-42.11.18" "rider-2026.2.4"];
  assert c.nix.gc.automatic && c.nix.gc.dates == ["weekly"] && c.nix.gc.options == "--delete-older-than 300d";
  assert c.fileSystems."/".device == "/dev/disk/by-uuid/f5e6e887-d1bf-48af-b8c9-c658db96c22a";
  assert c.fileSystems."/boot".device == "/dev/disk/by-uuid/F1AC-5D8E";
  true'
