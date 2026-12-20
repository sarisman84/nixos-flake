# Reverse proxy in front of the lab's container stacks.
#
# Stacks (containers/stacks.nix) publish their ports on 127.0.0.1 only;
# Caddy routes by Host header on the lab.internal zone (dnsmasq resolves the
# zone to this host — see dns.nix). TLS uses Caddy's internal CA
# (`tls internal`), so clients must trust its root certificate once —
# docs/sp-nixos-lab.md has the two-b import steps.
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
  };
}
