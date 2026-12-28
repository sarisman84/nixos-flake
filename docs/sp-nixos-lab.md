# sp-nixos-lab — local DNS, reverse proxy, container stacks, file share, pack host

Headless homelab host (`x86_64-linux`, DHCP on `192.168.10.0/24`, disko-managed,
NIC `eno2`). This page covers the lab networking/storage stack: dnsmasq +
Caddy for `*.lab.internal` names, declarative docker-compose stacks, the
Samba share on `/mnt/delta`, and the public Create SMP pack host.

## Layout

| Concern | File |
|---|---|
| DNS (dnsmasq + avahi + self-delegation) | `machine/sp-nixos-lab/dns.nix` |
| Reverse proxy (Caddy, `tls internal`) | `machine/sp-nixos-lab/caddy.nix` |
| File share (Samba + WS-Discovery) | `machine/sp-nixos-lab/samba.nix` |
| Container stacks — module semantics | `machine/sp-nixos-lab/containers/default.nix` |
| Container stacks — declarations | `machine/sp-nixos-lab/containers/stacks.nix` |
| GitHub Actions runner (pack publishing) | `machine/sp-nixos-lab/configuration.nix` |
| Client split DNS (two-b side) | `machine/two-b/networking.nix` |

## Naming

- `*.lab.internal` → the lab. dnsmasq answers the whole zone with a wildcard
  (`address=/lab.internal/192.168.10.157`); Caddy then routes per service by
  Host header. TLS uses Caddy's internal CA.
- `sp-nixos-lab.local` → mDNS (avahi); works on the LAN with no DNS setup.
  Note: this nixpkgs' avahi module defaults to publishing **off**
  (`settings.publish.disable-publishing = true`), so `dns.nix` enables it
  explicitly and pins `allow-interfaces` to `eno2` — otherwise `publish-addresses`
  also registers the docker bridge IPs (172.17/172.18) and clients can be
  handed an unreachable container address.
  Clients need inbound UDP 5353 open in their firewall (mDNS replies are
  unicast and don't match the conntrack entry of the multicast query that
  elicited them) — two-b does this in `machine/two-b/networking.nix`.
- Clients resolve `lab.internal` through a systemd-resolved **dns-delegate**
  (`services.resolved.dnsDelegates.lab`), so only that zone goes to the lab —
  all other DNS keeps using the router. The delegate's domain must carry the
  `~` prefix (route-only); without it the zone becomes a search suffix that
  gets appended to every unresolved name.

## Public pack host (Create SMP)

`https://create-smp.spyridon-passas.com` serves the Create SMP modpack
snapshots straight from the filesystem — Caddy vhost in `caddy.nix`, root
`/srv/pack-host` (created via tmpfiles), written by a self-hosted GitHub
Actions runner (`services.github-runners.create-smp` in `configuration.nix`,
official nixpkgs module + package, label `create-smp`) from the private
create-smp repo's publish/rollback workflows. Unlike everything else on this
host it is **not** on `lab.internal`, and it has no inbound path at all: the
public entry point is a **Cloudflare Tunnel** (`services.labStacks.cloudflared`
in `containers/stacks.nix`). cloudflared dials out to Cloudflare's edge, so
the lab needs no port-forward and the router's WAN-side HTTPS management —
which owns WAN 443, has no disable toggle on this firmware build, and is
dropped from the WAN side anyway — stays out of the path. The DNS zone is on
Cloudflare; the tunnel's public hostname is a proxied CNAME to
`<tunnel>.cfargotunnel.com`, so Cloudflare's edge serves the public
certificate and fetches the origin through the tunnel. The origin is Caddy's
`http://` vhost (plain HTTP, Host-routed, no ACME — an explicit `http://`
scheme disables automatic HTTPS); the tunnel ingress points it at
`http://127.0.0.1:80`, and the container runs with host networking so that
address is this host's Caddy.

One-time setup before the first public publish:

1. **Cloudflare tunnel**: dashboard → Zero Trust → Networks → Tunnels →
   create a remote-managed tunnel and copy its token. Then on the lab (the
   token file already exists, 0600 root, via tmpfiles):

   ```bash
   # paste the token, then Ctrl-D
   install -m 600 /dev/stdin /var/lib/cloudflared/tunnel-token
   ```

   The stack unit sits in `activating` until this file has content, then
   starts the container — no restart needed. Rotating the token later:
   rewrite the file, then `systemctl restart docker-stack-cloudflared`.

   In the tunnel's *Public hostname* tab add `create-smp.spyridon-passas.com`
   → type `HTTP`, URL `http://127.0.0.1:80`. The zone's nameservers are
   already Cloudflare's; that step creates the hostname CNAME. The router's
   old port-forwards to this host are obsolete and can be deleted.
2. **Runner registration**: GitHub → create-smp repo → Settings → Actions →
   Runners → new self-hosted runner; then on the lab:

   ```bash
   install -d -m 700 /var/lib/github-runner
   # paste the registration token, then Ctrl-D
   install -m 600 /dev/stdin /var/lib/github-runner/registration-token
   systemctl restart github-runner-create-smp
   ```

   **Keep the token file in place** — the module re-registers (purging state)
   whenever the configuration or the token file's content changes, and
   re-registration with an expired registration token fails. Put a fresh
   token into the same file before any change that could trigger that.
   Full publishing/rollback runbook: create-smp repo, `docs/pack-host.md`.

Operations: `systemctl status|restart github-runner-create-smp`, the runner
logs under `/var/log/github-runner/create-smp`, the promotion history is
`/srv/pack-host/promotion-log.txt`. The runner package is pinned by nixpkgs
and the module passes `--disableupdate`, so upstream self-updates never
apply — the version moves with `nix flake update`.

## Prerequisite: stable lab address

The lab takes its address via DHCP. **Create a DHCP reservation on the router**
for the lab's NIC so it keeps `192.168.10.157` forever. If the address ever
changes, update in lockstep: `labIPv4` in `machine/sp-nixos-lab/dns.nix` and
the delegate `DNS=` in `machine/two-b/networking.nix`.

## Deploy

```bash
config build sp-nixos-lab
```

First deploy: the `docker-stack-dockhand` unit adopts the manually deployed
Dockhand container (same compose project + volume names → state in the
`dockhand_dockhand_data` volume is preserved; the published port moves to
`127.0.0.1:3000` because Caddy now fronts it). The old
`/home/spyro/containers/dockhand` directory on the lab becomes unused and can
be deleted afterwards.

## Post-deploy one-time steps

1. **Samba password** for spyro (Samba's TDB is not Nix-managed):

   ```bash
   ssh root@sp-nixos-lab 'smbpasswd -a spyro'
   ```

2. **Trust Caddy's internal CA** from two-b (browsers warn on
   `https://*.lab.internal` until then). The CA root is generated on the lab's
   first Caddy start; copy it into the flake and enable it:

   ```bash
   scp root@sp-nixos-lab:/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt \
       machine/two-b/caddy-root-ca.crt
   ```

   then add to `machine/two-b/configuration.nix`:

   ```nix
   security.pki.certificateFiles = [ ./caddy-root-ca.crt ];
   ```

   and rebuild two-b. (The root cert is public material; the private key
   stays on the lab.)

3. **Verify** from two-b:

   ```bash
   resolvectl query dockhand.lab.internal   # -> 192.168.10.157
   ping -c1 sp-nixos-lab.local              # mDNS
   curl -Ik https://dockhand.lab.internal   # -k until the CA is trusted
   ```

## Adding a container stack

1. Declare it in `machine/sp-nixos-lab/containers/stacks.nix` (template in the
   file): publish ports on `127.0.0.1` only, named/absolute volume paths, no
   secrets (the Nix store is world-readable).
2. Add the matching Caddy vhost in `machine/sp-nixos-lab/caddy.nix`.
3. `config build sp-nixos-lab` — the stack is applied by a systemd oneshot
   (`docker compose up -d --remove-orphans`) on deploy and on every boot;
   changing the stack's Nix expression re-applies it on the next deploy
   (unchanged stacks are not touched).
4. Optional: adopt/manage the container in Dockhand's UI — flake-deployed
   containers carry the normal compose labels, and Dockhand can adopt them.

**Pre-deploy prerequisite for the `homarr` stack:** Homarr requires
`SECRET_ENCRYPTION_KEY`, which the stack reads from `/var/lib/homarr/encryption-key`
on the lab (root-owned, out-of-band — like the Samba password — because the
stack's Nix store path must not contain the secret). Create it on the lab
before the first deploy, or the container crash-loops:

```bash
ssh root@<lab> 'install -d -m 700 /var/lib/homarr && umask 077 && head -c 32 /dev/urandom | od -An -tx1 | tr -d " \n" > /var/lib/homarr/encryption-key'
```

(The lab's minimal config has no `openssl`; `od`/`tr` come from coreutils,
which is always present. The result is a 64-char hex string — check with
`wc -c < /var/lib/homarr/encryption-key` → `64`.)

## Firewall notes

The lab currently runs **without host filtering**: `firewall.service` is
active but installs no rules (empty nft ruleset), and
`networking.firewall.enable = false` in `configuration.nix` now pins that
posture explicitly so a deploy cannot start filtering mid-verification. The
allowlist declarations stay ready for a deliberate re-enablement: Caddy
80/443 (`openFirewall`), dnsmasq 53 (`networking.firewall.allowed*Ports` in
`dns.nix`), Samba 139/445 + 137/138 udp, WS-Discovery 3702/udp, avahi
5353/udp (all `openFirewall`), ssh 22. Docker's published ports bypass any
host filtering via DNAT anyway — which is why stacks bind to `127.0.0.1`.

## Research background

Why this stack (dnsmasq + Caddy + systemd-on-top-of-compose) and not the
alternatives — see `docs/research/lab-local-dns-and-containers.md`.