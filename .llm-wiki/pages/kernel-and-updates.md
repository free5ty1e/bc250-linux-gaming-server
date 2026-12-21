---
updated: 2026-12-08
tags: [kernel, fedora, grubby, incident, recovery]
---
# Kernel management on this box (exotic-silicon caution)

## The 7.3.8 incident (2026-12-07)
A kernel update installed 2026-12-05 **never completed**: rpmdb did not know the
package, the module tree had 2,280 of 4,889 `.ko` files, and **amdgpu was
entirely absent**. A reboot (forced by a GPU wedge, [gpu-compute](gpu-compute.md)) activated
this half-installed kernel → no GPU driver → simpledrm + llvmpipe fallback
(low resolution, no GPU telemetry).

## Diagnosis pattern
- `uname -r` vs `rpm -q kernel` — is the running kernel known to rpm?
- `find /lib/modules/$(uname -r) -name '*.ko*' | wc -l` — compare with a good
  kernel (4,889 is normal here; ~2,280 = broken).
- `lsmod | grep amdgpu` empty + only `card0-Unknown-*` (simpledrm) in
  /sys/class/drm = driver missing, not misbehaving.
- `dmesg` shows "Previous system reset reason" from the PREVIOUS boot —
  "parity error" = SoC wedge ([gpu-compute](gpu-compute.md)).

## Recovery (verified sequence — guide §14)
1. `sudo grubby --set-default /boot/vmlinuz-<known-good>`; power off; **unplug
   AC ~30 s** (wedges persist through warm reboots); boot.
2. Verify `lsmod | grep amdgpu` + `vulkaninfo --summary`.
3. Remove the broken kernel: `grubby --remove-kernel=/boot/vmlinuz-<broken>`,
   `rm -rf /lib/modules/<broken>`, rm vmlinuz+initramfs, then
   `sudo dnf install kernel` to get a complete install when wanted.

## Hygiene rules
- After any kernel update on this box, verify amdgpu actually loads on the NEXT
  boot before relying on the machine (or before leaving it unattended).
- VRAM args must be present in /proc/cmdline (grubby phase in restore script).
- Kernel cmdline anchor: `ttm.pages_limit=4194304 ttm.page_pool_size=4194304
  amdgpu.gttsize=15360` ([hardware](hardware.md)).
