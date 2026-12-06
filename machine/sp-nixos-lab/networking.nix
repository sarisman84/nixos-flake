# Networking for sp-nixos-lab — headless host, plain DHCP via
# systemd-networkd. With networking.useDHCP (default true) NixOS generates
# catch-all DHCP configs for any physical ethernet / WLAN interface, so no
# interface names are needed — the NIC's kernel-assigned name (enp*s0 or
# similar) is picked up automatically.
{...}: {
  networking.useNetworkd = true;
  networking.useDHCP = true;

  services.resolved.enable = true;
}
