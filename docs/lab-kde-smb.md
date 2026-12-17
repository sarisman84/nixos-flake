# Connecting to sp-nixos-lab's share from KDE Plasma (two-b)

The lab exports `/mnt/delta` (the 1 TB HDD, `sda1`) as the Samba share
`delta`, authenticated as user `spyro`. See `docs/sp-nixos-lab.md` for the
server-side config.

## One-time setup

Set spyro's Samba password on the lab (separate from the Unix login password;
Samba keeps its own password database):

```bash
ssh root@sp-nixos-lab 'smbpasswd -a spyro'
```

## Connect in Dolphin

1. In Dolphin press `Ctrl+L` and type:

   ```
   smb://sp-nixos-lab.lab.internal/delta
   ```

   (use `smb://192.168.10.157/delta` if DNS isn't set up yet)

2. When prompted: username `spyro`, the Samba password from above; tick
   *Remember password* (KWallet stores it).
3. The share opens read/write — `/mnt/delta` is owned by spyro on the server.

The share also appears under **Network** in Dolphin (WS-Discovery, provided by
`samba-wsdd` on the lab): double-click *sp-nixos-lab*, then `delta`.

To reconnect quickly later: right-click the share in Dolphin → **Add to
Places** — it stays in the sidebar across sessions.

## Kernel-level mount (optional)

KIO's `smb://` is enough for file manager use. For apps that need a real
mountpoint, use `mount.cifs` with a credentials file kept **outside** the
flake (secrets must not live in the Nix store):

```bash
sudo mkdir -p /mnt/delta
# /root/.smbcreds (chmod 600), on two-b:
#   username=spyro
#   password=<the Samba password>
#   domain=WORKGROUP
sudo mount -t cifs //sp-nixos-lab.lab.internal/delta /mnt/delta \
  -o credentials=/root/.smbcreds,uid=1000,gid=1000
```

The lab's Samba module installs a setuid `mount.cifs` wrapper for mounting
from the lab side; on two-b the regular `cifs-utils` package provides
`mount.cifs` (add it to the system packages if missing).

## Troubleshooting

- **Name doesn't resolve**: `resolvectl query dockhand.lab.internal` should
  return `192.168.10.157`; the delegate lives in
  `machine/two-b/networking.nix` (`services.resolved.dnsDelegates.lab`).
- **Connection refused/timeout**: check the lab's firewall state — Samba's
  ports (139/445) are opened by `services.samba.openFirewall`; confirm with
  `ssh root@sp-nixos-lab 'ss -ltnp | grep -E "139|445"'`.
- **Permission denied**: the Samba password must be set (step above), and the
  share is restricted to `valid users = spyro`.