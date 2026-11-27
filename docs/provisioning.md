# Install a declared host from USB

The operator needs an x86-64 UEFI target whose firmware can boot the unsigned USB image, writable USB media, the machine’s DMI product UUID and the target whole disk’s exact `lsblk` serial. A missing or duplicate match stops the install. The USB and its enrollment record are trusted physical media.

1. Select the host and one of its existing normal users. Provide **only the public SSH key**. The host’s `install-layout.nix` sets `espMiB` and `rootFormat` (`ext4` or `btrfs`, using the remaining disk space). Ordinary `nixos-rebuild` uses the existing mount configuration.
2. From the repository root, build both outputs of the same provisioning expression. For example, with the public key exported as `OPERATOR_PUBLIC_KEY`:

   ```bash
   provision='(builtins.getFlake (toString ./.)).lib.provisionHost {
     hostName = "two-b"; admin = "spyro"; publicKey = builtins.getEnv "OPERATOR_PUBLIC_KEY";
   }'
   system=$(nix build --impure --no-link --print-out-paths --expr "($provision).system")
   nix build --impure --out-link installer --expr "($provision).media"
   ```

3. Write `installer/nixos.img` as a whole-disk image to the **USB stick**. Do not select the system disk. The image is unarmed until you add the enrollment record.
4. On the preparation machine, mount the USB’s first partition (EFI System Partition). With that mount point in `ESP`, arm a new attempt:

   ```bash
   python3 provisioning/arm.py --machine "$DMI_UUID" --serial "$DISK_SERIAL" \
     --system "$system" > "$ESP/one-shot.new" && mv "$ESP/one-shot.new" "$ESP/one-shot.json"
   ```

   Unmount/eject the USB cleanly. Boot it on the target. Installation replaces all partitions on the selected disk. The target needs no network until the operator logs in to the installed system with SSH.

5. After interruption, inspect the USB system journal (`one-shot-install.service`) or serial console before retrying. Booting the stick again does not restart a spent attempt. To retry, repeat step 4 on the **same media** to create a fresh attempt ID. Reimaging or restoring a snapshot of armed media discards its local attempt history.

## Verify without hardware

For `two-b`, the next ordinary deployment changes the hostname from `spyro-nv_plasma` to `two-b`. Run `bash provisioning/proof/host.sh` to verify its public flake configuration and directory/name validation. The migration preserves its existing mounts and SSH policy.

Run `python3 provisioning/proof/run.py` from the repository root on x86-64 Linux with `/dev/kvm`, Nix, `sfdisk`, and OpenSSH. The proof builds its fixtures and tooling, creates a temporary operator identity, and boots disposable UEFI guests. It keeps logs and disks on failure and removes them on success. Use a temporary directory with space for two installer images and sparse target disks.
