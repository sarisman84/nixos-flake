# Reverse proxy in front of the lab's container stacks.
#
# Stacks (containers/stacks.nix) publish their ports on 127.0.0.1 only;
# Caddy routes by Host header on the lab.internal zone (dnsmasq resolves the
# zone to this host — see dns.nix). TLS uses Caddy's internal CA
# (`tls internal`), so clients must trust its root certificate once —
# docs/sp-nixos-lab.md has the two-b import steps.
#
# One vhost is public instead of lab.internal: the Create SMP pack host
# (create-smp.spyridon-passas.com), served straight from the filesystem —
# no container behind it. The public entry point is a Cloudflare Tunnel
# (containers/stacks.nix, `services.labStacks.cloudflared`): cloudflared
# dials out to Cloudflare's edge — no inbound port-forward, and the router's
# WAN-side HTTPS management (which owns WAN 443, has no disable toggle on
# this firmware build, and is dropped from the WAN side anyway) stays out of
# the path. The vhost below is therefore an explicit `http://` site address:
# plain HTTP, Host-routed, no automatic HTTPS/ACME, because the tunnel's
# ingress fetches it at 127.0.0.1:80 and Cloudflare's edge holds the public
# certificate.
#
# Adding a service: declare the stack in containers/stacks.nix (publishing on
# 127.0.0.1:<port>), add a vhost here, and make sure dnsmasq's wildcard covers
# the name (it does — every *.lab.internal name resolves here).
{
  config,
  lib,
  ...
}: let
  dnsZone = "lab.internal";
in {
  # Pack host root served by the public vhost below. The self-hosted runner
  # (github-runner.nix) writes snapshots here as root; Caddy only reads.
  # Created at boot so the file_server root always exists.
  systemd.tmpfiles.rules = [ "d /srv/pack-host 0755 root root -" ];

  services.caddy = {
    enable = true;
    openFirewall = true; # TCP 80/443 (+ UDP 443 for HTTP/3)

    virtualHosts."sp-nixos-lab.${dnsZone}" = {
      extraConfig = ''
        tls internal
        respond "sp-nixos-lab — ok" 200
      '';
    };

    virtualHosts."dockhand.${dnsZone}" = {
      extraConfig = ''
        tls internal
        reverse_proxy 127.0.0.1:3000
      '';
    };

    virtualHosts."homarr.${dnsZone}" = {
      extraConfig = ''
        tls internal
        reverse_proxy 127.0.0.1:7575
      '';
    };

    # Public pack host for the Create SMP modpack, served behind the
    # Cloudflare Tunnel (containers/stacks.nix): the explicit `http://`
    # scheme disables automatic HTTPS — no ACME, no redirect — because the
    # tunnel's ingress fetches this origin over plain HTTP and Cloudflare's
    # edge holds the public certificate. Layout under the root: index.html
    # (generated), latest/ (symlink to the promoted stable version),
    # versions/<v>/ (immutable snapshots), promotion-log.txt.
    # Publishing/rollback: create-smp repo, docs/pack-host.md.
    virtualHosts."http://create-smp.spyridon-passas.com" = {
      extraConfig = ''
        root * /srv/pack-host
        encode zstd gzip
        file_server
      '';
    };
  };
}
