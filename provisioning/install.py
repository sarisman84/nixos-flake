"""Install the locally verified closure on the single disk authorized by attempt.py."""
import json
import os
import subprocess
from pathlib import Path


def call(*args):
    subprocess.run(args, check=True)


def preflight(payload, disk, target, devices):
    plan = json.loads(Path('/etc/one-shot/layout.json').read_text())
    if any(d['partuuid'] in (plan['esp'], plan['root']) and d['pkname'] != target['name']
           for d in devices):
        raise ValueError('partition identity already in use on another disk')
    info = subprocess.check_output(['nix', '--extra-experimental-features', 'nix-command',
                                    'path-info', '--closure-size', '--json', str(payload)])
    size = json.loads(info)[str(payload)]['closureSize']
    if target['size'] < size + (plan['espMiB'] + 512) * 1024**2:
        raise ValueError('target too small for payload')
    return plan


def install(plan, payload, disk):
    call('sgdisk', '--zap-all', disk)
    print('target write: previous partition table removed', flush=True)
    call('sgdisk', '--clear', '-n', f"1:0:+{plan['espMiB']}M", '-t', '1:ef00',
         '-u', '1:'+plan['esp'], '-n', '2:0:0', '-t', '2:8300', '-u', '2:'+plan['root'], disk)
    call('partprobe', disk)
    call('udevadm', 'settle')
    esp, root = (Path(f'{disk}-part{i}') for i in (1, 2))
    for dev, role in [(esp, 'esp'), (root, 'root')]:
        found = subprocess.check_output(['blkid', '-p', '-s', 'PART_ENTRY_UUID', '-o', 'value', dev], text=True)
        if found.strip().lower() != plan[role]:
            raise ValueError('new partition identity mismatch')
    call('mkfs.vfat', '-F', '32', esp)
    if plan['rootFormat'] == 'btrfs':
        call('mkfs.btrfs', '-f', root)
    else:
        call('mkfs.ext4', '-q', '-F', root)
    Path('/mnt').mkdir(exist_ok=True)
    call('mount', root, '/mnt')
    try:
        Path('/mnt/boot').mkdir()
        call('mount', esp, '/mnt/boot')
        call('nixos-install', '--root', '/mnt', '--system', payload,
             '--no-root-passwd', '--no-channel-copy', '--option', 'substituters', '')
        if not Path('/mnt/boot/EFI/BOOT/BOOTX64.EFI').is_file():
            raise ValueError('installed system lacks EFI fallback loader')
        os.sync()
    finally:
        call('umount', '--recursive', '/mnt')
