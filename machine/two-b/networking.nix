{ config, pkgs, lib, ... }:  
{
    
    services.resolved.enable = true;

    # Split DNS for the homelab: delegate the lab.internal zone to
    # sp-nixos-lab's dnsmasq (machine/sp-nixos-lab/dns.nix). Only queries for
    # that zone go to the lab — everything else keeps using the router's DNS
    # from DHCP (systemd.dns-delegate(5), systemd >= 258). The "~" prefix is
    # load-bearing: it makes the zone a route-only domain; without it the
    # zone becomes a search suffix that gets appended to every unresolved
    # name. The lab's address comes from a DHCP reservation — if it ever
    # changes, update machine/sp-nixos-lab/dns.nix and this line together.
    services.resolved.dnsDelegates.lab = {
      Delegate = {
        DNS = "192.168.10.157";
        Domains = "~lab.internal";
      };
    };

    # Allow inbound mDNS (UDP 5353) so *.local names resolve from this host
    # (e.g. sp-nixos-lab.local, published by the lab's avahi). mDNS replies
    # are unicast to port 5353 but do not match the conntrack entry of the
    # multicast query that elicited them, so they arrive as NEW connections
    # and would be dropped by the firewall's default policy.
    networking.firewall.allowedUDPPorts = [ 5353 ];

    networking.networkmanager.enable = true;

    networking.wireless.enable = true ;  # Enables wireless support via wpa_supplicant. 

    # Configure network proxy if necessary
    #networking.proxy.default = "http://user:password@proxy:port/";
    #networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";


    # Open ports in the firewall.
    #networking.firewall.allowedTCPPorts = [ 47989 47990 47998 47999 ];
    #networking.firewall.allowedUDPPorts = [ 47989 47990 47998 47999 ];
    # Or disable the firewall altogether.
    #networking.firewall.enable = false;
}
