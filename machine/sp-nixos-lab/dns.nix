# Local DNS + name service for sp-nixos-lab and its container stacks.
#
# - dnsmasq answers the *.lab.internal zone authoritatively (wildcard -> this
#   host's IP); Caddy (caddy.nix) then routes per service by Host header.
#   Everything outside the zone is forwarded upstream via systemd-resolved's
#   upstream list (services.dnsmasq.resolveLocalQueries defaults to true, so
#   dnsmasq's resolv-file is /etc/dnsmasq-resolv.conf -> the real upstreams
#   resolved learned from DHCP, not the stub).
# - avahi publishes sp-nixos-lab.local over mDNS, so the bare hostname works
#   on the LAN with no DNS configuration anywhere (two-b runs
#   systemd-resolved, which answers .local queries from avahi's ads).
#
# PREREQUISITE: this host takes its address via DHCP (networking.nix). Make
# the router hand out the SAME address forever — a DHCP reservation for the
# NIC's MAC — or the wildcard address below and two-b's DNS pointer
# (machine/two-b/networking.nix) go stale. Both reference labIPv4 below;
# update them together if the reservation ever changes.
{
  config,
  lib,
  ...
}: let
  labIPv4 = "192.168.10.157";
  dnsZone = "lab.internal"; # ICANN-reserved TLD for internal use; .local is mDNS territory
in {
  services.dnsmasq = {
    enable = true;
    settings = {
      # Bind only to the LAN interface so systemd-resolved keeps its stub
      # listener on 127.0.0.53:53 — the two coexist without conflict.
      # (eno2 is this host's NIC; see `ip -o link` on the lab.)
      interface = "eno2";
      "bind-interfaces" = true;

      # Wildcard: every name under the zone resolves to this host.
      address = ["/${dnsZone}/${labIPv4}"];

      "domain-needed" = true; # don't forward single-label names upstream
      "bogus-priv" = true; # don't forward reverse lookups of private ranges
      "local-service" = true; # only answer clients on local subnets
    };
  };

  # mDNS for sp-nixos-lab.local (publishes hostname + addresses).
  services.avahi = {
    enable = true;
    openFirewall = true; # UDP 5353
    # This nixpkgs' avahi module defaults to publish DISABLED
    # (settings.publish.disable-publishing = true, publish-addresses = false):
    # the daemon then joins the mDNS group but answers no queries, so
    # sp-nixos-lab.local never resolves from the LAN. Turn publishing on.
    # (The old services.avahi.publish.enable is obsolete — the module warns.)
    settings = {
      # Advertise only on the LAN NIC. publish-addresses registers an A record
      # for every local IPv4, so without this the docker bridges (docker0
      # 172.17.0.1, br-* 172.18.0.1) get published too and an IPv4-only client
      # can be handed an unreachable container address. eno2 is this host's NIC
      # — the same interface dnsmasq binds to above.
      server.allow-interfaces = [ "eno2" ];
      publish = {
        disable-publishing = false;
        publish-addresses = true;
      };
    };
  };

  # Let the lab resolve its own zone too (curl https://dockhand.lab.internal
  # from the lab itself): delegate lab.internal to this host's dnsmasq, which
  # listens on the LAN address above. The "~" prefix makes it a route-only
  # domain; without it the zone becomes a search suffix appended to every
  # unresolved name (same trap as machine/two-b/networking.nix).
  services.resolved.dnsDelegates.lab = {
    Delegate = {
      DNS = labIPv4;
      Domains = "~${dnsZone}";
    };
  };

  # dnsmasq serves the LAN on port 53. The host firewall drops inbound by
  # default; docker's published ports bypass it via DNAT/FORWARD (which is
  # why containers need no rules here, but host services do).
  networking.firewall.allowedUDPPorts = [53];
  networking.firewall.allowedTCPPorts = [53];
}
