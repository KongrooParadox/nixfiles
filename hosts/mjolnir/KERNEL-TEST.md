# BC-250 kernel acceptance test

This is a disposable build and one-boot hardware test for the BC-250 kernel in
PR #19 of [bc250-nixos](https://github.com/KongrooParadox/bc250-nixos/pull/19).
The `mjolnir-kernel-test` configuration pins that checkout to
`c0c6182c5c555ed6a96e7891e704740c1f52b21f` and its kernel-build nixpkgs to
`d80303f81960ce9fb2a936d5346dc2d84b847b6f`. The host system retains the
normal host nixpkgs and legacy BC-250 module pins. The candidate uses the physical
display and omits the two LLM specialisations. It does not import the optional
port-testbench module or install its runtimes, so no port releases or caches are
needed. The normal `mjolnir` target retains its ports.
The test target is separate from `mjolnir`; it does not replace or activate the
gaming configuration. It boots to `multi-user.target` by default. Steam
does not auto-start and Sunshine is disabled on the test target. No boot-menu
kernel argument is needed for the first non-graphical boot.

## Build and inspect, without activating

From this repository on an x86_64-linux Nix builder with flakes enabled, in Bash:

```bash
set -eu
candidateFlake=.#nixosConfigurations.mjolnir-kernel-test
cfg=$candidateFlake.config
test "$(nix eval --json --no-update-lock-file "$candidateFlake.options" \
  --apply 'opts: !(opts ? protonPorts)')" = true
test "$(nix eval --raw "$cfg.boot.kernelPackages.kernel.drvPath")" = \
  /nix/store/c44cw1jkwc2xd4sczlm06icbd7qwj0k8-linux-bc250-7.3.8.drv
test "$(nix eval --raw --no-update-lock-file "$cfg.systemd.defaultUnit")" = multi-user.target
test "$(nix eval --json --no-update-lock-file "$cfg.jovian.steam.autoStart")" = false
test "$(nix eval --json --no-update-lock-file "$cfg.services.sunshine.enable")" = false
nix eval --json "$cfg.boot.kernelModules"
nix eval --json "$cfg.boot.kernelParams"
nix eval --json --no-update-lock-file "$cfg.boot.extraModulePackages" \
  --apply 'modules: let names = builtins.map (module: module.pname or module.name) modules; in assert builtins.elem "zfs" names; names'
nix build --no-update-lock-file "$cfg.system.build.toplevel"
```

The extra-module list must include OpenZFS for the candidate kernel and must not
include `bc250-amdgpu` or `nct6687d`. The candidate packages the module and tools
without enabling ZFS in the initrd, importing pools at boot, or changing XFS root.
The candidate kernel
provides in-tree AMDGPU and nct6687. The test also disables the legacy GPU patch
bundle, software core unlock, legacy GPU governor and SMU SRAM patch. The
candidate leaves CMOS/UMA as found and explicitly loads in-tree nct6687
without the legacy force option. Confirm storage and other required parameters
remain present. Compare with `/proc/cmdline` on the known-good boot if needed.

The build produces `./result`. Inspect the generated initrd and retain its
store path with the test record. Mjolnir's root filesystem is XFS on NVMe; verify
NVMe and XFS are present in the initrd or built into the exact kernel, and record
any firmware it includes or needs. For example, with the pinned nixpkgs' dracut
inspection tool:

```bash
nix shell github:NixOS/nixpkgs/d80303f81960ce9fb2a936d5346dc2d84b847b6f#dracut \
  -c lsinitrd ./result/initrd
```

Do not use `nixos-rebuild switch` or `nixos-rebuild test` for this check.

## One supervised boot on Mjolnir

Only the owner at the physical console should stage the entry, from Bash. Start on the
known-good gaming generation with a monitor, keyboard and working boot menu.
Keep this shell open through staging. Record the known-good system path,
generation and exact entry ID locally. Stop if the booted system, running
system and primary profile differ, a one-shot is already scheduled, or the
persistent default cannot be identified as the known-good entry.

```bash
set -eu
good=$(readlink -e /run/booted-system)
test "$good" = "$(readlink -e /run/current-system)"
test "$good" = "$(readlink -e /nix/var/nix/profiles/system)"
candidate=$(readlink -e ./result)
test "$candidate" != "$good"
sudo bootctl status --no-pager
sudo bootctl list --no-pager
sudo nix-env --profile /nix/var/nix/profiles/system --list-generations
```

A named profile alone does not protect the default: `nixos-rebuild boot`
can change the persistent selection. Stage the already inspected closure
under a fresh named profile. Regenerate entries using the **known-good**
generation's boot script. The pinned systemd-boot builder enumerates
`system-profiles` and uses the supplied generation for its default.

```bash
profile=/nix/var/nix/profiles/system-profiles/mjolnir-kernel-test
test ! -e "$profile" && test ! -L "$profile" || exit 1
sudo mkdir -p /nix/var/nix/profiles/system-profiles
sudo nix-env --profile "$profile" --set "$candidate"
sudo "$good/bin/switch-to-configuration" boot
test "$(readlink -e /nix/var/nix/profiles/system)" = "$good"
sudo bootctl list --no-pager
sudo bootctl status --no-pager
```

Match each entry's `options init=<system-store-path>/init` to the recorded
good and candidate paths. Inspect the entry files shown by `bootctl list`
if needed. Copy the **actual IDs** into the variables below. Titles can vary.
If either ID is ambiguous, stop before modifying EFI variables. At the local
console, restore or confirm the persistent default before setting the one-shot:

```bash
read -r -p 'Verified known-good entry ID: ' good_id
read -r -p 'Verified candidate entry ID: ' candidate_id
test -n "$good_id" && test -n "$candidate_id" && test "$candidate_id" != "$good_id" || exit 1
sudo bootctl set-default "$good_id"
sudo bootctl list --no-pager
```

Stop unless the known-good entry is marked as the persistent default. Then run:

```bash
sudo bootctl set-oneshot "$candidate_id"
sudo bootctl status --no-pager
sudo bootctl list --no-pager
```

Confirm the persistent default is good and only the one-shot points to the
candidate. If either is uncertain, clear the one-shot with
`sudo bootctl set-oneshot ""` and stop. Reboot once under supervision. On the candidate,
record the boot identity immediately and confirm the physical console works:

```bash
readlink -e /run/booted-system
uname -r
cat /proc/sys/kernel/random/boot_id
systemctl get-default
systemctl is-active sshd
lscpu -p=SOCKET,CORE | grep -v '^#' | sort -u | wc -l
lsmod | grep -w nct6687
findmnt /
lspci -nnk
```

Confirm the booted path matches the recorded candidate. Record the number of
distinct online physical cores; software unlock being off does not prove six
cores are active. If eight are active, confirm the SMU firmware provides the
matching patched metrics layout before relying on telemetry or applying
sustained load. If its provenance is unknown, record that and defer load tests.

Before starting a graphical session, leave the candidate up for at least 10
minutes. Check both the local TTY and a LAN SSH session, using the direct LAN IP,
throughout that window. If either fails, save the boot ID and check the kernel
and NetworkManager journals before adding graphical load. If the host locks up,
roll back at the console.

Only after that baseline passes, start a local graphical session manually (for
example, start Hyprland as the normal user from the physical TTY using
`start-hyprland`). Run `vulkaninfo --summary` and a brief `vkcube` on the BC-250.
Check the boot kernel log for resets or faults, then check KFD and ROCm enumeration:

```bash
journalctl -k -b --no-pager | grep -Ei 'amdgpu.*(reset|fault|timeout)|GPU reset|ring .*timeout' || true
test -e /dev/kfd && echo '/dev/kfd present'
rocminfo
```

Run a small compute workload already known to work on this BC-250 and record its
command and output. Keep Sunshine and the virtual display out of this test.

### OpenZFS external-module smoke test

After verifying the candidate is running, confirm that the module matches the
running kernel and loads. Record the output:

```bash
set -eu
kernel=$(uname -r)
vermagic=$(modinfo -F vermagic zfs)
test "${vermagic%% *}" = "$kernel"
printf '%s\n' "$vermagic"
sudo modprobe zfs
zfs version
```

For a data-path check, use a new file-backed pool, never a disk or an existing
pool. Run this on the test boot with at least 1 GiB free in `/var/tmp`. It
writes and reads a small file across a scoped export/import, then exports
the pool before removal. If a command fails, stop and leave the scratch file
in place until the pool is exported.

```bash
set -eu
scratch=$(mktemp -d /var/tmp/bc250-zfs.XXXXXXXX)
pool="bc250test_${scratch##*.}"
vdev="$scratch/vdev"
mnt="$scratch/mnt"
fallocate -l 512M "$vdev"
sudo zpool create -o cachefile=none -O mountpoint="$mnt" "$pool" "$vdev"
printf '%s\n' bc250-zfs-smoke | sudo tee "$mnt/probe" >/dev/null
sudo zpool export "$pool"
sudo zpool import -o cachefile=none -d "$scratch" "$pool"
test "$(sudo cat "$mnt/probe")" = bc250-zfs-smoke
sudo zpool status "$pool"
test "$(sudo zpool list -H -o health "$pool")" = ONLINE
sudo zpool export "$pool"
rm -- "$vdev"
if test -d "$mnt"; then rmdir -- "$mnt"; fi
rmdir -- "$scratch"
```

This checks module loading and data I/O, not booting from ZFS or migration.

## Prove rollback and record results

Check `bootctl status` and `bootctl list` at the console. Confirm the one-shot
was consumed and the known-good entry remains the persistent default. If the
candidate hangs, use the local menu to select the recorded good ID. After a
supervised restart, compare `readlink -e /run/booted-system` with the saved
known-good store path and confirm its kernel, root mount, physical graphics, and Vulkan smoke test still
work. Attach the evidence to [bc250-nixos issue #3](https://github.com/KongrooParadox/bc250-nixos/issues/3): candidate and rollback kernel releases, initrd store path and storage/firmware inspection, root mount, PCI binding, Vulkan result, kernel-log result, `/dev/kfd` and `rocminfo`, compute workload, OpenZFS vermagic and version, scratch-pool result, and any faults. Do not accept the hardware stage until both candidate and rollback results are recorded.
