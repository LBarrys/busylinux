# Desktop

A Wayland desktop on dwl, with scrolling columns, PipeWire for sound and
seatd for seat access.
No systemd, elogind, logind, polkit or udev.

## Install

```sh
doas apk add linux-firmware-amdgpu libudev-zero@busylinux \
    mesa-dri-gallium mesa-va-gallium mesa-vulkan-ati vulkan-loader \
    dbus seatd pipewire pipewire-alsa pipewire-pulse pipewire-jack wireplumber \
    dwl@busylinux gammastep@busylinux pipemixer@busylinux cclip@busylinux foot \
    lbsutils@busylinux wlr-randr \
    xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr \
    busylinux-fonts@busylinux busylinux-themes@busylinux \
    '!dbus-daemon-launch-helper' '!xdg-document-portal'
```

| | |
|---|---|
| `linux-firmware-amdgpu` | the GPU's firmware; amdgpu needs it to start |
| `libudev-zero@busylinux` | libudev for wlroots, libinput, Mesa, PipeWire (below) |
| `mesa-*`, `vulkan-loader` | OpenGL, VA-API video decoding, RADV Vulkan |
| `dbus`, `seatd` | the system bus and seat access; their services start by themselves within a minute |
| `pipewire*`, `wireplumber` | sound, with ALSA, PulseAudio and JACK programs too |
| `dwl` and the other `@busylinux` packages | built from this repository (below) |
| `wlr-randr` | monitor modes and layout (see [dwl](#dwl)) |
| `xdg-desktop-portal*` | file pickers (`-gtk`) for Firefox, and screen sharing (`-wlr`) for programs that have it; [Firefox](#firefox) is built without WebRTC |
| `!dbus-daemon-launch-helper`, `!xdg-document-portal` | keep two setuid helpers out (below) |
| `busylinux-fonts` | the fonts and their fontconfig setup (see [Fonts](#fonts)) |
| `busylinux-themes` | the GTK theme, icons and cursors (see [Themes](#themes)) |

`pipewire-jack` is named, not left to apk: JACK2's `jack` provides
`libjack.so.0` too, with a higher version, so an upgrade can swap it in and
leave JACK programs (portaudio, fluidsynth) talking to a `jackd` that never
runs. `doctor` warns when that happens.

`dbus` and `xdg-desktop-portal` pull in two setuid root helpers through
`install_if`, so `apk del` alone does not keep them away; the `!` entries in
the world file do. `dbus-daemon-launch-helper` starts system-bus services on
demand, and this system has none. `xdg-document-portal` shares files with
sandboxed (Flatpak) programs through FUSE and needs `fuse3`'s setuid
`fusermount3`. Without them `doas` stays the only setuid program; `doctor`
warns about any other. To use Flatpak, `doas apk del '!xdg-document-portal'`.

The installer already put your user in `video input audio seat`.

## Start it

Log in on tty1 and run:

```sh
dbus-run-session dwl -s 'busylinux-user-services &
    /usr/libexec/xdg-desktop-portal & gammastep & cclipd'
```

Or put the `-s` part in `~/.config/dwl/autostart.sh` and start
`dbus-run-session dwl -s ~/.config/dwl/autostart.sh`. To start it on login to
tty1, add to `~/.profile`:

```sh
[ "$(tty)" = /dev/tty1 ] && exec dbus-run-session dwl -s ~/.config/dwl/autostart.sh
```

PipeWire runs as your user, in your session, supervised the way systemd's
user services are. `busylinux-user-services` starts runit's `runsvdir` on a
copy of `/etc/user-service` in `$XDG_RUNTIME_DIR/service`, running
`pipewire`, `pipewire-pulse` and `wireplumber`:

- one that stops or crashes is started again within a second;
- each logs to `~/.local/state/user-service/NAME/current`, with timestamps;
- all stop when dwl exits, which ends its start command;
- started again (dwl restarted), it first stops the tree still running.

`pipewire-pulse` and `wireplumber` wait for PipeWire's socket before they
start. Unlike systemd, nothing waits to be started on first use: all three
start with the session.

```sh
sv status "$XDG_RUNTIME_DIR"/service/*
sv restart "$XDG_RUNTIME_DIR/service/pipewire"
```

To add a service of your own, or replace one of these, put a `run` script in
`~/.config/user-service/NAME/` (it must `exec` the program and stay in the
foreground); it is picked up at the next login. PipeWire gets realtime
priority without rtkit because the tty logins allow it (`/etc/inittab`).

## dwl

`pkgs/dwl` is dwl 0.9 with Xwayland and these patches (`pkgs/dwl/files/`):

| Patch | |
|---|---|
| `bar` + `bar-systray` | a bar with tags, layout, title, status text and a tray |
| `simple_scratchpad` | hide windows in a scratchpad and bring them back |
| `warpcursor` | the pointer jumps to the window that gets focus |
| `cursortheme` | sets the cursor theme and size, for dwl and what it starts |
| `attachbottom` | new windows open after the others, not as the main one |
| `droptiled` | a tiled window moved with Super+drag goes back into the tiling where you drop it |
| `alwayscenter` | floating windows open centred |
| `monrule-tags` | a monitor rule sets the tag each monitor starts on |
| `keybindings-first-layout` | bindings always use the first layout (US), so Super+T still works while Arabic is active |
| `scroller` | scrolling columns, the only layout (below) |

`scroller` gives dwl one layout, a strip of columns, as in niri or
Hyprland's scrolling layout: each tiled window is a column as tall as the
monitor, and the monitor shows part of the strip. New windows open right of
the focused column, half the monitor wide; a window alone on its strip fills
the monitor. Focusing a column that is not fully on screen, from the
keyboard or with a click, scrolls the strip to it; focus that follows the
mouse does not. Columns partly off a monitor are cut at its edge, so they
never show on the monitor next to it. Each monitor and tag has its own
strip; floating and fullscreen windows are not columns. The bar shows the
focused column's place on the strip, like `2/5`.

The configuration is `pkgs/dwl/files/config.h`. Change it, then
`doas tools/update.sh dwl`, and restart dwl. Its layout settings:

| Setting | |
|---|---|
| `gappx_in` | the gap between columns (5 px) |
| `gappx_left`, `gappx_top`, `gappx_right`, `gappx_bottom` | the gaps at each edge of the monitor: 0, but 5 px above the bar |
| `borderpx` | border width (5 px) |
| `colors` | bar and border colours: gruvbox, the focused window's border green |
| `colwidth` | the width of new columns (0.5 of the monitor) |
| `colwidths` | the widths Super+W cycles through (1/3, 1/2, 2/3, full) |
| `centerfocused` | 1 keeps the focused column centred, instead of just on screen |

### Keys (Super is the modifier)

| Keys | |
|---|---|
| Super+T | terminal (`footclient`; start `foot --server` in autostart) |
| Super+Space | launcher (fuzzel) |
| Super+B | Firefox (see [Firefox](#firefox)) |
| Super+M | `file-manager` in a terminal (from `lbsutils`) |
| Super+V | clipboard history (cclip, picked with fuzzel) |
| Super+R | restart the bar's status text |
| Super+Q | close the window |
| Super+Left / Right | focus the column to the left / right; past the strip's end, the monitor on that side |
| Super+Home / End | focus the first / last column |
| Super+Shift+Left / Right | move the column left / right; past the strip's end, to the monitor on that side, as its nearest column, and focus follows |
| Super+- / Super+= | the column 10% narrower / wider |
| Super+W | the next column width: 1/3, 1/2, 2/3, full |
| Super+C | centre the column |
| Super+Ctrl+Left / Right | focus the monitor to the left / right |
| Super+F / Super+Shift+F | fullscreen / the column fills the monitor (again: back) |
| Super+S / Super+Shift+S | send to / show the scratchpad |
| Super+1, 2 | view a tag; with Shift, move the window there; with Ctrl, toggle |
| Super+P | `screenshot`: drag a region or click a monitor, Esc or right click cancels; saved in `~/Downloads` and copied to the clipboard |
| Super+drag | move (left button; a column dropped on another swaps with it), resize (right), float (middle) |
| Super+wheel | focus the column to the left (up) or right (down), on this monitor only |
| Ctrl+Alt+E | quit dwl |
| Ctrl+Alt+F1-F12 | switch console |

Caps Lock switches between the US and Arabic layouts. The monitors are
HDMI-A-1 on the left and DP-1 on the right. Set refresh rates with
`wlr-randr` in autostart, e.g. `wlr-randr --output DP-1 --mode 1920x1080@165`.

### X11 programs

Xwayland is built in and starts on demand, so Steam, Wine and other X11
programs just work.

## Other programs from this repository

- **gammastep**: warmer screen colours in the evening. Built Wayland-only,
  without GeoClue, a GUI or translations, so give it a location in
  `~/.config/gammastep/config.ini`:

  ```ini
  [general]
  location-provider=manual
  [manual]
  lat=24.7
  lon=46.7
  ```
- **pipemixer**: a PipeWire volume mixer in the terminal.
- **lbsutils** (`apk add lbsutils@busylinux`): `file-manager`, a terminal file
  manager (`FILE_MANAGER_HIDDEN`, `FILE_MANAGER_PREVIEW` and
  `FILE_MANAGER_OPENER` change its defaults). Its `!` key runs a command on
  the selected file or directory, whose path goes last, or where `{}` stands:
  `umu` starts a game, `extract` unpacks an archive here,
  `tt https://github.com/LBarrys/TuxTavern.git` hands it the selection after
  the URL. The prompt offers the last command again. A command ending in `&`
  runs in the background (a game, a GUI program); any other runs on the
  terminal and waits for Enter, so its output can be read, and a failure shows
  its exit status. `?` lists every key. `viewer -p file.pdf` or
  `-i image`, a PDF and image viewer that speaks Wayland itself, with arrow keys, Space, Home and End to turn pages and `q` to
  quit; and `extract [-C dir] archive...`, which extracts zip, 7z, rar and tar
  (compressed tars too), refuses entries that would land outside the target,
  and asks for a zip's password when it needs one; `screenshot [-c] [file | -]`,
  which freezes the screen, lets you drag a region or click a monitor, and
  writes a PNG (the pointer is left out). With `-c` it also offers the PNG as
  the clipboard, through the same data-control protocol cclipd watches, and
  serves it from the background until something else is copied: no
  `wl-copy` needed. It needs only zlib and the compositor's screencopy,
  layer-shell and data-control support, all of which dwl has.
- **cclip**: clipboard history, kept in SQLite. `cclipd` watches the clipboard;
  `cclip list`, `cclip copy ID`.

## Firefox

`pkgs/firefox` is Alpine's Firefox recipe, built differently:

- **Left out**: WebRTC (video and voice calls, screen sharing: Discord and
  WhatsApp calls do not work), DRM (EME: Netflix, Spotify and other protected
  video do not play), the telemetry upload code, Wi-Fi scanning, the updater,
  the crash reporter and background tasks. X11 too: it is a Wayland-only
  build, so it never falls back to Xwayland.
- **Built once, with ThinLTO**: Alpine builds it twice with profile-guided
  optimisation (PGO). Here it is built once, with ThinLTO across the C++ and
  Rust code (`--enable-lto=cross`): about half the time, for somewhat slower
  pages than PGO would give. The PGO profiling run would have to start this
  Zen 4-only Firefox under Wayland, on this machine.
- **Settings built in**: `files/syspref.js` is added to Firefox's own defaults
  (inside `omni.ja`), so its `locked` prefs cannot be changed from
  `about:config`. `files/policies.json` is installed to
  `/usr/lib/firefox/distribution/`. `files/busylinux.js` comes first, with
  Alpine's defaults (locale from `LANG`, system dictionaries).
- **uBlock Origin set up by policy**: `policies.json` installs it and, under
  `3rdparty`, sets its filter lists (the stock ones, URL tracking, cookie
  notices, social, annoyances and AI widgets, Arabic, malware and phishing,
  and DandelionSprout's, yokoffing's and HaGeZi's), its settings, and My
  filters. uBO applies them at every start, so a list ticked or unticked in
  its dashboard, or a line added to My filters, comes back as set here after
  a restart: change `policies.json` instead. My rules (below) is yours.
  Twitch ads are removed by TwitchAdSolutions' `vaft` scriptlet: My filters
  has `twitch.tv##+js(twitch-videoad)`, and `userResourcesLocation` points at
  the script on the `master` branch of
  [ryanbr/TwitchAdSolutions](https://github.com/ryanbr/TwitchAdSolutions), so
  its fixes for Twitch's changes arrive with uBO's updates. It is code run in
  Twitch's pages, so whatever lands in that repository runs there too; to
  freeze it, put a commit hash in place of `master`.
- **After a change to uBO's lists in `policies.json`**: uBO keeps them only
  from its second start, as it reads the policy from a copy saved at the
  start before. Even then the dashboard and blocking keep the old lists,
  because uBO starts from a compiled cache of them that only a change to My
  filters clears. To clear it: in My filters add a line `! rebuild`, click
  Apply changes, and restart Firefox; the policy puts My filters back, which
  rebuilds the cache from the new lists. The first start is slower while
  they download. Firefox reads `/etc/firefox/policies/policies.json` in
  place of this package's, if that file exists, so keep none there.
- **uBlock Origin's medium mode, by hand**: blocking other sites' scripts and
  frames everywhere makes pages load faster and lets much less tracking
  through, but breaks pages now and then. It is not in the policy, which
  would wipe your fixes at every start. In uBO's dashboard, My rules, add
  these on the right and click Save, then Commit:

  ```
  * * 3p-script block
  * * 3p-frame block
  * challenges.cloudflare.com * noop
  * www.google.com * noop
  * www.gstatic.com * noop
  x.com twitter.com * noop
  twitter.com x.com * noop
  ```

  The first two are medium mode; the rest let CAPTCHAs and X work. When a
  site breaks, open uBO's popup there, click the left (grey) half of the
  3rd-party scripts (or frames) cell, reload, and click the padlock to keep it. For
  frames only (fewer breakages), add just `* * 3p-frame block`.
- **Built for this CPU**: `-O3 -march=znver4` for C and C++, Rust at
  `opt-level=3` with `target-cpu=znver4` and Firefox's Rust SIMD code. The
  package only runs on Zen 4 (the 7800X3D); on another CPU it crashes with an
  illegal instruction.
- **Hardened**: the C++ library's bounds checks (`--enable-stl-hardening`),
  stack variables zeroed (`-ftrivial-auto-var-init=zero`) and signed overflow
  that wraps (`-fwrapv`), as LibreWolf builds.
- **Less AI**: no ONNX runtime, and LibreWolf's patch removes the OpenAI
  backend. `libmozinference.so` (llama.cpp) is still built, since speech
  recognition is built on it, but it is only loaded when a local AI feature
  runs, and `syspref.js` turns those off (`browser.ml.enable`).
- **From LibreWolf** (`files/patches/librewolf-*.patch`, `files/librewolf/`):
  - per-site permissions for JIT, WebGL and canvas, in the address bar's site
    panel and in Settings, Privacy & Security, Permissions. JIT stays on
    unless turned off for a site; a site asks before using WebGL; a site
    asks before reading canvas images (`privacy.resistFingerprinting` in
    `syspref.js`), and the answer can now be changed there. The DRM permission comes
    with them but does nothing, since EME is not built;
  - the remote-settings blocker: Firefox only downloads the collections in
    `librewolf.services.settings.allowedCollections` (in `busylinux.js`,
    LibreWolf's list: certificate revocations, blocklists, tracking
    protection, translations and the like);
  - no `pingsender`, and data reporting compiled out.
- **On Wayland**: file dialogs go through `xdg-desktop-portal-gtk`
  (`widget.use-xdg-desktop-portal.file-picker`); Firefox only does that in
  Flatpak by default. The rest is already Firefox's default with dwl:
  fractional scaling, vsync from the compositor's frame callbacks, WebRender's
  native compositor on subsurfaces, DMA-BUF for WebGL and video, VA-API
  video decoding on the GPU, idle inhibit while a video plays, kinetic
  scrolling and hiding the pointer while typing. `about:support`, Media,
  Codec Support, shows which codecs the GPU decodes. HDR needs the
  compositor's color management, which dwl 0.9 does not have.
- **No downloaded plugins**: `media.gmp-provider.enabled` is off, so neither
  Widevine nor Cisco's OpenH264 is fetched.

It is the one recipe that is not built with the image or by
`update.sh --all` (`options="manual"`): it takes about an hour on this
machine and 30 GB or so in `/var/tmp`. Build and install it by name, in place
of Alpine's `firefox-esr`:

```sh
doas tools/update.sh firefox
doas apk del firefox-esr
```

Super+B starts `firefox`. The profile stays where it was. To change a setting
or policy, edit the file in `pkgs/firefox/files/` and run
`doas tools/update.sh firefox` again. A line in `syspref.js` that starts with
`#` or holds an `@` fails the build: Firefox's preprocessor reads that file.

The weekly [upstream check](CI-and-Releases.md#upstream-githubworkflowsupstreamyml)
lists new Firefox releases. Firefox now releases every two weeks; Alpine's
`community/firefox` has the patches for each, and `files/patches/` keeps the
ones this machine needs (not LoongArch, PowerPC, phone layouts or Widevine).
The `librewolf-*` patches come from
[LibreWolf's source](https://codeberg.org/librewolf/source), for the same
Firefox version; a new Firefox may need LibreWolf's updated copies.

## Devices

There is no udev. `rcS` runs **mdevd** (skarnet's netlink device manager)
with `/etc/mdev.conf`, which names device nodes, sets their owners and modes,
and loads modules for new hardware.

Many programs (wlroots, libinput, Mesa, PipeWire) want **libudev** to find
devices. **libudev-zero** provides it without udev: it reads `/sys` and `/dev`
directly, and learns about hotplugged devices from mdevd, which passes each
event on (`-O 4`), as Alice Linux does. This repository's build of
libudev-zero also marks sound cards as initialised, which PipeWire waits for;
Alpine's build leaves them invisible to PipeWire.

`rcS` sets the modes mdevd does not: `/dev/ntsync` for everyone (Wine) and
`/dev/uinput` for group `input` (Steam Input).

### USB drives

The `automount` service mounts each file system on a USB drive under
`/media/LABEL` (or `/media/sdb1` without a label) within two seconds of
plugging it in, and unmounts it once the drive is gone. It uses no udisks and
no polkit.

- FAT, exFAT and NTFS have no owners of their own, so they are mounted for the
  **`plugdev`** group, which may read and write. busylinux-init makes the group;
  `install.sh` puts the user in it, and on an older install `doctor` names
  who is missing:

  ```sh
  doas addgroup alice plugdev   # then log in again
  ```

- ext4, Btrfs, XFS and F2FS keep their own owners and modes.
- Mounted `nosuid,nodev`, so nothing on a drive runs as root; FAT also with
  `flush`, which writes each file out as it is closed.
- Wait for copies to finish before pulling a drive out, or unmount it first:
  `doas umount /media/LABEL`.
- A file system that does not mount, an NTFS left dirty by Windows for one,
  is reported to syslog (`grep automount /var/log/messages`) and tried again
  only when the drive is plugged in again.

For a custom rule, edit `/etc/mdev.conf` (apk keeps your version), e.g. for
ROCm's `/dev/kfd`:

```
kfd root:video 0660
```

## Sound

PipeWire with WirePlumber, through `pipewire-alsa` and `pipewire-pulse` for
ALSA and PulseAudio programs. The board's ALC4080 is a USB audio device, and
it crackles with buffers under 1024 samples (21 ms at 48 kHz). So
`/etc/pipewire/pipewire.conf.d/10-busylinux.conf` sets
`default.clock.min-quantum = 1024`. On other hardware, remove that file for
lower latency.

The kernel has no ALSA sequencer, so programs that look for MIDI print
`open /dev/snd/seq failed`. That is harmless.

## Fonts

`busylinux-fonts@busylinux` installs a set of fonts into
`/usr/share/fonts/busylinux` and a fontconfig setup,
`/etc/fonts/conf.d/29-busylinux-fonts.conf`, that puts them in order:

| Font | For |
|---|---|
| **Inter** | sans-serif text (and serif: one family everywhere) |
| **Fira Code** | monospace, with ligatures |
| **Vazirmatn** | Arabic and Persian |
| **OpenMoji Color** | emoji |
| **Sarasa Gothic** | Chinese, Japanese and Korean (Regular and Bold) |
| **Symbols Nerd Font** | icons in terminals and bars |
| **Unifont** | anything none of the others cover |

The setup:

- **Fallback order**: a character Inter lacks comes from Vazirmatn, then
  OpenMoji, Sarasa, the Nerd symbols and Unifont, in that order. Monospace is
  the same with Fira Code; its CJK comes from Sarasa Gothic too.
- **Medium by default**: text that asks for normal weight gets Medium, which
  reads better on a 1080p screen. Bold, semibold and light stay as asked.
- **CJK by language**: the same character is drawn differently in Japanese,
  Simplified and Traditional Chinese and Korean, and the punctuation sits
  differently. Text marked as Japanese (a page's `lang`, which browsers pass
  on) gets Sarasa's J variant, Korean K, Taiwanese TC, Hong Kong and Macau HC,
  and everything else SC.
- **Emoji in colour, text never in emoji**: fontconfig ranks colour fonts
  above any list, which made OpenMoji draw digits and spaces too. Text
  therefore asks for plain fonts, OpenMoji keeps only its emoji (its ASCII is
  dropped) and Unifont gives up its black-and-white emoji, so emoji fall
  through to OpenMoji and everything else comes from the fonts above it. The
  lists are strong preferences, so a font claiming a language (Unifont claims
  nearly all) cannot jump ahead of them.
- **Inter's features**: `dlig` (arrows from `->` and the like), `zero`
  (slashed zero), `ss01` (open digits), `ss02` (I, l and 1 told apart), `ss07`
  and `ss08` (square punctuation and quotes), with `calt` and `ccmp`, which are
  on anyway. GTK programs (through Pango) and foot read them from fontconfig;
  Firefox and Chromium do not. `frac`, `case`, `sups`, `subs`, `sinf`, `numr`
  and `dnom` are left off: they are meant for a selected run of text, and
  turned on for everything they would make every `1/2` and date a fraction,
  raise punctuation to capital height in lowercase text, or turn all digits
  (and with `sups`, letters) into small raised or lowered ones.
- **Fira Code's variants**: `cv01` (a), `cv06` (i), `ss01` (r), `zero` (dotted 0),
  `cv18` (%), `cv31` (parentheses), `ss02` (`<=` `>=`), `cv24` (`/=`), `cv25`
  (`.-`), `cv26` (`:-`), `cv32` (`.=`) and `ss07` (`=~` `!~`), read by the same
  programs as Inter's.
- **Sarasa Gothic's `halt`**: half-width CJK punctuation (`「」、。`), with
  kana and kanji at full width. `palt` (proportional kana) is left off: it
  halves the punctuation too, and both would halve it to nothing. Not in the
  terminal (text that asks for monospace), whose grid needs full width.
- **Rendering**: antialiasing, slight hinting, RGB subpixel order.

Check it:

```sh
fc-match sans-serif family style                 # Inter: Medium
fc-match sans-serif:bold family style            # Inter: Bold
fc-match -s 'sans-serif:lang=ja' | grep -m1 -i sarasa   # Sarasa Gothic J
```

The file is in `/etc`, so your edits survive updates (a new version lands
beside it as `.apk-new`). To start over with your own fonts instead,
`apk del busylinux-fonts` and put them in `~/.local/share/fonts`. Without it,
`font-noto` covers most scripts but not CJK; `font-noto-cjk` adds that.

The recipe pins each font's version and checksum, and keeps only what the
setup uses. Inter and Sarasa come as one file per face, not as `.ttc`
collections: Firefox draws text from a collection with the glyphs of another
of its faces (accented garbage for Inter's semibold, scrambled CJK for
Sarasa), and single files cannot be mixed up. Sarasa is the Gothic family in
its five regional forms, Regular and Bold; other weights take the nearer one,
and the CJK glyphs hardly change between them. Its italics (which slant only
its Latin, supplied by Inter and Fira Code) and Mono (the terminal grid
places Gothic's full-width CJK as well) are left out. Fira Code's variable
font is left out too, so its fixed weights win.

Fonts inside the Arch tree are separate; see
[Steam and games](Steam-and-Games.md#fonts).

## Themes

`busylinux-themes@busylinux` installs one look for GTK programs and the
pointer, all in the Gruvbox colours that dwl's bar and borders use:

| Theme | What |
|---|---|
| **Colloid-Green-Dark-Gruvbox** | the GTK 3 and 4 theme, as it came |
| **Papirus-Gruvbox-Dark** (and **Papirus-Gruvbox**, which it builds on) | Papirus's icons, recoloured |
| **Breeze-Gruvbox** | Breeze Light's cursors, recoloured |

The two forks are made at build time by `pkgs/busylinux-themes/files/recolour.py`
from pinned upstream releases:

- **Recoloured**: Papirus's blue folders take the theme's green
  (`#98971a`); its red, green, blue, orange and yellow, its greys and the
  symbolic icons' text colour move to their Gruvbox counterparts. The cursors
  are cream (`#ebdbb2`) with a dark outline (`#1d2021`) instead of white and
  black, and their accents (the busy spinner, the help and copy badges) are
  Gruvbox's too.
- **Trimmed**: Papirus-Light, the other 24 folder colours, and the sizes
  other than 16, 22, 32 and 48 px are left out. The 24 px set is only the
  22 px icons with a margin, so programs that ask for 24 get the 22 px ones
  scaled; HiDPI uses the same SVGs. The cursors keep 24, 36 and 48 px (1x,
  1.5x and 2x) of eleven sizes, and drop the SVG cursors that nothing here reads.
  Papirus's files go from 113 MB to 61 MB, the cursors' from 15 MB to 3 MB.

dwl uses Breeze-Gruvbox itself and exports it as `XCURSOR_THEME`.
`/etc/xdg/gtk-3.0/settings.ini` and `/etc/xdg/gtk-4.0/settings.ini` make all three
the GTK defaults. Your own `~/.config/gtk-3.0/settings.ini` and
`~/.config/gtk-4.0/settings.ini` override them, so remove the theme lines there
if they name the old themes. Programs built on libadwaita ignore GTK themes
and keep their own look.

Check it:

```sh
grep -h name /etc/xdg/gtk-3.0/settings.ini
ls /usr/share/icons/Breeze-Gruvbox/cursors | wc -l    # 115
```
