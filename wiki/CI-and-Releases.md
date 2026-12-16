# CI and releases

Everything runs on GitHub Actions. There are two workflows.

## CI (`.github/workflows/ci.yml`)

On pushes to `main`, pull requests, and by hand.

### lint

- **shellcheck** at warning level on `tools/*`, the tests, the CI scripts, every
  recipe's `build`, and the shell scripts in `busylinux-init`.
- **nftables**: `nft -c -f` checks the ruleset parses.
- **Kernel signature**: runs `.github/kernel-bump.sh`, which checks that the
  newest stable kernel is signed correctly (and would move the recipe to it).

### build

1. **Package cache**: Actions' cache of `cache/`, keyed by the Dockerfile,
   `tools/*.sh` and `pkgs/`, restoring the newest earlier one. `build.sh`
   rebuilds only recipes whose stamp changed.
2. **Prebuilt kernel**: the Actions cache does not cross branches, and the
   kernel is the slow part, so compiled kernels are also kept as assets of a
   release named `kernel-cache`. Each is keyed by a hash of exactly what makes
   the kernel: the Dockerfile's `FROM` and `RUN` lines, `lib.sh`, the recipe's
   files by content, and `VM_SUPPORT=1`. Moving files around does not
   recompile it.
3. **Build** in the container, with `VM_SUPPORT=1` for QEMU. A prebuilt kernel
   is signed again with this run's key (`apk adbsign`) and verified.
4. **Save the kernel** to `kernel-cache` when it was compiled, keeping the
   five newest. Not from forks: they have no write token.
5. **Boot test** (`tests/boot-test.sh`).
6. The **console log** is kept as an artifact, also on failure.

### The boot test

It installs `out/rootfs.tar.gz` with the real `install.sh` onto a 4 GB disk
image, boots it in QEMU with OVMF (UEFI) and Limine on the serial entry, logs
in on the serial console, and runs checks, each a shell command that must
succeed:

- the root found by partition name and checked by `fsck`
- the firewall's input and forward policies are `drop`; DHCP gets a lease
- the services run
- the ESP, cgroup2, `/dev/fd`, `/tmp` mounts
- `/dev/ntsync` and `/dev/uinput` modes
- sysctls: SysRq, `max_map_count`, io_uring off, `mmap_min_addr`
- no GMP or Readline; syslog works
- zram swap; the tty logins' realtime and file limits
- mimalloc in services and the shell
- IPv6 privacy; Landlock and MGLRU are on, with `min_ttl_ms` 1000
- BORE is on; TCP uses BBR, with `fq` as the default queue
- sched_ext: off at boot; `scx_simple` starts through the `scx` service and stops again
- the packages are pinned
- **fail closed**: flushing the ruleset keeps DHCP down; reloading brings it back
- DHCP ignores bridges
- libudev-zero is this repository's; mdevd runs; a hotplugged USB sound card gets
  its module and node
- `update.sh` rebuilds two recipes in its build root, leaves no build tools,
  and reports the `.apk-new` it caused; `doctor` warns about it and nothing else
- the desktop packages install with every library found, and dwl starts headless
  and quits cleanly
- `claude-box` confines a user to its directory, and with `-i` installs into its own system
- the kernel is locked down; apk's hook kept snapshots, which `rollback` reads
- a hotplugged USB stick is mounted under `/media` for `plugdev`, written to as a
  user, and unmounted once pulled out
- `tools/dot` resolves names through unbound over TLS, and `dot off` goes back
- **the power button**: rcK runs, a slow service gets its time to stop, the
  root file system is left clean, and services logged to syslog, not the console

## Kernel (`.github/workflows/kernel.yml`)

Every Monday, `kernel-bump.sh`:

1. asks kernel.org for its newest stable release (`latest_stable`);
2. downloads it and its signature, and **checks it with `gpgv`** against Linus
   Torvalds' and Greg Kroah-Hartman's keys, fetched from kernel.org's WKD,
   accepting only their fingerprints;
3. updates `meta`, `sources` and `sha256sums`, and warns in the log when the
   release starts a new series: the [BORE patch](Hardware-and-Kernel.md#bore)
   must then be replaced with the one for it, or the build stops at `patch`.

The workflow then opens a pull request on a `kernel-VERSION` branch and
starts CI on it. It first deletes the `kernel-*` branches whose pull requests
are merged or closed. A pull request opened with Actions' own token starts no
workflows itself. For this to work, allow Actions to create pull requests:
**Settings > Actions > General > Allow GitHub Actions to create and approve
pull requests**.

Review the pull request when CI is green, and merge it. Then
`doas tools/update.sh linux-busylinux` and reboot.

## Upstream (`.github/workflows/upstream.yml`)

Every Wednesday, `.github/upstream.sh` compares each source in
`pkgs/*/sources` with its upstream:

- **git sources and GitHub, Codeberg and netfilter.org downloads**: the
  release tags (digits and dots, no `-rc`, `-dev` or `-beta`);
- **npm**: the registry's `latest`;
- **BusyBox, KDE Plasma and Unifont**: their download directories;
- **Firefox**: Mozilla's `product-details` version list.

The kernel is left to `kernel.yml`. The workflow keeps **one issue**, "Newer
upstream releases for pkgs/", listing each recipe with `current -> latest`,
rewrites it every week, and closes it once every recipe is current. It only
reads and reports: bumping a recipe means a new checksum and a build, which
belong in a pull request of their own. A source it cannot compare that week is
listed as `unchecked`.

When Firefox has a new release, the issue also carries the report of
`.github/firefox-check.py OLD NEW`, which reads both releases' pref files and
policy schema from Mozilla's source:

- prefs set in `syspref.js`, `busylinux.js` or `policies.json`'s Preferences
  that lost their default (removed or renamed), or whose default changed;
- prefs and policies the new release added or removed;
- settings in `policies.json` the new schema does not know.

Every Firefox update reviews `syspref.js`, `busylinux.js` and `policies.json`
against it, checking each change in Firefox's source before it goes in.

```sh
sh .github/upstream.sh      # the same check, locally
```

## Dependabot

Weekly pull requests for the builder's pinned `alpine:edge` digest and for
the Actions' versions.
