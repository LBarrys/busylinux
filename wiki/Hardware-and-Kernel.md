# Hardware and kernel

## The machine

```
CPU     AMD Ryzen 7 7800X3D (8 cores, one CCD, 96 MB L3)
GPU     Radeon RX 7900 GRE -> amdgpu (RDNA3)
Board   MSI MAG B650 TOMAHAWK WIFI
RAM     32 GB DDR5
LAN     Realtek RTL8125BG -> r8169
Audio   Realtek ALC4080 -> snd-usb-audio (it sits on USB, not HDA)
Disks   NVMe + SATA
Screen  1920x1080 at 165 Hz
```

## The kernel

`pkgs/linux-busylinux` builds kernel.org's stable series (7.4), with the
[BORE](https://github.com/firelzrd/bore-scheduler) patch, from `tinyconfig`,
the smallest configuration the kernel has, and merges
`files/busylinux.config` on top (and `files/vm.config` with `VM_SUPPORT=1`).
Then it runs `olddefconfig` and turns off every Ethernet vendor menu but
Realtek's.

It is built with Clang and LLVM's tools (`LLVM=1`), with ThinLTO
(`LTO_CLANG_THIN`), which optimises across source files, and for Zen 4
(`-march=znver4 -mtune=znver4` in `KCFLAGS`), so it may not boot on an older
CPU; the boot test gives QEMU's guest the host's CPU. It is
compiled for speed (`-O2`; `tinyconfig` asks for size) and packed with zstd,
which unpacks faster at boot than `tinyconfig`'s xz.

### What it has

- **Hardware**: the AMD CPU (`X86_AMD_PSTATE`, microcode, x2APIC), amdgpu with
  Display Core, NVMe, AHCI, xHCI, r8169, USB audio, evdev and HID.
- **Gaming**: `NTSYNC` (Wine's NT synchronisation primitives, much faster
  than esync and fsync), `JOYSTICK_XPAD` (Xbox-style pads such as the GameSir
  G7 SE), `INPUT_JOYDEV`, `INPUT_UINPUT` (Steam Input's virtual pads), 32-bit
  compatibility (`IA32_EMULATION`, 16-bit segments and `modify_ldt` for old
  Windows games).
- **ROCm**: `HSA_AMD` and `HSA_AMD_SVM` for `/dev/kfd`.
- **Memory**: MGLRU (`LRU_GEN`, on by default), zram with zstd. At boot `rcS`
  sets MGLRU's `min_ttl_ms` to 1000: the working set of the last second stays
  in memory, and when memory runs out the OOM killer ends a process instead
  of the system thrashing until it stops responding.
- **Scheduling**: [BORE](#bore) on top of the kernel's EEVDF, and sched_ext
  (`SCHED_CLASS_EXT`), so a scheduler written in BPF can replace the kernel's
  own; see [sched_ext](#sched_ext) below.
- **Containers**: user namespaces, cgroups v2 with BPF, overlayfs, FUSE, veth,
  bridges, NAT and the iptables compatibility Docker still uses.
- **Network**: nftables, conntrack, WireGuard. TCP uses BBR
  (`DEFAULT_BBR`), which paces by the bandwidth and delay it measures instead
  of backing off at every lost packet: faster on long or lossy paths, such as
  through WARP. Every interface gets the `fq` queue (`DEFAULT_FQ`) BBR paces
  with.
- **Security**:
  - Landlock, Yama (`ptrace` for root only, see [sysctls](Boot-and-Init.md#sysctls)), `dmesg` restricted to root
  - **lockdown in integrity mode** (`LOCK_DOWN_KERNEL_FORCE_INTEGRITY`): root
    cannot change the running kernel, so no unsigned modules or kexec, no
    `/dev/mem`, MSR writes, `iopl` or hibernation image. BPF may still read
    kernel memory, as sched_ext's schedulers do (that would be the
    confidentiality mode). `dmesg | grep locked` shows it.
  - all CPU mitigations, with retpolines, SRSO and straight-line speculation (`MITIGATION_SLS`)
  - stack protector strong, `FORTIFY_SOURCE`, hardened usercopy, `VMAP_STACK`
  - allocator hardening: random freelists (`SLAB_FREELIST_RANDOM`, `SLAB_FREELIST_HARDENED`), kmalloc caches partitioned by the allocated type (`KMALLOC_PARTITION_CACHES`, typed with Clang), a shuffled page allocator, memory zeroed on allocation and on freeing (`INIT_ON_ALLOC_DEFAULT_ON`, `INIT_ON_FREE_DEFAULT_ON`). Wiping freed memory costs a little speed; `init_on_free=0` on the kernel command line turns it off
  - **kCFI** (`CFI`, Clang's Control-Flow Integrity): every indirect call checks
    a hash of its target's type, stored before the function, against the type
    the caller expects. A memory bug that overwrites a function pointer can
    then only lead to a function of the same type, not to any code the
    attacker likes. It guards calls, not returns. For now it is **permissive**
    (`CFI_PERMISSIVE`): a mismatch is logged as `CFI failure at ...` with a
    warning, and the kernel goes on. `tools/doctor` reports any; the boot test
    fails on one. Once it has run clean on this machine for a while (amdgpu
    is the likeliest to trip it, and QEMU does not load it), take
    `CONFIG_CFI_PERMISSIVE=y` out of the fragment and a mismatch stops the
    kernel instead
  - checked linked lists (`LIST_HARDENED`), and registers cleared on return from each function (`ZERO_CALL_USED_REGS`)
  - a randomised kernel stack offset on every system call
  - `BUG_ON_DATA_CORRUPTION`, `SCHED_STACK_END_CHECK`
  - `DEFAULT_MMAP_MIN_ADDR=65536`
  - **modules must be signed** (`MODULE_SIG_FORCE`) with the key made for that build
- `MAGIC_SYSRQ`, limited to REISUB by sysctl.

### What it leaves out

Wi-Fi, Bluetooth, HDA audio (HDMI audio included), KVM, `vhost`, the
legacy VGA console, Intel and other non-AMD CPU support, every file system but
ext4, FAT and the virtual ones, the IPv6-in-IPv4 tunnel, `userfaultfd`, legacy PTYs,
`TIOCSTI`, line discipline autoloading, `SLUB_TINY`, and compressed initramfs
support (there is no initramfs).

### Guarded options

The build checks the result. A list of options that must be on (the ones
above and the basics: `EFI_STUB`, `DEVTMPFS_MOUNT`, `FHANDLE`, and so on)
fails the build with `config lost: ...` if a kernel update drops or renames
one. A list of options that must stay off fails it with
`config crept back: ...`. Changing the fragment never silently produces a
kernel without, say, NTSYNC.

### Changing it

Edit `pkgs/linux-busylinux/files/busylinux.config` (`CONFIG_FOO=y`, or
`# CONFIG_FOO is not set`), then `doas tools/update.sh linux-busylinux` and
reboot. To browse: build once with `-e MENUCONFIG=1 -it` in the container, and
copy what you choose back into the fragment. If you need an option the
"crept back" list forbids, take it off that list in `build` too.

Modules are installed under `/lib/modules/RELEASE` and signed during the
build. A module from anywhere else, such as an out-of-tree driver, will not load.

## BORE

BORE (Burst-Oriented Response Enhancer) changes how the kernel's own
scheduler, EEVDF, picks the next task: it also weighs how long each task has
recently run without sleeping. A task that runs in short bursts and then waits,
like a game's main thread, the compositor or a terminal, keeps its place
ahead of one that runs flat out, like a compiler. The desktop and games stay
responsive while something heavy runs. It is CachyOS's default scheduler.

The patch is `files/bore.patch`, unchanged from `patches/stable/` in the BORE
repository; its first lines say which file. Each kernel series needs the patch
made for it: when the weekly kernel bump moves to a new series, the build
stops at `patch` until `bore.patch` is replaced with the new series' file.

```sh
cat /proc/sys/kernel/sched_bore    # 1: on; echo 0 into it for plain EEVDF
```

A sched_ext scheduler, while it runs, replaces BORE as well as EEVDF.

## sched_ext

sched_ext lets a BPF program take over CPU scheduling from the kernel's own
scheduler (EEVDF) while the system runs, and hands it back when the program
exits or misbehaves. A watchdog kills a scheduler that stalls a task, so a
broken one cannot hang the machine.

It needs the kernel's types in BTF form (`DEBUG_INFO_BTF`). `pahole` makes
those from DWARF debug info during the build, so the kernel builds with debug
info, which takes longer and more memory. Only the compact BTF (a few MB)
stays in the kernel, and modules are still stripped.

The scheduler also records why it stops with `bpf_probe_read_kernel_str()`,
which the kernel only offers with `BPF_EVENTS`. That needs perf events (on
already) and uprobe events, so the kernel has tracepoints, uprobes and
tracefs. It has none of the tracers: no function tracer, no kprobes, no event
probes.

The kernel recipe also builds **`scx_simple`** from the kernel's own
`tools/sched_ext`, against this kernel's BTF, so it always matches it. It
keeps one queue for all CPUs, ordered by weighted run time (or first-in
first-out with `-f`): simple and fast where all cores share one L3 cache, as
on the 7800X3D. It is a C program, built with clang (for the BPF part) and the
in-tree libbpf and bpftool, and needs `libelf` and `zlib` at run time.

It needs the kernel's `BPF_EVENTS` (above). Two changes make it run since 7.3:
it is linked without `LLVM=1` (`ld.lld` would give it glibc's loader, and the
build checks it has musl's), and the `fentry` probe the headers add since 7.3 is
removed: `fentry` needs the function tracer's patchable function entries,
which this kernel leaves out, so the probe could not attach and stopped the
scheduler. `scx_simple` does not use what it measures.

`scx_flatcg`, from the same folder, is not built: in testing it left a task
unscheduled until the kernel's watchdog removed it. The larger
schedulers of the scx project (`scx_lavd`, `scx_rusty`, `scx_bpfland`) are
written in Rust and are not built here.

Running one is the `scx` service's job; see
[Boot and init](Boot-and-Init.md#a-sched_ext-scheduler). By hand:

```sh
doas scx_simple                    # runs until Ctrl+C, printing statistics
cat /sys/kernel/sched_ext/state    # enabled while it runs, else disabled
cat /sys/kernel/sched_ext/root/ops # simple
```

### perl and the OID registry

The kernel build needs `perl` (in `makedepends`): it generates the
OID registry that module signing uses and the poly1305 assembly. It is only
in the build root, never on the system.

## Kernel command line

Set in `/boot/EFI/BOOT/limine.conf`:

```
root=PARTLABEL=busylinux-root rootfstype=ext4 rootwait ro
```

The kernel mounts the root itself, read-only. `rcS` checks it and remounts it
read-write. Add options to the `cmdline:` lines; the file survives updates.
