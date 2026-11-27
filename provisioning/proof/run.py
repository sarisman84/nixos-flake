"""Run from the repo root: python3 provisioning/proof/run.py (KVM and UEFI)."""
import contextlib
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

WORK = Path(tempfile.mkdtemp(prefix='one-shot-proof-'))
MACHINE = '132dcca8-b008-4bd0-8d90-c701b357a558'
SERIAL = 'PROOF-TARGET'
print('Proof artifacts:', WORK, flush=True)


def cmd(*args):
    return subprocess.check_output(args, text=True).strip()


def build(attr):
    expr = ('let f=builtins.getFlake (toString ./.); x=import ./provisioning/proof/fixtures.nix '
            '{flake=f; publicKey=builtins.getEnv "PROOF_PUBLIC";}; in x.' + attr)
    cmd('nix', 'build', '--impure', '--out-link', WORK/attr, '--expr', expr)
    link = WORK/attr
    if not link.exists():  # Named outputs such as OVMF's fd and e2fsprogs' bin.
        link, = WORK.glob(attr+'-*')
    return link.resolve(strict=True)


def copy(src, dest):
    cmd('cp', '--reflink=auto', '--sparse=always', src, dest)
    dest.chmod(0o600)


@contextlib.contextmanager
def vm(tag, medium=True, machine=MACHINE, serial=SERIAL, extra='DATA', network=False, ro=False):
    log = WORK/(tag+'.serial')
    args = [qemu/'bin/qemu-system-x86_64', '-machine', 'q35,accel=kvm', '-cpu', 'host',
            '-smp', '4', '-m', '4096', '-display', 'none', '-monitor', 'none',
            '-serial', 'file:'+str(log), '-uuid', machine,
            '-drive', f'if=pflash,unit=0,format=raw,readonly=on,file={fw}/FV/OVMF_CODE.fd',
            '-drive', f'if=pflash,unit=1,format=raw,file={WORK}/vars',
            '-drive', f'if=none,id=os,format=raw,file={WORK}/os', '-device',
            f'virtio-blk-pci,drive=os,serial={serial},bootindex=2',
            '-drive', f'if=none,id=data,format=raw,file={WORK}/data', '-device',
            f'virtio-blk-pci,drive=data,serial={extra}']
    if medium:
        args += ['-device', 'qemu-xhci', '-drive',
                 f'if=none,id=stick,format=raw,file={WORK}/usb,readonly={"on" if ro else "off"}',
                 '-device', 'usb-storage,drive=stick,serial=PROOF-USB,bootindex=1']
    args += ['-nic', f'user,model=virtio-net-pci,restrict=on,hostfwd=tcp:127.0.0.1:{port}-:22' if network else 'none']
    with (WORK/(tag+'.qemu')).open('wb') as err:
        proc = subprocess.Popen(args, stderr=err)
        def wait(text, timeout=360):
            until = time.monotonic()+timeout
            while time.monotonic() < until and proc.poll() is None:
                serial_log = log.read_text(errors='replace') if log.exists() else ''
                if text in serial_log:
                    return
                if 'refused or interrupted:' in serial_log and text not in serial_log:
                    break
                time.sleep(.15)
            raise RuntimeError(f'{tag}: missing {text!r}; inspect {log}')
        try:
            yield wait
        finally:
            proc.kill()
            proc.wait()


def arm(payload, **override):
    r = json.loads(cmd(sys.executable, 'provisioning/arm.py', '--machine', MACHINE,
                       '--serial', SERIAL, '--system', payload))
    (WORK/'record').write_text(json.dumps(r | override))
    # make-disk-image's GPT ESP starts at 8 MiB. Read its offset rather than assuming it.
    table = json.loads(cmd('sfdisk', '--json', WORK/'usb'))['partitiontable']
    offset = table['sectorsize'] * table['partitions'][0]['start']
    cmd(mtools/'bin/mcopy', '-o', '-i', f'{WORK}/usb@@{offset}', WORK/'record', '::one-shot.json')


def assert_unchanged(*disks):
    for disk in disks:
        cmd(qemu/'bin/qemu-img', 'compare', '-q', '-f', 'raw', '-F', 'raw', WORK/disk, WORK/(disk+'.before'))


def damage_fixture(commands):
    # Edit only a disposable image, with no host mounts, loop devices or sudo.
    table = json.loads(cmd('sfdisk', '--json', WORK/'usb'))['partitiontable']
    root = table['partitions'][1]
    start, size = (root[k] * table['sectorsize'] for k in ('start', 'size'))
    part = WORK/'fixture.ext4'
    cmd('dd', f'if={WORK}/usb', f'of={part}', 'bs=4M', f'skip={start}B', f'count={size}B', 'conv=sparse', 'status=none')
    for instruction in commands:
        cmd(e2fs/'bin/debugfs', '-w', '-R', instruction, part)
    cmd('dd', f'if={part}', f'of={WORK}/usb', 'bs=4M', f'seek={start}B', 'conv=notrunc', 'status=none')
    part.unlink()


def ssh(script):
    args = ['ssh', '-F', '/dev/null', '-i', WORK/'operator', '-p', str(port),
            '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no',
            '-o', 'UserKnownHostsFile=/dev/null', '-o', 'ConnectTimeout=2', 'operator@127.0.0.1']
    for _ in range(60):
        if subprocess.run(args + ['true'], stderr=subprocess.DEVNULL).returncode == 0:
            return cmd(*args, script)
        time.sleep(1)
    raise RuntimeError('installed system did not accept operator key')


def prove(which, comprehensive):
    system = build(which+'.system')
    image = build(which+'.media')/'nixos.img'
    name = 'proof-a' if comprehensive else 'proof-b'
    copy(previous, WORK/'os')
    with (WORK/'os').open('ab') as out:
        out.truncate(18 * 1024**3)
    copy(image, WORK/'usb')
    copy(fw/'FV/OVMF_VARS.fd', WORK/'vars')
    if comprehensive:
        with vm('normal', medium=False) as wait:
            wait('proof boot: previous')
        copy(fw/'FV/OVMF_VARS.fd', WORK/'vars')
    copy(WORK/'os', WORK/'os.before')
    if comprehensive:
        with vm('unarmed') as wait:
            wait('unarmed: '+str(system))
        assert_unchanged('os', 'data')
        # A second disk carrying a clone of the boot partition's GUID makes
        # the firmware identity ambiguous, even with a valid enrollment.
        arm(system)
        copy(WORK/'data', WORK/'data.clean')
        esp = json.loads(cmd('sfdisk', '--json', WORK/'usb'))['partitiontable']['partitions'][0]
        with (WORK/'data').open('ab') as out:
            out.truncate(8 * 1024**2)
        subprocess.run(['sfdisk', WORK/'data'], input=f"label: gpt\nsize=1MiB,uuid={esp['uuid']}\n",
                       text=True, check=True, stdout=subprocess.DEVNULL)
        copy(WORK/'data', WORK/'data.before')
        with vm('ambiguous-medium') as wait:
            wait('ambiguous installer boot partition')
        assert_unchanged('os', 'data')
        copy(WORK/'data.clean', WORK/'data')
        copy(WORK/'data', WORK/'data.before')
        cases = [('wrong-machine', {}, {'machine': str(uuid.uuid4())}, 'machine identity mismatch'),
                 ('replaced', {}, {'serial': 'REPLACED'}, 'one whole disk'),
                 ('missing', {'serial': ''}, {}, 'missing disk serial'),
                 ('ambiguous', {}, {'extra': SERIAL}, 'one whole disk'),
                 ('wrong-build', {'system': '/nix/store/missing'}, {}, 'selected build mismatch'),
                 ('self-target', {'serial': 'PROOF-USB'}, {}, 'installer or read-only target')]
        for tag, record, opts, reason in cases:
            arm(system, **record)
            with vm(tag, **opts) as wait:
                wait(reason)
            assert_unchanged('os', 'data')
        for tag, edits, reason in [
            ('corrupt-payload', ['unlink '+str(system)+'/init'], 'refused or interrupted:'),
            ('unwritable', ['mkdir /var/lib/one-shot', 'set_inode_field /var/lib/one-shot flags 0x80010'], 'Operation not permitted'),
        ]:
            copy(image, WORK/'usb')
            arm(system)
            damage_fixture(edits)
            with vm(tag) as wait:
                wait(reason)
            assert_unchanged('os', 'data')
        copy(image, WORK/'usb')
        arm(system)
        with vm('interrupt') as wait:
            wait('target write: previous partition table removed')
        copy(WORK/'os', WORK/'os.before')
        with vm('spent') as wait:
            wait('spent: explicit rearming required')
        assert_unchanged('os', 'data')
    arm(system)
    with vm('install-'+which) as wait:
        wait('handoff: installed disk', 900)
        wait('proof boot: '+name)
    # Reset firmware state so this also exercises a real USB-first retry.
    copy(fw/'FV/OVMF_VARS.fd', WORK/'vars')
    with vm('login-'+which, network=True) as wait:
        wait('handoff: installed disk')
        wait('proof boot: '+name)
        fmt = 'ext4' if comprehensive else 'btrfs'
        assert ssh('hostname; readlink -f /run/current-system; findmnt -no FSTYPE /; findmnt -no FSTYPE /boot').splitlines() == [name, str(system), fmt, 'vfat']
        ssh('test -x /run/current-system/sw/bin/startxfce4' if not comprehensive else 'true')
        ssh('touch ~/after-install && sync')
    copy(fw/'FV/OVMF_VARS.fd', WORK/'vars')
    with vm('reboot-'+which, network=True) as wait:
        wait('handoff: installed disk')
        wait('proof boot: '+name)
        ssh('test -f ~/after-install')
    assert_unchanged('data')
    print('PASS:', name, flush=True)


if __name__ == '__main__':
    cmd('ssh-keygen', '-q', '-t', 'ed25519', '-N', '', '-f', WORK/'operator')
    os.environ['PROOF_PUBLIC'] = (WORK/'operator.pub').read_text().strip()
    qemu, fw, mtools, e2fs = (build(a) for a in ('qemu', 'firmware', 'mtools', 'e2fsprogs'))
    previous = build('previous')/'nixos.img'
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    (WORK/'data').write_bytes(os.urandom(2**20))
    copy(WORK/'data', WORK/'data.before')
    prove('first', True)
    prove('second', False)
    shutil.rmtree(WORK)
