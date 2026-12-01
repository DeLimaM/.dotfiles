# .dotfiles

Base configuration shared by my Linux machines: zsh (Oh My Zsh, Powerlevel10k), git, kitty, a set of
command-line tools and, on Cinnamon desktops, the theme, panels, applets and settings. It covers the home
directory only: system files (`/etc`) and anything tied to an account stay out of this repository.

Supported systems: Debian family (Debian, Ubuntu, Linux Mint, Raspberry Pi OS).

## Install

```sh
sudo apt install -y git
git clone https://github.com/DeLimaM/.dotfiles.git ~/.dotfiles
~/.dotfiles/install.sh            # profile detected: desktop if a graphical session exists
~/.dotfiles/install.sh --headless # servers, VMs without a desktop
```

The script can be re-run at any time. It:

1. installs the packages listed in `packages/base.txt` (and `packages/desktop.txt` on desktops); a package
   missing from the system's repositories is reported and skipped;
2. clones Oh My Zsh, and Powerlevel10k, zsh-autosuggestions and zsh-syntax-highlighting at pinned commits;
3. links each stow package into `$HOME` with `stow --no-folding`, after moving any existing file it would
   replace to `~/.dotfiles-backup/<timestamp>/`;
4. exposes Debian's `batcat` and `fdfind` as `bat` and `fd` in `~/.local/bin`;
5. on desktops, installs the MesloLGS NF fonts in `~/.local/share/fonts`;
6. on desktops running Cinnamon (see below), applies the theme, applets and settings;
7. sets zsh as the login shell.

## Layout

| Path | Content |
|---|---|
| `zsh/` | `.zshrc`, `.p10k.zsh` |
| `git/` | `.gitconfig`, `.config/git/ignore` |
| `kitty/` | `kitty.conf` and the Catppuccin Mocha theme (desktop only) |
| `rofi/` | rofi launcher configuration (desktop only) |
| `cinnamon/` | Cinnamon settings and tools (not a stow package, see below) |
| `packages/` | apt package lists |
| `tests/` | install test run in a container |

Each top-level directory except `cinnamon/`, `packages/` and `tests/` is a stow package mirroring `$HOME`.

## Machine-specific settings

Untracked files, sourced or included last:

- `~/.zshrc.local`: PATH entries, aliases and tools specific to one machine;
- `~/.gitconfig.local`: git overrides (another email, signing key);
- `~/.cinnamon.local.ini`: Cinnamon settings for this machine only (same format as `cinnamon/dconf.ini`),
  e.g. a different panel layout.

## Cinnamon

Applied by `install.sh` on the desktop profile when the `cinnamon` command exists:

- `cinnamon/dconf.ini`: dconf settings (panels and applets, theme, keybindings, window manager, sounds, Nemo,
  dark mode), merged with `~/.cinnamon.local.ini` and written in a single `dconf load /`, only when a value
  differs; the previous `dconf dump /` is saved in the backup directory;
- `cinnamon/spices/`: configuration of the enabled panel applets, copied (not linked: Cinnamon replaces these
  files when it saves them);
- the Catppuccin-Dark GTK/Cinnamon theme, built from
  [Fausto-Korpsvart/Catppuccin-GTK-Theme](https://github.com/Fausto-Korpsvart/Catppuccin-GTK-Theme) at a
  pinned commit if `~/.themes/Catppuccin-Dark` is missing.

Over SSH, dconf uses the session bus of the logged-in desktop (`/run/user/<uid>/bus`); without one, the
settings step is skipped with a warning.

These files are copies of the live settings, not links: after changing something in Cinnamon, capture it
before running `install.sh` again, which would otherwise restore the repository version.

```sh
~/.dotfiles/cinnamon/export.sh   # dconf + applet configs -> cinnamon/
dot diff
```

`cinnamon/filter.conf` lists which dconf settings are shared (hardware, accessibility and power settings are
not). Keys set in `~/.cinnamon.local.ini` keep their shared value on export. `dconf load` only sets the
keys present in the file: a key removed from `dconf.ini` is not reset on the machines.

## Daily use

Files in `$HOME` are symlinks into this repository, so editing `~/.zshrc` edits the repository.

```sh
dot                 # git status of the repository
dot diff
dot commit -am "zsh: add alias"
dot push
dot pull && ~/.dotfiles/install.sh   # update another machine
```

New file to track: put it in the matching package (same path as under `$HOME`), then re-run `install.sh`.
File to stop tracking: remove it from the package and delete its link in `$HOME` (`install.sh` only adds links).

## Tests

```sh
shellcheck -x install.sh cinnamon/*.sh tests/*.sh
tests/run.sh ubuntu:24.04 desktop          # includes Cinnamon (stub command + dbus-run-session)
tests/run.sh debian:13 headless existing   # machine already set up by hand
DOCKER_RUN_ARGS="--dns 1.1.1.1" tests/run.sh   # extra `docker run` options
```

`tests/container.sh` installs twice as an unprivileged user in a container, either fresh or with an existing
Oh My Zsh, plugins and config files, and checks links, backups, pinned versions, the login shell, zsh
startup, the Cinnamon theme, settings, local override and applet files, that exporting right after the
install reproduces `cinnamon/` exactly, and that the second run changes nothing. CI runs it on
Ubuntu 24.04 and Debian 13 (amd64 and arm64).
