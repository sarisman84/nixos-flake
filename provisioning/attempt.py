"""One-shot install authorization on the booted installer. No device discovery fallback."""
import json
import os
import re
import subprocess
import sys
import uuid
from pathlib import Path
from install import preflight, install


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def sync_dir(path):
    fd = os.open(path, os.O_DIRECTORY | os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def topology():
    # MAJ:MIN refers to the mounted filesystem, unlike an arbitrary by-label link.
    root = Path('/sys/dev/block', run('findmnt', '-nro', 'MAJ:MIN', '/')).resolve(strict=True)
    require((root / 'partition').is_file(), 'installer root is not a partition')
    disk = root.parent
    esp, = [p for p in disk.iterdir() if (p / 'partition').exists()
            and (p / 'partition').read_text().strip() == '1']
    part = '/dev/' + esp.name
    loader, = Path('/sys/firmware/efi/efivars').glob('LoaderDevicePartUUID-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f')
    origin = loader.read_bytes()[4:].decode('utf-16-le').strip('\0').lower()
    require(origin == run('blkid', '-s', 'PARTUUID', '-o', 'value', part).lower(),
            'installer root does not belong to boot medium')
    run('udevadm', 'settle')
    require([d['name'] for d in devices() if d['partuuid'] == origin] == [esp.name],
            'ambiguous installer boot partition')
    return disk.name, part


def devices():
    return json.loads(run('lsblk', '--json', '--list', '--bytes', '--output',
                          'NAME,TYPE,SERIAL,SIZE,RO,LOG-SEC,PARTUUID,PKNAME'))['blockdevices']


def enrolled_disk(rows, serial, medium):
    matches = [d for d in rows if d['type'] == 'disk' and d['serial'] == serial]
    require(len(matches) == 1, 'expected exactly one whole disk with enrolled serial')
    target, = matches
    require(target['name'] != medium and not target['ro'], 'installer or read-only target')
    return target


def handoff(disk, esp_uuid):
    # BootNext is consumed by firmware. Never replace the operator's BootOrder.
    esp = Path(f'{disk}-part1')
    require(run('blkid', '-s', 'PARTUUID', '-o', 'value', esp).lower() == esp_uuid,
            'completed target no longer has the installed ESP')
    label = 'NixOS-' + esp_uuid
    def entries():
        return [m[1] for line in run('efibootmgr', '-v').splitlines()
                if (m := re.match(r'Boot([0-9A-Fa-f]{4})\*?\s+' + label + r'\s', line))
                and esp_uuid in line.lower() and 'bootx64.efi' in line.lower()]
    found = entries()
    if not found:
        run('efibootmgr', '--create-only', '--disk', str(disk), '--part', '1',
            '--label', label, '--loader', r'\EFI\BOOT\BOOTX64.EFI')
        found = entries()
    require(len(found) == 1, 'unable to identify target firmware entry')
    run('efibootmgr', '--bootnext', found[0])
    print('handoff: installed disk', flush=True)
    run('systemctl', '--no-block', 'reboot')


def main():
    medium, esp = topology()
    run('mount', '-t', 'vfat', '-o', 'ro,nosuid,nodev,noexec', esp, '/boot')
    payload = Path('/etc/one-shot/system').resolve(strict=True)
    record = Path('/boot/one-shot.json')
    if not record.exists():
        print(f'unarmed: {payload}', flush=True)
        return
    r = json.loads(record.read_text())
    nonce = str(uuid.UUID(r['attempt']))
    require(r['system'] == str(payload), 'selected build mismatch')
    machine = uuid.UUID(Path('/sys/class/dmi/id/product_uuid').read_text().strip())
    require(machine.int not in (0, (1 << 128)-1) and machine == uuid.UUID(r['machine']),
            'machine identity mismatch')
    require(isinstance(r['serial'], str) and r['serial'].strip(), 'missing disk serial')
    run('udevadm', 'settle')
    target = enrolled_disk(devices(), r['serial'], medium)
    # Pin the kernel disk sequence, not a /dev/sdX name reusable after unplugging.
    sequence = Path('/sys/class/block', target['name'], 'diskseq').read_text().strip()
    disk = Path('/dev/disk/by-diskseq', sequence)
    require(disk.resolve(strict=True).name == target['name'], 'disk sequence mismatch')
    state = Path('/var/lib/one-shot')
    state.mkdir(exist_ok=True, mode=0o700)
    sync_dir(state.parent)
    spent = state / nonce
    complete = state / (nonce + '.complete')
    if spent.exists():
        if complete.is_file():
            handoff(disk, complete.read_text())
            return
        print('spent: explicit rearming required', flush=True)
        return
    run('nix', '--extra-experimental-features', 'nix-command', '--offline', '--quiet', 'store',
        'verify', '--recursive', '--no-trust', str(payload))
    # Checking a large workstation closure can take minutes. Repeat discovery at
    # the commit point; a replaced drive must not inherit the previous match.
    run('udevadm', 'settle')
    rows = devices()
    require(enrolled_disk(rows, r['serial'], medium) == target and
            Path('/sys/class/block', target['name'], 'diskseq').read_text().strip() == sequence,
            'target changed during payload verification')
    plan = preflight(payload, target, rows)
    # Exclusive open fails for mounted or in-use disks. No write before fsync.
    os.close(os.open(disk, os.O_EXCL | os.O_RDWR))
    with spent.open('x') as out:
        out.flush()
        os.fsync(out.fileno())
    sync_dir(state)
    print('consumed: ' + nonce, flush=True)
    install(plan, payload, disk)
    with complete.open('x') as out:
        out.write(plan['esp'])
        out.flush()
        os.fsync(out.fileno())
    sync_dir(state)
    handoff(disk, plan['esp'])


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f'refused or interrupted: {error}')
