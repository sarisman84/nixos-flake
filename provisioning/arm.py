"""Produce an enrollment file for the installer ESP; never open a block device."""
import argparse
import json
import uuid

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--machine', required=True, type=uuid.UUID, help='enrolled DMI product UUID')
parser.add_argument('--serial', required=True, help='exact lsblk whole-disk SERIAL')
parser.add_argument('--system', required=True, help='selected provisioned system store path')
args = parser.parse_args()
if not args.serial.strip() or not args.system.startswith('/nix/store/') or args.machine.int in (0, 2**128-1):
    parser.error('expected a nonempty serial, system store path and unique machine UUID')
print(json.dumps(dict(attempt=str(uuid.uuid4()), machine=str(args.machine), serial=args.serial, system=args.system)))
