# Lab local DNS, reverse proxy, and declarative containers

Research behind `machine/sp-nixos-lab/{dns,caddy,samba}.nix` and
`machine/sp-nixos-lab/containers/`. Question: make local domain names work for
sp-nixos-lab and its Docker containers, declare the containers in the host
config with auto-launch on deploy, and share storage with the desktop.

## DNS: dnsmasq chosen

- **mDNS/Avahi alone is not enough**: containers on Docker bridge networks can't
  receive multicast, and mDNS gives single-label `.local` names only — no
  multi-label subdomains (`dockhand.lab.internal`) and no wildcard.
  Avahi is still used for `sp-nixos-lab.local` (host-level, no config anywhere).
- **AdGuard Home / Pi-hole**: only worth it for network-wide ad blocking or as
  a DHCP-managed DNS for *all* LAN devices; overkill for a few lab names.
- **Router DNS**: not under flake control; rejected.
- **hosts files on clients**: no wildcards, per-client edits; rejected.
- dnsmasq: wildcard `address=/lab.internal/<ip>` + forwarding, one module,
  coexists with systemd-resolved (bind to the LAN interface; resolved keeps
  its 127.0.0.53 stub; `resolveLocalQueries` feeds dnsmasq resolved's upstreams).

Zone choice: `lab.internal` (`.internal` is ICANN-reserved for internal use;
avoided `.local` — mDNS territory — and `.test` — reserved for docs/tests).

Client wiring: `services.resolved.dnsDelegates` (systemd ≥ 258,
`systemd.dns-delegate(5)`) delegates *only* `lab.internal` to the lab on each
client — cleaner than resolved.conf `DNS=`/`Domains=~`, which would make the
lab a system-wide parallel resolver for every query on the client.

## Reverse proxy: Caddy chosen

- `services.caddy.virtualHosts` + `tls internal`: declarative, no ACME needed
  for private names; the internal CA root must be trusted once per client
  (`security.pki.certificateFiles`).
- Traefik/nginx-proxy-manager: more moving parts, less of a fit for a
  fully declarative flake (dynamic config, labels/DB state).
- Containers publish on `127.0.0.1` only; Caddy routes by Host header. This
  also sidesteps the firewall: Docker's published ports bypass the host
  firewall via DNAT/FORWARD, so a `0.0.0.0` publish would be LAN-exposed
  regardless of firewall rules.

## Containers: compose-on-systemd (the "auto-launch on deploy" answer)

Requirements: declare docker-compose stacks in the host config; they must
start automatically on every deploy and every boot.

- **Dockhand** (`fnsys/dockhand`, port 3000) is a Docker management UI: visual
  compose editor, REST API with bearer tokens, scheduled deployments, git-based
  deploys, and *adopting* containers deployed by other tools. It has **no NixOS
  integration** — its API could be called from a NixOS activation script, but
  that is imperative drift, not declaration. Decision: declarative layer in
  the flake; Dockhand adopts/manages on top (flake-deployed containers carry
  the normal compose labels, so adoption works).
- **`virtualisation.oci-containers`** (NixOS-native): also systemd units with
  auto-start, but it models containers, not compose files — no `depends_on`
  conditions, no compose networks, one unit per container. Loses fidelity with
  existing compose stacks.
- **Chosen**: `services.labStacks` — each stack is a compose definition (inline
  Nix attrs → generated YAML, or a path to an existing compose file) turned
  into a systemd oneshot running `docker compose --project-name <name> --file
  <store-path> up -d --remove-orphans`, `WantedBy=multi-user.target`:
  - **boot**: every `autoStart` stack starts;
  - **every `nixos-rebuild switch`**: switch-to-configuration restarts units
    whose unit file changed — the generated compose file is a store path that
    changes exactly when the stack's Nix expression changes — so changed
    stacks are re-applied (`up -d` creates/recreates/prunes) and unchanged
    stacks keep running. Confirmed against NixOS behavior; the same mechanism
    NixOS uses for all config-defined services.
  - Caveats handled in the module header: store path is read-only (no relative
    volume paths, no `.env` beside the file), Nix store is world-readable (no
    secrets), stack names must satisfy compose project-name rules.

## Samba

`services.samba` + `samba-wsdd` (WS-Discovery so the share shows under KDE's
"Network" without typing URLs); nmbd/winbindd disabled (no AD domain). Share
data on `/mnt/delta` (disko-managed sda1): tmpfiles rule re-applies
`spyro:users 0770` after every boot. Samba passwords live in Samba's TDB, not
the Nix store → set once out-of-band with `smbpasswd -a spyro`.