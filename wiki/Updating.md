# Updating

There are two kinds of package, and each updates in its own way.

## Alpine's packages

```sh
doas apk upgrade
```

Nothing upgrades or checks by itself. To see what is waiting:

```sh
doas apk update -q && apk version -l '<'
```

The mirror is in `/etc/apk/repositories`. New installs use Alpine's own CDN,
`https://cdn.alpinelinux.org`, which has new packages as soon as Alpine builds
them; other mirrors can lag behind by hours or days. To switch an installed
system to it (`update.sh`'s build root follows the same file):

```sh
doas sed -i -E 's#^(@testing )?https?://[^ ]*/edge/#\1https://cdn.alpinelinux.org/edge/#' /etc/apk/repositories
cat /etc/apk/repositories
doas apk update
```

## This repository's packages

`linux-busylinux`, `busylinux-init`, `libudev-zero`, `nftables`, `dwl`,
`gammastep`, `pipemixer`, `cclip`, `busylinux-fonts`, `busylinux-themes`, `busybox-runit`, `claude-code`, `lbsutils` and `firefox` come from `pkgs/`. They are
**pinned**: `/etc/apk/world` names them as `NAME@busylinux`, and the
`@busylinux` repository is the local one at `/var/lib/busylinux/repo`. So
`apk upgrade` never swaps them for Alpine's builds of the same name. Some
also carry a `release` of 100 or more, so apk prefers them by version too.

To update them, pull this repository and rebuild them on the machine:

```sh
git pull
tools/update.sh                        # lists the recipes: version in pkgs/, version installed
doas tools/update.sh linux-busylinux   # one, e.g. the kernel
doas tools/update.sh --all             # all of them but firefox
doas tools/update.sh firefox           # Firefox, which takes about an hour
```

`update.sh` asks before it builds (`--yes` skips that). Then it:

1. Makes or reuses a separate Alpine root, `/var/tmp/busylinux-update/root`,
   and builds the recipes inside it with `chroot`. Compilers and `-dev` packages
   go there, never onto the system, and cannot clash with what is installed.
   (The first time this failed without it: `libinput-dev` pulled in `eudev-dev`,
   which conflicts with libudev-zero.)
2. Signs the packages with `/root/keys/local.rsa`, made on first use, whose
   public half goes into `/etc/apk/keys`.
3. Adds them to `/var/lib/busylinux/repo`, which keeps **two builds of each
   package**: the new one and the one before it, for `tools/rollback` (and the
   installed one, if rollback has pinned an older one). Older builds are
   deleted on every run. Then it installs them with `apk`. With
   `--all`, recipes you never installed are built but not installed. `--all`
   leaves out `firefox` (`options="manual"`): name it to build it.
4. Lists any `.apk-new` files (below).

When the recipe's version is the one installed, the new package gets the
next release number, so apk sees it as newer. A new kernel needs a reboot, even a
rebuild of the same version: each build signs its modules with a key of its own,
so until then the running kernel refuses any module it has not loaded yet
(`wireguard` for `warp on`, for one). `doctor` says so until you do.

## Undoing an update

Before every apk change, a hook from busylinux-init
(`/etc/apk/commit_hooks.d/busylinux-snapshot.hook`) keeps a snapshot in
`/var/lib/busylinux/snapshots`: every installed package with its version,
`/etc/apk/world`, and `/etc`. It keeps the newest 30, skips a change that
leaves everything as it was, and skips `update.sh`'s builds (their tools come
and go as the virtual `.busylinux-build`). The hook also turns on apk's cache
(`/etc/apk/cache` -> `/var/cache/apk`), which keeps every downloaded package,
so an old version stays installable after Alpine's mirrors drop it. This
repository's packages keep their previous build in the local repository, so
rolling one back goes one build back, not further.

```sh
tools/rollback                  # the snapshots, newest first
tools/rollback show 1           # what changed since: packages, world, /etc
tools/rollback packages 1       # put the packages back as they were
tools/rollback etc 1 /etc/nftables.conf   # put a file back
tools/rollback unpin            # once a fix is out; then apk upgrade
```

`rollback packages` pins each changed package to its old version in
`/etc/apk/world` (`NAME=VERSION`, or `NAME><HASH` for a file from the cache),
so `apk upgrade` leaves it there, and removes what was added since. A version
neither a repository nor the cache has any more is listed and left as it is.
`rollback unpin` lifts the pins and drops from `/etc/apk/world` what only
pinning put there.

The cache grows with each update. `doctor` warns above 2 GB; `apk cache clean`
then keeps only the installed versions, so it also ends rolling back past them.
A snapshot holds `/etc/shadow` too, so the directory is root's alone.

## `.apk-new` files

When an update brings a new version of a file in `/etc` that you have edited,
apk keeps yours and puts the new one beside it as `FILE.apk-new`. Look at the
difference, merge what you want, and delete the `.apk-new`:

```sh
find /etc -name '*.apk-new'
diff /etc/nftables.conf /etc/nftables.conf.apk-new
```

`doctor` warns about each one, unless there is nothing to merge: when your
file differs only by the line `tools/dot` adds to
`/etc/udhcpc/udhcpc.conf`, it says so, and you can delete the `.apk-new`.
Keep your own file there: moving the new one over it drops dot's line.

## `doctor`

```sh
doas tools/doctor
```

A read-only check that prints one line per item and exits 1 if anything is
a `WARN`:

- the running kernel against the installed `linux-busylinux` (reboot pending?)
- each recipe's installed version against `pkgs/`, and whether it is pinned
- leftovers of interrupted builds or setups (`.busylinux-build`, `.warp-setup` in `/etc/apk/world`)
- `.apk-new` files
- packages `tools/rollback` holds back, and apk's cache above 2 GB
- users in `wheel` but not `plugdev`, who cannot write to USB drives
- every runit service is up, and mdevd runs
- services use mimalloc, zram swap is on, the firewall is loaded, `/` is under 90% full

It re-runs itself through `doas` when started as a user.

## The Arch tree

The Steam tree updates apart from all this:

```sh
arch-chroot update
```

See [Steam and games](Steam-and-Games.md#updating-the-tree).
