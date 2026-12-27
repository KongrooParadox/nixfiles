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
does not auto-start, and both Sunshine and Moonshine are disabled on the test
target. No boot-menu kernel argument is needed for the first non-graphical boot.

## Build and inspect, without activating

From this repository on an x86_64-linux Nix builder with flakes enabled, in Bash:

```bash
set -eu
candidateFlake=.#nixosConfigurations.mjolnir-kernel-test
cfg=$candidateFlake.config
test "$(nix eval --json --no-update-lock-file "$candidateFlake.options" \
  --apply 'opts: !(opts ? protonPorts)')" = true
test "$(nix eval --raw --no-update-lock-file "$cfg.boot.kernelPackages.kernel.drvPath")" = \
  /nix/store/c44cw1jkwc2xd4sczlm06icbd7qwj0k8-linux-bc250-7.3.8.drv
test "$(nix eval --raw --no-update-lock-file "$cfg.systemd.defaultUnit")" = multi-user.target
test "$(nix eval --json --no-update-lock-file "$cfg.jovian.steam.autoStart")" = false
test "$(nix eval --json --no-update-lock-file "$cfg.services.sunshine.enable")" = false
test "$(nix eval --json --no-update-lock-file "$cfg.services.moonshine.enable")" = false
test "$(nix eval --json --no-update-lock-file "$cfg.systemd.services" \
  --apply 'services: !(services ? "moonshine@ops")')" = true
nix eval --json --no-update-lock-file "$cfg.boot.kernelModules"
nix eval --json --no-update-lock-file "$cfg.boot.kernelParams"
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
`sudo bootctl set-oneshot ""` and stop. Save the verified entry IDs before rebooting. They are needed for rollback.
Do not run this block unless both IDs and the default were verified above.

```bash
(
set -euo pipefail
umask 077
trap 'sudo bootctl set-oneshot "" || true; echo "STOP: failed to save pre-test records; verify one-shot cleared" >&2' ERR
mkdir -p "$HOME/bc250-pr19"
printf '%s\n' "$good" > "$HOME/bc250-pr19/good-system"
printf '%s\n' "$candidate" > "$HOME/bc250-pr19/candidate-system"
printf '%s\n' "$good_id" > "$HOME/bc250-pr19/good-entry"
printf '%s\n' "$candidate_id" > "$HOME/bc250-pr19/candidate-entry"
uname -r > "$HOME/bc250-pr19/good-kernel"
cat /proc/sys/kernel/random/boot_id > "$HOME/bc250-pr19/good-boot-id"
# Reset only the current-attempt marker; retain all previous boot log directories.
printf '%s\n' UNRECORDED > "$HOME/bc250-pr19/candidate-boot-id"
sync
trap - ERR
sudo systemctl reboot
)
```

## Hardware test: execute in this order

Each block is a complete Bash command sequence; copy the entire block.
Perform this at the physical console on Mjolnir as user `ops`. Have another
machine on the LAN available for the SSH checks. Mjolnir's configured LAN
address is `192.168.2.25`. SSH-only testing is **not** authorised by this
runbook: an independently tested recovery mechanism is required for that.

A failed command, nonzero exit, unexpected reboot, missing expected output,
or loss of SSH/TTY means **STOP**, preserve the logs and go directly to
[rollback](#rollback-always-required). Do not continue to a later test or
change kernel options to make a test pass. A blocked check is not a pass.

### 1. Verify candidate identity and collect baseline

On Mjolnir, log in as `ops` on the physical TTY. For a previously staged
candidate, the named profile and primary system profile must still exist.
The primary profile must still represent the known-good default. The block
below can also recover the record when you already booted the named candidate
using an earlier revision of this runbook. It checks the bootloader's default
entry against the primary profile and never guesses an entry ID.

```bash
bash <<'BASH'
set -euo pipefail
d="$HOME/bc250-pr19"
mkdir -p "$d"
boot=$(cat /proc/sys/kernel/random/boot_id)
logs="$d/$boot"
mkdir -p "$logs"
exec > >(tee -a "$logs/baseline.log") 2>&1
trap 'echo "FAIL baseline — stop and roll back"' ERR
test "$(hostname -s)" = mjolnir
test -d /sys/firmware/efi/efivars
sudo test ! -e /sys/firmware/efi/efivars/LoaderEntryOneShot-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
profile=/nix/var/nix/profiles/system-profiles/mjolnir-kernel-test
live_candidate=$(readlink -e "$profile")
live_good=$(readlink -e /nix/var/nix/profiles/system)
test "$live_candidate" != "$live_good"
test "$(readlink -e /run/booted-system)" = "$live_candidate"
sudo bootctl list --json=short > "$logs/boot-entries.json"
parse_default() {
    local filter='[.[] | select(.isDefault == true and ((.options // "") | split(" ") | index("init=" + $init) != null)) | .id] | if length == 1 then .[0] else error("no unique known-good default") end'
    if command -v jq >/dev/null; then
        jq -er --arg init "$live_good/init" "$filter" "$logs/boot-entries.json"
    else
        nix shell github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6#jq \
          -c jq -er --arg init "$live_good/init" "$filter" "$logs/boot-entries.json"
    fi
}
entry=$(parse_default)
test -n "$entry"
if [ ! -e "$d/good-system" ] && [ ! -e "$d/candidate-system" ] && [ ! -e "$d/good-entry" ]; then
    good_kernel=$(find -L "$live_good/kernel-modules/lib/modules/" -mindepth 1 -maxdepth 1 -type d -printf '%f\n')
    test -n "$good_kernel"
    test "$(printf '%s\n' "$good_kernel" | wc -l)" = 1
    printf '%s\n' "$live_good" > "$d/good-system"
    printf '%s\n' "$live_candidate" > "$d/candidate-system"
    printf '%s\n' "$entry" > "$d/good-entry"
    printf '%s\n' "$good_kernel" > "$d/good-kernel"
    printf '%s\n' UNRECORDED > "$d/good-boot-id"
    echo "Recovered profiles/default; pre-test boot ID was not recorded."
fi
test "$entry" = "$(cat "$d/good-entry")"
test -s "$d/good-system"
test -s "$d/candidate-system"
test -s "$d/good-entry"
test -s "$d/good-boot-id"
test "$boot" != "$(cat "$d/good-boot-id")"
candidate=$(cat "$d/candidate-system")
good=$(cat "$d/good-system")
test "$candidate" != "$good"
test "$(readlink -e /run/booted-system)" = "$candidate"
test "$(readlink -e /run/current-system)" = "$candidate"
test "$(readlink -e /nix/var/nix/profiles/system)" = "$good"
test "$(readlink -e /nix/var/nix/profiles/system-profiles/mjolnir-kernel-test)" = "$candidate"
# Save this exact boot only after verifying the booted and active closure.
if test -s "$d/candidate-boot-id"; then
    previous=$(cat "$d/candidate-boot-id")
    if [ "$previous" != UNRECORDED ] && [ "$previous" != "$boot" ]; then
        echo "FAIL: candidate rebooted unexpectedly; do not overwrite boot identity"
        exit 1
    fi
fi
printf '%s\n' "$boot" > "$d/candidate-boot-id"
uname -r | tee "$logs/kernel"
case "$(uname -r)" in
  7.3.8|7.3.8-*) ;;
  *) echo "FAIL: not the 7.3.8 candidate"; exit 1 ;;
esac
test "$(systemctl get-default)" = multi-user.target
systemctl is-active sshd
case "$(systemctl show --property=ActiveState --value moonshine@ops.service)" in
  inactive) ;;
  *) echo "FAIL: Moonshine is not inactive"; exit 1 ;;
esac
test "$(findmnt -n -o FSTYPE /)" = xfs
findmnt /
test -d "/run/booted-system/kernel-modules/lib/modules/$(uname -r)"
test -d /sys/module/nct6687
test "$(basename "$(readlink -e /sys/bus/pci/devices/0000:01:00.0/driver)")" = amdgpu
test -c /dev/kfd
lspci -nnk
ls -l /dev/kfd /dev/dri/
cores=$(lscpu -p=SOCKET,CORE | grep -v '^#' | sort -u | wc -l)
printf '%s\n' "$cores" | tee "$logs/physical-cores"
sudo journalctl -k -b --no-pager > "$logs/kernel-initial.log"
sudo bootctl list --no-pager
sudo bootctl status --no-pager
printf 'PASS baseline; boot ID %s; logs %s\n' "$boot" "$logs"
BASH
```

Expected: `PASS baseline`; kernel starts with `7.3.8`; root is XFS; AMDGPU
is bound, nct6687 is loaded, `sshd` is active and Moonshine is inactive. The
block verifies the known-good default and absence of a one-shot entry. A 7.2
boot is a failure to boot the candidate, not a pass.

### 2. Ten-minute idle stability test (from a second LAN computer)

Run the following on the other computer, not on Mjolnir. Use an SSH key that
already works for `ops@192.168.2.25`; do not disable SSH host-key checking.
This checks the same candidate boot 21 times, spanning at least 10 minutes.

```bash
bash <<'BASH'
set -euo pipefail
host=ops@192.168.2.25
probe() {
    timeout 15s ssh -o BatchMode=yes -o ConnectTimeout=5 \
      -o ServerAliveInterval=3 -o ServerAliveCountMax=2 "$host" '
        set -eu
        test "$(readlink -e /run/booted-system)" = "$(cat "$HOME/bc250-pr19/candidate-system")"
        test "$(systemctl get-default)" = multi-user.target
        systemctl is-active --quiet sshd
        test "$(systemctl show --property=ActiveState --value moonshine@ops.service)" = inactive
        cat /proc/sys/kernel/random/boot_id
      '
}
boot=$(probe)
test -n "$boot"
for i in $(seq 0 20); do
    current=$(probe)
    test "$current" = "$boot" || { echo "FAIL: boot ID changed"; exit 1; }
    printf '%s check %02d/21 %s\n' "$(date -Is)" "$((i+1))" "$current"
    if [ "$i" -lt 20 ]; then sleep 30; fi
done
echo "PASS 10-minute SSH stability"
BASH
```

On Mjolnir's physical TTY, press Enter at the shell prompt at the beginning
and end of the 10-minute test; a new prompt must appear immediately both times. Then, on Mjolnir:

```bash
bash <<'BASH'
set -euo pipefail
logs="$HOME/bc250-pr19/$(cat /proc/sys/kernel/random/boot_id)"
test -f "$logs/baseline.log"
sudo journalctl -k -b --no-pager > "$logs/kernel-idle.log"
sudo journalctl -u NetworkManager -b --no-pager > "$logs/network-idle.log"
if grep -Ei 'amdgpu.*(reset|fault|timeout)|GPU reset|ring .*timeout|BUG:|kernel panic|watchdog:.*lockup|Oops:' "$logs/kernel-idle.log"; then
    echo "FAIL: kernel fault/reset/timeout"; exit 1
fi
echo "PASS idle kernel journal"
BASH
```

Expected: both PASS messages, no automatic reboot or lost connection.
If connection drops, do not retry by booting another candidate. At the local
console save the logs and roll back.

### 3. OpenZFS module and disposable pool

This tests the external module and real data I/O; it does not migrate root,
touch any existing pool, or add ZFS to the initrd. Copy the block on Mjolnir
after the idle checks pass. It requires at least 1 GiB free in /var/tmp.
If any command fails, do not delete the scratch file; the failure output
identifies its directory and pool. The rollback block exports that specific
pool if it is still imported.

```bash
bash <<'BASH'
set -euo pipefail
d="$HOME/bc250-pr19"
test "$(readlink -e /run/booted-system)" = "$(cat "$d/candidate-system")"
logs="$d/$(cat /proc/sys/kernel/random/boot_id)"
exec > >(tee -a "$logs/zfs.log") 2>&1
trap 'echo "FAIL OpenZFS — leave scratch file in place, then roll back"' ERR
kernel=$(uname -r)
vermagic=$(modinfo -F vermagic zfs)
test "${vermagic%% *}" = "$kernel"
printf '%s\n' "$vermagic"
sudo modprobe zfs
zfs version
test "$(df -Pk /var/tmp | awk 'NR==2 {print $4}')" -ge 1048576
scratch=$(mktemp -d /var/tmp/bc250-zfs.XXXXXXXX)
pool="bc250test_${scratch##*.}"
vdev="$scratch/vdev"
mnt="$scratch/mnt"
printf 'Scratch directory: %s\nPool: %s\n' "$scratch" "$pool"
printf '%s\n' "$pool" > "$logs/zfs-pool"
printf '%s\n' "$scratch" > "$logs/zfs-scratch"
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
echo "PASS OpenZFS"
BASH
```

Expected: matching vermagic, ZFS module and userspace version printed, pool
ONLINE, exact file content read after export/import, and `PASS OpenZFS`.

### 4. GPU load safety gate

The candidate deliberately does not apply the legacy software core unlock or
SMU SRAM patch. An eight-core warm boot can still occur, and MastaG assumes a
matching SMU metrics layout on eight-core hardware. Reading misleading
telemetry or loading the GPU before proving the firmware layout is unsafe.
Do not perform either graphical or compute workloads if eight cores remain.

```bash
bash <<'BASH'
set -euo pipefail
logs="$HOME/bc250-pr19/$(cat /proc/sys/kernel/random/boot_id)"
test "$(cat "$logs/physical-cores")" = 6 || {
  echo "BLOCKED: expected six physical cores. Do not run graphics or compute; roll back."
  exit 1
}
for hw in /sys/class/hwmon/hwmon*; do
    [ -r "$hw/name" ] || continue
    printf '%s: ' "$hw"
    cat "$hw/name"
    for f in "$hw"/temp*_input "$hw"/fan*_input; do
        [ -r "$f" ] || continue
        printf '%s: ' "$f"
        cat "$f"
    done
done | tee "$logs/hwmon.log"
temps=0
for f in /sys/bus/pci/devices/0000:01:00.0/hwmon/hwmon*/temp*_input; do
    [ -r "$f" ] || continue
    temp=$(cat "$f")
    [[ "$temp" =~ ^[0-9]+$ ]] && [ "$temp" -gt 0 ] && [ "$temp" -lt 80000 ] || {
        echo "BLOCKED: GPU temperature missing/invalid or >= 80C: $f ($temp)"
        exit 1
    }
    temps=$((temps+1))
done
test "$temps" -gt 0
echo "PASS six-core and GPU temperature checks; visually verify fans are spinning."
BASH
```

The block requires at least one GPU temperature and all reported GPU
temperatures to be positive and below 80°C. Look at the fans to confirm they are spinning. If the command fails or cooling is uncertain,
mark GPU checks BLOCKED and go to rollback. Do not flash firmware, change
CMOS, enable unlocks or reapply SMU patches during this run.

### 5. Physical graphics / Vulkan smoke test

From the physical TTY as `ops`, not root, run:

```bash
start-hyprland
```

Expected: a visible functioning Wayland desktop. Open a terminal using
Alt+R, type `kitty` and press Enter. Run the entire block in that terminal:

```bash
bash <<'BASH'
set -euo pipefail
d="$HOME/bc250-pr19"
test "$(readlink -e /run/booted-system)" = "$(cat "$d/candidate-system")"
logs="$d/$(cat /proc/sys/kernel/random/boot_id)"
test "$(cat "$logs/physical-cores")" = 6
test -n "${WAYLAND_DISPLAY:-}"
exec > >(tee -a "$logs/vulkan.log") 2>&1
timeout 30s vulkaninfo --summary | tee "$logs/vulkan-summary.log"
gpu=$(awk '/^[[:space:]]*GPU[0-9]+:/ {g=$1; sub(/^GPU/,"",g); sub(/:$/,"",g)} /vendorID[[:space:]]*=[[:space:]]*0x1002/ {print g}' "$logs/vulkan-summary.log")
[[ "$gpu" =~ ^[0-9]+$ ]] || { echo "FAIL: expected one AMD Vulkan device"; exit 1; }
timeout 30s vkcube --wsi wayland --gpu_number "$gpu" --c 300
sudo journalctl -k -b --no-pager > "$logs/kernel-vulkan.log"
if grep -Ei 'amdgpu.*(reset|fault|timeout)|GPU reset|ring .*timeout|BUG:|kernel panic|watchdog:.*lockup|Oops:' "$logs/kernel-vulkan.log"; then
  echo "FAIL: kernel fault/reset/timeout"; exit 1
fi
echo "PASS Vulkan command checks"
BASH
```

Expected: a rotating cube appears on the physical monitor, exits after
300 frames, and `PASS Vulkan command checks` is printed. A black window,
visible corruption or timeout is a failure even if the command exits 0.
Do not use Sunshine, Moonshine, Steam, Moonlight, Nightjar, or a virtual display
for this test.

### 6. KFD/ROCm GPU compute

Run on the same candidate as the normal user, after Vulkan passes. The
following executes a real tiny HIP kernel, not just device enumeration.
It uses the same locked host nixpkgs revision as the test target at the time
of writing. No ROCm device spoofing or architecture override is applied.
Compiler setup may require a substantial download; if the tool cannot build,
record the compute check as BLOCKED, not as a KFD pass. This workload is a
new smoke test, not a previously hardware-validated binary.

```bash
bash <<'BASH'
set -euo pipefail
d="$HOME/bc250-pr19"
test "$(readlink -e /run/booted-system)" = "$(cat "$d/candidate-system")"
logs="$d/$(cat /proc/sys/kernel/random/boot_id)"
test "$(cat "$logs/physical-cores")" = 6
exec > >(tee -a "$logs/compute.log") 2>&1
unset HSA_OVERRIDE_GFX_VERSION HIP_VISIBLE_DEVICES ROCR_VISIBLE_DEVICES CUDA_VISIBLE_DEVICES
test -c /dev/kfd && test -r /dev/kfd && test -w /dev/kfd
timeout 30s rocminfo | tee "$logs/rocminfo.log"
grep -E 'Name:[[:space:]]+gfx1013([[:space:]]|$)' "$logs/rocminfo.log"
cat > "$logs/hip-smoke.cpp" <<'CPP'
#include <hip/hip_runtime.h>
#include <cstdio>
#include <cstring>
#define CHECK(call) do { auto e = (call); if (e != hipSuccess) { \
  std::fprintf(stderr, "%s: %s\n", #call, hipGetErrorString(e)); return 1; } } while (0)
__global__ void probe(int *p) { p[0] = p[0] * 2 + 1; }
int main() {
    int count = 0, device = -1;
    CHECK(hipGetDeviceCount(&count));
    for (int i = 0; i < count; ++i) {
        hipDeviceProp_t p{};
        CHECK(hipGetDeviceProperties(&p, i));
        if (std::strncmp(p.gcnArchName, "gfx1013", 7) == 0) { device = i; break; }
    }
    if (device < 0) { std::fputs("No native gfx1013 HIP device\n", stderr); return 1; }
    CHECK(hipSetDevice(device));
    int x = 20;
    int *p = nullptr;
    CHECK(hipMalloc(reinterpret_cast<void **>(&p), sizeof(x)));
    CHECK(hipMemcpy(p, &x, sizeof(x), hipMemcpyHostToDevice));
    hipLaunchKernelGGL(probe, dim3(1), dim3(1), 0, 0, p);
    CHECK(hipGetLastError());
    CHECK(hipDeviceSynchronize());
    CHECK(hipMemcpy(&x, p, sizeof(x), hipMemcpyDeviceToHost));
    CHECK(hipFree(p));
    if (x != 41) { std::fprintf(stderr, "Unexpected answer %d\n", x); return 1; }
    std::puts("PASS HIP: GPU returned 41");
}
CPP
nix develop --impure --expr 'let pkgs = import (builtins.getFlake "github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6").outPath {}; in pkgs.mkShell { packages = [ pkgs.rocmPackages.clr ]; }' -c hipcc \
    -x hip --offload-arch=gfx1013 -O2 "$logs/hip-smoke.cpp" \
    -o "$logs/hip-smoke"
timeout 30s "$logs/hip-smoke"
sudo journalctl -k -b --no-pager > "$logs/kernel-compute.log"
if grep -Ei 'amdgpu.*(reset|fault|timeout)|GPU reset|ring .*timeout|BUG:|kernel panic|watchdog:.*lockup|Oops:' "$logs/kernel-compute.log"; then
    echo "FAIL: kernel fault/reset/timeout"; exit 1
fi
echo "PASS compute"
BASH
```

Expected: native gfx1013 GPU agent, `PASS HIP: GPU returned 41`,
`PASS compute` and no kernel faults. If enumeration only succeeds but the
GPU computation fails, #3 has not passed its KFD acceptance gate.

## Rollback (always required)

Perform this whether a test succeeds, fails or is blocked. First check which
system is actually running, even if the candidate disappeared before the
baseline checks could finish. Run from Mjolnir's physical TTY/terminal:

```bash
bash <<'BASH'
set -Eeuo pipefail
d="$HOME/bc250-pr19"
boot=$(cat /proc/sys/kernel/random/boot_id)
logs="$d/$boot"
mkdir -p "$logs"
trap 'echo "BLOCKED automatic rollback: follow the boot-menu fallback below." >&2' ERR
sudo -v
primary=$(readlink -e /nix/var/nix/profiles/system)
booted=$(readlink -e /run/booted-system)
test -n "$primary"
test -n "$booted"
# If pre-reboot records are missing, do not change any boot selection.
# The boot-menu fallback below checks the actual known-good entry.
test -s "$d/good-system"
test "$primary" = "$(cat "$d/good-system")"
test -s "$d/good-entry"
# Record the candidate boot if the baseline did not get that far and the
# verified candidate is still running. This is best effort, not a rollback gate.
# Never call a known-good current journal the candidate's final journal.
if test -s "$d/candidate-system" && [ "$booted" != "$primary" ] &&
   [ "$booted" = "$(cat "$d/candidate-system")" ]; then
    previous=$(cat "$d/candidate-boot-id" 2>/dev/null || printf UNRECORDED)
    case "$previous" in
        UNRECORDED|"$boot")
            printf '%s\n' "$boot" > "$d/candidate-boot-id" ||
                echo "WARN: candidate boot ID could not be recorded" ;;
        *)
            echo "WARN: candidate boot identity changed unexpectedly"
            printf '%s\n' AMBIGUOUS > "$d/candidate-boot-id" ||
                echo "WARN: candidate boot ID could not be marked ambiguous" ;;
    esac
fi
# Recover any persistent candidate journal only AFTER verifying rollback below.
# Do not postpone recovery of the known-good system to collect logs.
# Export ONLY the disposable pool if the smoke test left it imported.
if test -s "$logs/zfs-pool"; then
    pool=$(cat "$logs/zfs-pool")
    [[ "$pool" =~ ^bc250test_[A-Za-z0-9]+$ ]]
    if sudo zpool list -H -o name "$pool" >/dev/null 2>&1; then
        if ! timeout 30s sudo zpool export "$pool"; then
            echo "FAIL: disposable pool export failed; preserve scratch file, do not force export."
            printf '%s\n' "$pool" > "$logs/zfs-export-failed"
        fi
    fi
fi
# A failed scratch-pool export is not a reason to keep running a bad kernel.
# Verify the saved entry still points to the good closure BEFORE changing EFI.
entry=$(cat "$d/good-entry")
boot_json="$logs/rollback-entries.json"
run_jq() {
    if command -v jq >/dev/null; then
        jq "$@"
    else
        nix shell github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6#jq -c jq "$@"
    fi
}
sudo bootctl list --json=short > "$boot_json"
run_jq -e --arg id "$entry" --arg init "$primary/init" \
    '[.[] | select(.id == $id and ((.options // "") | split(" ") | index("init=" + $init) != null))] | length == 1' \
    "$boot_json" >/dev/null
sudo bootctl set-oneshot ""
sudo bootctl set-default "$entry"
sudo bootctl list --no-pager
sudo bootctl status --no-pager
sudo bootctl list --json=short > "$boot_json"
run_jq -e --arg id "$entry" --arg init "$primary/init" \
    '[.[] | select(.isDefault == true and .id == $id and ((.options // "") | split(" ") | index("init=" + $init) != null))] | length == 1' \
    "$boot_json" >/dev/null
sudo test ! -e /sys/firmware/efi/efivars/LoaderEntryOneShot-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
sync
if [ "$booted" = "$primary" ] && [ "$(readlink -e /run/current-system)" = "$primary" ]; then
    echo "PASS already booted known-good; skip reboot and perform post-rollback validation."
else
    echo "PASS known-good rollback entry; run sudo systemctl reboot."
fi
BASH
```

Only after the preceding block prints `PASS known-good rollback entry`, run:

```bash
sudo systemctl reboot
```

If the block prints `PASS already booted known-good`, do **not** reboot again.
The candidate failed to remain booted; proceed to post-rollback validation.

### Boot-menu fallback (including a responsive shell)

Use this if the rollback block exits without either PASS message, not just
when the machine hangs. Never retry the candidate.

1. If the shell responds, display these records before rebooting:

```bash
cat "$HOME/bc250-pr19/good-system" "$HOME/bc250-pr19/good-entry" 2>/dev/null
readlink -e /run/booted-system
readlink -e /run/current-system
readlink -e /nix/var/nix/profiles/system
sudo bootctl list --no-pager
sudo bootctl status --no-pager
```

2. Identify the known-good entry by the saved entry ID and the matching
   `init=<known-good-store-path>/init` (the primary profile verified before
   staging). If the saved records are absent, use the primary profile path
   only if the operator can verify it is the previously working generation
   and match exactly one entry. Do not guess an ID or change the default
   if that verification fails. Ask the owner to identify the known-good
   entry before rebooting. If the booted/current/primary system paths already
   match the independently verified known-good default and no one-shot is
   pending, skip the reboot and validate that system instead.
3. If still on the candidate and the known-good entry is identified, use
   `sudo systemctl reboot` from the responsive console. Hold Space during
   startup to show the systemd-boot menu and select that verified entry.
   A failed disposable-pool export means ZFS FAIL; keep its scratch file
   and never delete or use force-export commands as part of recovery.
4. If the shell is completely hung or the graceful reboot does not finish,
   use the physical power/reset button as a last resort, then select the
   verified known-good entry from the menu. If the entry cannot be
   identified, stop and contact the owner. A hard reset means candidate
   validation FAIL.

After menu recovery, the default and next-boot selections still need to be
checked. Run the rollback block again once on the known-good system if its
saved records are present; it should now print `PASS already booted known-good`.
If the records were lost, keep the verified entry selected in the boot menu
and have the owner restore the known-good default before another test.
Do not mark rollback PASS without validating the persistent default.

After the good system boots, open a terminal on Mjolnir as `ops`:

```bash
bash <<'BASH'
set -euo pipefail
d="$HOME/bc250-pr19"
test "$(readlink -e /run/booted-system)" = "$(cat "$d/good-system")"
test "$(readlink -e /run/current-system)" = "$(cat "$d/good-system")"
test "$(uname -r)" = "$(cat "$d/good-kernel")"
test "$(findmnt -n -o FSTYPE /)" = xfs
systemctl is-active sshd
sudo bootctl status --no-pager
findmnt /
uname -r
vulkaninfo --summary || nix shell github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6#vulkan-tools -c vulkaninfo --summary
echo "PASS rollback commands"
BASH
```

From the other LAN computer:

```bash
ssh -o BatchMode=yes -o ConnectTimeout=5 ops@192.168.2.25 \
  'test "$(readlink -e /run/booted-system)" = "$(cat "$HOME/bc250-pr19/good-system")" && uname -r && echo "PASS rollback SSH"'
```

Confirm the normal gaming display/session has returned and Vulkan lists an
AMD device, not just llvmpipe. If any rollback check fails, stop; don't
activate or rebuild another generation.

## Evidence for issue #3

On the restored system, **after the rollback checks above pass**, recover
the candidate's persisted journal. Mjolnir requests persistent journaling,
but an early boot failure or hard hang can occur before disk flush. Never
use relative boot selection (`-1` may refer to the wrong boot). An absent,
ambiguous or empty candidate journal is missing evidence, not a pass.

```bash
bash <<'BASH'
set -euo pipefail
umask 077
d="$HOME/bc250-pr19"
good=$(cat "$d/good-system")
test "$(readlink -e /run/booted-system)" = "$good"
test "$(readlink -e /run/current-system)" = "$good"
test "$(uname -r)" = "$(cat "$d/good-kernel")"
current=$(cat /proc/sys/kernel/random/boot_id)
recovered=$(mktemp -d "$d/recovery-$current.XXXXXXXX")
status="$recovered/journal-status.txt"
if ! timeout 20s sudo journalctl --list-boots --no-pager > "$recovered/boots.log"; then
    printf '%s\n' "UNAVAILABLE: failed to list journal boots" | tee "$status"
    exit 0
fi
candidate_boot=$(cat "$d/candidate-boot-id" 2>/dev/null || printf UNRECORDED)
good_boot=$(cat "$d/good-boot-id" 2>/dev/null || printf UNRECORDED)
if ! [[ "$candidate_boot" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ||
   [ "${candidate_boot,,}" = "${current,,}" ] || [ "${candidate_boot,,}" = "${good_boot,,}" ]; then
    printf '%s\n' "UNAVAILABLE: no unambiguous verified candidate boot ID" | tee "$status"
    exit 0
fi
# journalctl --list-boots prints IDs without dashes.
id=${candidate_boot//-/}
id=${id,,}
if ! awk -v id="$id" '$2 == id {n++} END {exit n != 1}' "$recovered/boots.log"; then
    printf '%s\n' "UNAVAILABLE: candidate boot ID not uniquely present in persisted journal" | tee "$status"
    exit 0
fi
printf 'Verified candidate boot: %s\n' "$candidate_boot" > "$status"
if timeout 30s sudo journalctl -k --boot="$id" --output=short-monotonic --no-pager > "$recovered/kernel-candidate.log" &&
   grep -Eq '^\[[[:space:]]*[0-9]' "$recovered/kernel-candidate.log"; then
    echo "RECOVERED: candidate kernel journal" | tee -a "$status"
else
    echo "UNAVAILABLE or PARTIAL: candidate kernel journal" | tee -a "$status"
fi
if timeout 30s sudo journalctl --boot="$id" -u NetworkManager -u sshd --output=short-monotonic --no-pager > "$recovered/services-candidate.log" &&
   grep -Eq '^\[[[:space:]]*[0-9]' "$recovered/services-candidate.log"; then
    echo "RECOVERED: candidate NetworkManager/sshd journal" | tee -a "$status"
else
    echo "UNAVAILABLE or PARTIAL: candidate service journal" | tee -a "$status"
fi
printf 'Candidate evidence: %s\n' "$recovered"
BASH
```

This recovery step is read-only with respect to the system and does not
change the already verified rollback result. Any partially collected
files remain local for diagnosis. Review the status and list all evidence:

```bash
find "$HOME/bc250-pr19" -maxdepth 2 -type f -print | sort
```

Report the baseline, idle, ZFS, Vulkan, HIP and rollback results separately
as PASS, FAIL or BLOCKED on [bc250-nixos issue #3](https://github.com/KongrooParadox/bc250-nixos/issues/3).
Include the relevant log files after reviewing them for private details.
Keep the exact candidate and rollback kernel versions, initrd inspection,
boot IDs, PCI binding, core count and failure messages. Do not accept the
hardware stage until all of these gates pass. Do not merge PR #19 based
solely on the kernel CI build.
