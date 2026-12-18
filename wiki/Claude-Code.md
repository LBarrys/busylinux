# Claude Code

`claude-code@busylinux` is Anthropic's own musl build of Claude Code, taken
from the npm registry by `pkgs/claude-code`. It updates through the recipe
(`doas tools/update.sh claude-code`), not by itself:
`/etc/profile.d/claude-code.sh` sets `DISABLE_AUTOUPDATER=1`.

Claude Code runs its commands with bash (or zsh), not BusyBox's `sh`, so
install bash alongside it:

```sh
doas apk add bash
```

## A sandbox: `tools/claude-box`

`claude-box` runs Claude Code in a bubblewrap sandbox, the same tool the
[Arch tree](Steam-and-Games.md) uses. The box keeps your files and your
system out of reach, but not your hardware: the CPU and RAM stay shared, and
the GPU (`/dev/dri`) and `/sys` are passed in, for programs Claude runs. The
model itself runs on Anthropic's servers, so Claude Code needs no GPU.

```sh
doas apk add bubblewrap bash
install -Dm755 tools/claude-box ~/.local/bin/claude-box   # or run it from here

cd ~/project && claude-box                         # this directory, read and write
claude-box -r ~/extra/Games -w ~/extra/out         # plus one read-only, one writable
claude-box -- --continue                           # after --: Claude's own options
```

What the box can reach:

| | |
|---|---|
| the directory it starts in, each `-w DIR` | read and write |
| each `-r DIR` | read only |
| `~/.claude`, `~/.claude.json`, or `$CLAUDE_CONFIG_DIR` | read and write: login, settings, conversations |
| `~/.gitconfig`, `~/.config/git` | read only |
| the rest of `$HOME` | an empty tmpfs |
| `/usr`, `/etc` and the rest of the system | read only |
| `doas`, root | out of reach: nothing setuid works inside |
| `/tmp`, `/run` | its own, gone afterwards |
| environment variables | only `HOME`, `USER`, `PATH`, `TERM`, `LANG`, `SHELL` and `CLAUDE_CONFIG_DIR`; tokens in your shell stay out |

With `CLAUDE_CONFIG_DIR` set, as Claude Code reads it, the box shares that
directory instead, with its `.claude.json` inside it, so a second account or
set of settings keeps its own. A relative path is taken from where the box
starts. Pointing it at `$HOME` or `/` is refused: the box could then write
to all of it.
| network | all of it: the API needs it, and so does your local network |

Not in it: the Wayland display, sound, and D-Bus, so it runs no graphical
programs in your session.

### Installing packages: `-i`

The box cannot install anything on this system. With `-i` it gets its own
small Alpine system instead, in `~/.local/share/claude-box/root`, made on first
use from this machine's repositories and keys (the local `@busylinux` one
too). Claude is root there, so it can `apk add` what its tests need. All of it
stays in that directory, owned by you, and leaves `/usr`, `/etc` and `apk`'s
database alone.

```sh
claude-box -i                                    # its own system, packages kept between runs
CLAUDE_BOX_CMD=apk claude-box -i -- add gcc      # install something into it yourself
du -sh ~/.local/share/claude-box                 # how big it has grown
claude-box --reset                               # delete it and everything it installed
```

Why a system of its own and not an overlay on this one: root inside a box is
only you, renamed. It can make new files, but it cannot change files the real
root owns, and `apk add` must update its database. So the box gets files of
its own.

The `-i` system holds its own libraries, so GPU programs need their drivers
installed into it (`apk add mesa-vulkan-ati vulkan-tools`). As root, Claude Code
may refuse `--dangerously-skip-permissions`; the usual permission prompts work.

### Conversations

Claude Code keeps conversations in `~/.claude/projects/`, one folder per
project path, and the box shares `~/.claude` and keeps your paths as they are.
So start it from the same directory to resume:

```sh
cd ~/extra/Projects/TuxTavern && claude-box -i -- --resume
```

### If it fails

- `No suitable shell found`: bash is missing where Claude runs.
  `doas apk add bash` for the plain box, and
  `CLAUDE_BOX_CMD=apk claude-box -i -- add bash` for an `-i` system made before
  `claude-box` installed bash itself. `claude-box` says which before Claude
  starts.
- `bwrap: ... Operation not permitted`: the kernel refused a user namespace.
  The BusyLinux kernel allows them; `user.max_user_namespaces` must not be 0.
- `failed to create initial device nodes` and `chown: etc/shadow` while the
  `-i` system is made: harmless. bubblewrap supplies `/dev`, and the shadow
  group does not exist inside the box.
