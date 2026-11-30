# .dotfiles

Base configuration shared by my Linux machines: zsh (Oh My Zsh, Powerlevel10k), git, kitty and a set of
command-line tools. It covers the home directory only: system files (`/etc`), desktop environment settings
and anything tied to an account stay out of this repository.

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
6. sets zsh as the login shell.

## Layout

| Path | Content |
|---|---|
| `zsh/` | `.zshrc`, `.p10k.zsh` |
| `git/` | `.gitconfig`, `.config/git/ignore` |
| `kitty/` | `kitty.conf` and the Catppuccin Mocha theme (desktop only) |
| `packages/` | apt package lists |
| `tests/` | install test run in a container |

Each top-level directory except `packages/` and `tests/` is a stow package mirroring `$HOME`.

## Machine-specific settings

Untracked files, sourced or included last:

- `~/.zshrc.local`: PATH entries, aliases and tools specific to one machine;
- `~/.gitconfig.local`: git overrides (another email, signing key).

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

## Tests

```sh
shellcheck install.sh tests/*.sh
tests/run.sh ubuntu:24.04 desktop
tests/run.sh debian:13 headless existing   # machine already set up by hand
DOCKER_RUN_ARGS="--dns 1.1.1.1" tests/run.sh   # extra `docker run` options
```

`tests/container.sh` installs twice as an unprivileged user in a container, either fresh or with an existing
Oh My Zsh, plugins and config files, and checks links, backups,
pinned versions, the login shell, zsh startup and that the second run changes nothing. CI runs it on
Ubuntu 24.04 and Debian 13 (amd64 and arm64).
