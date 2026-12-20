# Steam and games

Steam, Proton and most Linux games are built for glibc, and Steam's 32-bit
parts need 32-bit libraries. Alpine has neither: it uses musl, 64-bit only.
So BusyLinux keeps a small **Arch Linux tree** in `/opt/root.x86_64` and runs
Steam inside it with **bubblewrap**, in a sandbox with a home of its own. bubblewrap is the same sandbox tool Flatpak and
Steam's own runtime use. There is no container engine, daemon or image. The
tree is an ordinary folder, and `arch-chroot` is a short `sh` script.

The system side is ready already: NTSYNC, xpad, uinput and 32-bit support in
the kernel, `vm.max_map_count=1048576`, and up to 524288 open files for logins.

## Set up

As your user, from a checkout:

```sh
tools/arch-setup                  # or: tools/arch-setup -w ~/extra
arch-chroot steam
```

`arch-setup [-w DIR]... [-r DIR]... [PACKAGE...]`:

1. Installs `bubblewrap` and `zstd` on the host if missing.
2. Downloads Arch's **bootstrap tarball** from `geo.mirror.pkgbuild.com` and
   **checks its SHA-256** against Arch's published sums before unpacking it.
3. Prepares the tree:
   - enables the geo mirror and the **multilib** repository (32-bit packages)
   - turns off pacman's `CheckSpace`, which fails inside bubblewrap
   - generates the `en_US.UTF-8` locale
   - creates the files the sandbox mounts over: `machine-id` and `localtime`
   - sets pacman to **skip docs, man pages, translations and C headers**
     (`NoExtract`, the list Arch's Docker image uses, plus headers), with no
     download timeout for slow mirrors
4. Initialises pacman's keyring and installs what the tree is for:
   - `steam`
   - `gamescope`, Valve's game compositor
   - `mangohud` + `lib32-mangohud`
   - `umu-launcher`, for games outside Steam
   - `vulkan-radeon` + `lib32-vulkan-radeon`, `lib32-mesa`
   - the **Source Han Sans** JP, KR and CN fonts

   Plus any `PACKAGE` you name, e.g. `tools/arch-setup vulkan-tools`.
5. **Trims the tree.** It removes Arch's `base` group and the bootstrap's
   install scripts, with whatever only they needed (networking tools and the
   like), then any package nothing needs, and empties the package cache.
   pacman lists what it removes and asks first. Kept: the packages above and
   their dependencies, pacman and its keyring, and the basic tools Steam's
   scripts use (`coreutils`, `grep`, `sed`, `gawk`, `procps-ng`,
   `util-linux`, `pciutils`, `file`, and the archivers). Packages you
   installed yourself are kept too. `Before:` and `After:` show the size.
6. Makes the sandbox's **own home**, `~/.local/share/arch-chroot/home`. If
   Steam (`~/.local/share/Steam`, `~/.steam` and its `~/.steampath` and
   `~/.steampid` links), umu, MangoHud's settings or Mesa's shader cache are
   in your home, it offers to **move** them there. On the same disk that is instant, and
   nothing is downloaded again.
7. Shares each `-w DIR` (read-write) and `-r DIR` (read-only) with the
   sandbox, e.g. a Steam library on another drive. See
   [Shared directories](#shared-directories).
8. Installs `arch-chroot` into `~/.local/bin`, Steam's icons from the tree
   into `~/.local/share/icons`, and a **Steam launcher entry**,
   `~/.local/share/applications/steam.desktop`, which also handles `steam://`
   links. It asks for the dedicated GPU (`PrefersNonDefaultGPU`).

The root steps run through `doas`. The tree takes about 2 GB, and most of it
cannot go: Mesa's LLVM (64- and 32-bit), the 32-bit libraries, GTK for Steam's
dialogs, the fonts, and Python with numpy and matplotlib, which MangoHud
requires for its `mangoplot` tool. pacman itself requires systemd, so it stays. Steam's runtime and games live in the
sandbox's home.

**Run it again** to update an existing setup: it installs what is missing,
trims, adds shared directories, and offers the move. It does not download
the tree again.

## arch-chroot

```sh
arch-chroot steam                       # a program in the tree, as you
arch-chroot run steam                   # the same, spelled out
arch-chroot update                      # update the tree
arch-chroot pacman -S vulkan-tools      # pacman in the tree (as root, through doas)
arch-chroot root                        # a root shell in the tree
arch-chroot root locale-gen             # a root command in the tree
ARCH_ROOT=/elsewhere arch-chroot steam  # a tree somewhere else
```

### As you (`run`)

Programs run as your own user in a **sandbox**. It sees only what Steam and
games need:

| | |
|---|---|
| `/` | the tree, **read-only** |
| `$HOME` | the sandbox's **own home**, `~/.local/share/arch-chroot/home`, at your home's path, read-write: Steam, its games, Proton prefixes, settings. Your real home is not there |
| shared directories | each `-w DIR` read-write, each `-r DIR` read-only, at its own path |
| `/dev` | only the GPU (`/dev/dri`), input devices (`/dev/input`), sound (`/dev/snd`), `/dev/uinput` for Steam Input, `/dev/ntsync`, and the controllers' `hidraw` nodes |
| `/sys` | read-only |
| `/tmp` | its own, with the host's X11 sockets for Xwayland programs such as Steam |
| `/run/user/UID` | its own, with only your Wayland, PipeWire and PulseAudio sockets (and D-Bus's, when it lives there) |
| `/etc/passwd`, `/etc/group` | the host's, read-only, so your user exists inside |
| `/etc/resolv.conf`, `/etc/machine-id`, `/etc/localtime` | the host's: DNS, a stable machine ID, your time zone |
| the network | all of it, for Steam |

**Not** in it: your real home, `/mnt`, `/media`, other devices, the host's
`/tmp` and runtime folder, and the system's `doas` (nothing setuid works).

The environment starts empty. It gets your session's variables (`HOME`,
`USER`, locale, `DISPLAY`, `WAYLAND_DISPLAY`, `XDG_RUNTIME_DIR`, D-Bus, cursor
theme) and the ones games and their tools read: `MANGOHUD*`, `DXVK_*`,
`VKD3D_*`, `PROTON*`, `WINE*`, `UMU_*`, `GAMEID`, `RADV_*`, `MESA_*`, `VK_*`,
`SDL_*`, `STEAM_*`, `GAMESCOPE*`, `AMD_*`. Tokens and other secrets in your
shell stay out. It also sets:

| | |
|---|---|
| no `LD_PRELOAD` | the tree's glibc cannot load the host's musl mimalloc; every program would print an error |
| `LANG=en_US.UTF-8` | unless you set one; Steam's runtime insists on a UTF-8 locale |
| `MESA_SHADER_CACHE_MAX_SIZE=10G` | unless you set one; see [Shader cache](#shader-cache) |
| `SDL_JOYSTICK_DISABLE_UDEV=1` | unless you set one; see [Controllers](#controllers) |

The program starts in the directory you are in, if that is shared, and in
the home otherwise. Because the tree is read-only to your programs, nothing
Steam or a game does can change it. Only `arch-chroot update`, `pacman` and
`root` can, and they need `doas`. The sandbox's fonts cache, settings and
shader cache are its own, so Arch's newer fontconfig and Alpine's no longer
trip over each other's caches.

### Shared directories

```sh
tools/arch-setup -w ~/extra          # read-write: a Steam library, games for umu
tools/arch-setup -r ~/Music          # read-only
```

Each is kept in `~/.config/arch-chroot/dirs`, one `rw PATH` or `ro PATH` per
line; edit it to remove one. A directory outside your home (`/mnt/games`)
needs a mount point in the read-only tree, which `arch-setup` makes, so add
those with `arch-setup`, not by editing the file. A shared directory that is
missing (a drive not mounted) is skipped with a note.

For a Steam library on another drive: share it with `-w`, then in Steam,
**Settings > Storage > Add drive**.

### As root (`update`, `pacman`, `root`)

The tree is mounted read-write, with `--cap-add ALL`. pacman needs the
capabilities to drop to its unprivileged download user, `alpm`, which it then
confines to the download folder with Landlock. Without them, pacman must turn
its sandbox off.

## Updating the tree

```sh
arch-chroot update
```

1. Updates `archlinux-keyring` first. A tree left alone for weeks may not
   know the keys of newer packages, and a full upgrade would then fail on
   signatures.
2. Runs `pacman -Su`, the full upgrade, which asks before it starts.
3. Empties the package cache: the packages are installed by then, and every
   update would otherwise leave them behind.

Do it now and then, and before reporting a problem. Steam updates itself
in your home; this updates Mesa, the drivers and the rest.

## Running games

### Proton

In Steam: **Settings > Compatibility > Enable Steam Play for all other titles**,
or per game: **Properties > Compatibility > Force the use of a specific Steam
Play compatibility tool**. Proton Experimental or the newest Proton is usually
the best start. For Proton-GE and others, unpack them into
`~/.local/share/Steam/compatibilitytools.d/`.

**NTSYNC** (`/dev/ntsync`, mode 666 on BusyLinux) is Windows'
synchronisation primitives in the kernel, faster and more correct than esync
and fsync. Recent Wine, Proton and Proton-GE builds use it when the device is
there; with older Proton-GE, set `PROTON_USE_NTSYNC=1`.

### Launch options

Per game: **Properties > General > Launch options**. `%command%` stands for
the game.

```
MANGOHUD=1 %command%                       # the MangoHud overlay
PROTON_ENABLE_WAYLAND=1 %command%          # Wine's Wayland driver (Proton 10+), no Xwayland
gamescope -W 1920 -H 1080 -r 165 -f -- %command%
```

### gamescope

In the tree already. Valve's micro-compositor runs the game in
a nested session. That fixes many games' fullscreen, resolution and
frame-pacing quirks, and can upscale.

```
gamescope -w 2560 -h 1440 -W 1920 -H 1080 -r 165 -o 30 -f --rt --mangoapp -- %command%
```

| | |
|---|---|
| `-w -h` | the resolution the game renders at (here 1440p, downscaled for sharpness) |
| `-W -H` | the output, your monitor's resolution |
| `-r 165` | the frame limit when focused, your refresh rate |
| `-o 30` | the frame limit when unfocused, to stay cool in the background |
| `-f` | fullscreen |
| `--rt` | realtime scheduling for gamescope; the tty logins allow it |
| `--mangoapp` | MangoHud drawn by gamescope, the reliable way to use both |

### MangoHud

In the tree already, as games load the tree's libraries. Test it:

```sh
arch-chroot pacman -S vulkan-tools
arch-chroot mangohud vkcube
```

`~/.config/MangoHud/MangoHud.conf`, in the sandbox's home
(`~/.local/share/arch-chroot/home/.config/MangoHud/MangoHud.conf` from outside):

```ini
fps
frametime
gpu_temp
cpu_temp
fps_limit=165
```

**Leave out `font_file`.** Steam runs games in its own runtime container
(pressure-vessel), where host font paths do not exist, and MangoHud stops the
game when its font is missing. `fps_limit=60` keeps a game, and the room,
cooler.

### Games outside Steam: umu

`umu-launcher` runs any Windows program with Proton and Steam's runtime,
the way Steam would:

```sh
tools/arch-setup -w ~/Games           # once: the sandbox sees ~/Games
WINEPREFIX=~/Games/name/prefix GAMEID=0 arch-chroot umu-run ~/Games/name/Game.exe
```

`GAMEID` picks game-specific fixes from umu's database (`0` for none, or the
game's `umu-` ID). `PROTONPATH=GE-Proton` uses Proton-GE, which umu downloads.
Keep each game and its prefix in a folder of its own, inside a shared
directory: the sandbox cannot see the rest of your home.

A small wrapper saves typing, e.g. `~/.local/bin/umu`:

```sh
#!/bin/sh
# umu GAME.exe [ARGS...]: runs it with Proton in a prefix beside the game.
dir=$(cd "$(dirname "$1")" && pwd)
WINEPREFIX=$dir/prefix GAMEID=${GAMEID:-0} exec arch-chroot umu-run "$@"
```

## Controllers

Xbox-style pads (xpad), and pads that HID or SDL know, work over USB. Steam
needs `/dev/uinput` (group `input`, which your user is in) for **Steam
Input**, its own remapping layer that creates a virtual pad.

Programs in the tree look for pads through libudev. The tree's libudev is
systemd's, and it expects `udevd`'s database and events, which BusyLinux does
not have, so it finds no pads at all, Steam Input's virtual one included. So
`arch-chroot` sets `SDL_JOYSTICK_DISABLE_UDEV=1`: SDL, which Steam, Proton and
most games use for pads, then scans `/dev/input` itself.

Controllers that Steam talks to through `hidraw` (DualSense, Switch Pro,
Steam Controller) are shared as they are when the sandbox starts. One
plugged in later needs Steam restarted. Pads read through `/dev/input`, like
Xbox-style pads, are seen when plugged in.

If a game still sees no pad, **turn Steam Input off** for it (Properties >
Controller > Disable Steam Input), so it reads the real pad directly.

If the buttons are mapped wrong, give SDL the right mapping in
`SDL_GAMECONTROLLERCONFIG`. For example, the GameSir G7 SE (USB `3537:1010`):

```
SDL_GAMECONTROLLERCONFIG="03000000373500001010000033060000,GameSir G7 SE,a:b0,b:b1,x:b2,y:b3,leftshoulder:b4,rightshoulder:b5,back:b6,start:b7,guide:b8,leftstick:b9,rightstick:b10,leftx:a0,lefty:a1,lefttrigger:a2,rightx:a3,righty:a4,righttrigger:a5,dpup:h0.1,dpright:h0.2,dpdown:h0.4,dpleft:h0.8,platform:Linux," %command%
```

To find a pad's GUID and button numbers: `evtest` on the host, or SDL's
`controllermap`. To check what Wine sees, run the game's prefix's
`joy.cpl`:

```sh
WINEPREFIX=$HOME/.local/share/Steam/steamapps/compatdata/APPID/pfx GAMEID=0 arch-chroot umu-run joy.cpl
```

If `joy.cpl` lists the pad under XInput with every button right but the game
still mixes them up, the game itself is at fault. Older ports often read
DirectInput with a fixed layout. Remap in the game's own settings.

## Fonts

Programs in the tree use the tree's fonts, not the host's. `arch-setup`
installs the Source Han Sans fonts for Japanese, Korean and Chinese, which
Steam's store and many games need. On an older tree:

```sh
arch-chroot pacman -S adobe-source-han-sans-jp-fonts adobe-source-han-sans-kr-fonts adobe-source-han-sans-cn-fonts
```

More fonts for in-game text: `noto-fonts`, `ttf-liberation` (metric
replacements for Arial and Times), `wqy-zenhei`.

## Shader cache

Mesa compiles each game's shaders on first use and caches them in
`~/.cache/mesa_shader_cache`. A shader that is not cached has to be compiled
in the middle of play, which shows as a stutter. Mesa's default cache is 1 GB,
and one Proton game can need 1-3 GB, so games would evict each other's
shaders. `arch-chroot` raises the limit to 10 GB. Steam's own pre-caching
(Settings > Downloads > Shader Pre-Caching) adds Valve's per-game caches on top.

## Space

Paths in the sandbox's home, `~/.local/share/arch-chroot/home`:

- Proton prefixes: `.local/share/Steam/steamapps/compatdata/APPID`, often
  several hundred MB each, left behind by uninstalled games.
- Shader caches: `.local/share/Steam/steamapps/shadercache`, `.cache/mesa_shader_cache`.
- The tree's package cache: `arch-setup` and `arch-chroot update` empty it.

## Problems

| Message | |
|---|---|
| `no home at ...` | the sandbox's home is missing: run `tools/arch-setup` |
| `... has no mount point in the tree` | a shared directory outside your home was added by hand: add it with `tools/arch-setup -w DIR` |
| Steam shows a library as missing, or starts as if new | its folder is not shared or not moved: `tools/arch-setup -w DIR` for a library on another drive; run `tools/arch-setup` again to move Steam from your home |
| a file chooser or game cannot see a file | the sandbox sees only its home and shared directories: share the folder with `-w` or `-r` |
| `pacman: error: could not remove download-XXXX` | leftovers of an interrupted download: `doas rm -rf /opt/root.x86_64/var/cache/pacman/pkg/download-*` |
| `unable to use parent for game drive` | Proton's notice that a game shares its folder with others; harmless. Keep each game in a folder of its own |
| `ptrace: Operation not permitted`, or Steam cannot write a crash dump | `kernel.yama.ptrace_scope=2` lets only root attach to a process. Games run; crash dumps and `winedbg` do not. For one session: `doas sysctl kernel.yama.ptrace_scope=1` |
| `open /dev/snd/seq failed` | no MIDI: the kernel has no ALSA sequencer. Harmless |
| `ERROR: ld.so: object '...libmimalloc...' cannot be preloaded` | `LD_PRELOAD` got into the tree around `arch-chroot`; start tree programs through it |
| signature or keyring errors on update | `arch-chroot update` updates the keyring first; if that fails too, `arch-chroot root pacman-key --populate archlinux` |

## Why not...

- **Flatpak Steam**: it works on musl and has its own sandbox. But it needs
  Flatpak with its portals, D-Bus and system helper, and it pulls a large
  runtime of its own. The Arch tree is one folder and one script.
- **A container engine (Docker, Podman, Distrobox)**: more moving parts and a
  daemon, for what bubblewrap does alone.
- **gcompat**: a thin glibc shim for musl. It covers simple programs, not Steam,
  Proton and their 32-bit side.
- **steam-container** (`~whynothugo/steam-container`) is the closest relative.
  It does the same with bubblewrap, but keeps the tree in your home owned by
  you, bootstraps without a checksum, uses Valve's SteamOS repositories and
  always runs Steam inside gamescope. Its `NoExtract` list and CJK fonts were
  adopted here.
