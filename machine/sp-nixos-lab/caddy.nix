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
# no container behind it. Real DNS (Squarespace) → router port-forward of
# TCP 80/443 → this host; with no `tls` directive Caddy uses its default
# public ACME (Let's Encrypt). Prerequisites on the router side: the
# port-forward AND fixing the router's own WAN-side 443 responder (it
# currently answers with the router's certificate, which would break the
# ACME TLS-ALPN challenge). Until then Caddy logs ACME errors and keeps
# retrying.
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

    # Public pack host for the Create SMP modpack. No `tls` directive →
    # Caddy's default public ACME (Let's Encrypt). Layout under the root:
    # index.html (generated), latest/ (symlink to the promoted stable
    # version), versions/<v>/ (immutable snapshots), promotion-log.txt.
    # Publishing/rollback: create-smp repo, docs/pack-host.md.
    virtualHosts."create-smp.spyridon-passas.com" = {
      extraConfig = ''
        root * /srv/pack-host
        encode zstd gzip
        file_server
      '';
    };
  };
}
