#!/usr/bin/env bash
# Install the base configuration on a Debian-family machine
# (Debian, Ubuntu, Linux Mint, Raspberry Pi OS).
#
# Usage: ./install.sh [--headless | --desktop]
#
# Every step checks the current state first, so the script can be re-run at
# any time. Files it would replace in $HOME are moved to ~/.dotfiles-backup/.
# On a desktop running Cinnamon, it also applies cinnamon/ (theme, panels,
# applets, settings), overridden by ~/.cinnamon.local.ini.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
CINNAMON_LOCAL_INI="$HOME/.cinnamon.local.ini"
# shellcheck source=cinnamon/lib.sh
source "$REPO_DIR/cinnamon/lib.sh"

# Pinned upstream versions (commit of the named tag).
P10K_REF=50a35cc8d9f1488d18fb8aea6cddcfc31189cc9f            # v1.21.0
AUTOSUGGESTIONS_REF=e52ee8ca55bcc56a17c828767a3f98f22a68d4eb # v0.7.1
SYNTAX_HIGHLIGHTING_REF=db085e4661f6aafd24e5acb5b2e17e4dd5dddf3e # 0.8.0
FONTS_REF=145eb9fbc2f42ee408dacd9b22d8e6e0e553f83d           # powerlevel10k-media
FONTS=("MesloLGS NF Regular.ttf" "MesloLGS NF Bold.ttf" "MesloLGS NF Italic.ttf" "MesloLGS NF Bold Italic.ttf")
THEME_REF=f25d8cf688d8f224f0ce396689ffcf5767eb647e            # Fausto-Korpsvart/Catppuccin-GTK-Theme
THEME_NAME=Catppuccin-Dark                                     # built with: themes/install.sh -c dark

BASE_PACKAGES=(zsh git)
DESKTOP_PACKAGES=(kitty)

log() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,11s/^# \{0,1\}//p' "$0"
}

if [[ $EUID -eq 0 ]]; then SUDO=(); else SUDO=(sudo); fi

detect_profile() {
    if [[ -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]] \
        || [[ $(systemctl get-default 2>/dev/null || true) == graphical.target ]]; then
        echo desktop
    else
        echo headless
    fi
}

has_cinnamon() {
    command -v cinnamon >/dev/null
}

# Package names from a list file, without comments and blank lines.
read_list() {
    sed -e 's/#.*//' -e 's/[[:space:]]//g' "$1" | grep -v '^$' || true
}

# Output is captured before matching: with pipefail, `cmd | grep -q` fails
# when grep exits early and cmd gets SIGPIPE.
is_installed() {
    local status
    status=$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) || return 1
    [[ $status == *"ok installed"* ]]
}

has_candidate() {
    local policy
    policy=$(LC_ALL=C apt-cache policy "$1" 2>/dev/null)
    [[ $policy =~ Candidate:\ [^\(] ]]
}

install_packages() {
    local lists=("$REPO_DIR/packages/base.txt") wanted=() missing=() installable=() pkg
    [[ $PROFILE == desktop ]] && lists+=("$REPO_DIR/packages/desktop.txt")
    [[ $PROFILE == desktop ]] && has_cinnamon && lists+=("$REPO_DIR/packages/cinnamon.txt")
    mapfile -t wanted < <(for l in "${lists[@]}"; do read_list "$l"; done)

    for pkg in "${wanted[@]}"; do
        is_installed "$pkg" || missing+=("$pkg")
    done
    if (( ${#missing[@]} == 0 )); then
        log "packages: all installed"
        return
    fi

    log "packages: refreshing apt index"
    "${SUDO[@]}" apt-get update -qq
    for pkg in "${missing[@]}"; do
        if has_candidate "$pkg"; then
            installable+=("$pkg")
        else
            warn "package not available on this system, skipped: $pkg"
        fi
    done
    if (( ${#installable[@]} )); then
        log "packages: installing ${installable[*]}"
        "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${installable[@]}"
    fi
}

check_requirements() {
    local cmd
    for cmd in stow "${BASE_PACKAGES[@]}"; do
        command -v "$cmd" >/dev/null || die "$cmd is required but could not be installed"
    done
    if [[ $PROFILE == desktop ]]; then
        for cmd in "${DESKTOP_PACKAGES[@]}"; do
            command -v "$cmd" >/dev/null || warn "$cmd is missing"
        done
    fi
}

# Check out a repository at a fixed commit, cloning it if needed.
clone_pinned() {
    local url=$1 ref=$2 dir=$3 name
    name=$(basename "$dir")
    if [[ -d $dir/.git ]] && [[ $(git -C "$dir" rev-parse HEAD) == "$ref" ]]; then
        log "$name: up to date"
        return
    fi
    if [[ ! -d $dir/.git ]]; then
        [[ -e $dir ]] && die "$dir exists and is not a git repository"
        mkdir -p "$dir"
        git -C "$dir" init -q
        git -C "$dir" remote add origin "$url"
    fi
    log "$name: checking out ${ref:0:12}"
    git -C "$dir" fetch -q --depth 1 origin "$ref"
    git -C "$dir" -c advice.detachedHead=false checkout -q FETCH_HEAD
}

install_zsh_framework() {
    local custom="$HOME/.oh-my-zsh/custom"
    if [[ -d $HOME/.oh-my-zsh ]]; then
        log "oh-my-zsh: present (updated by its own updater)"
    else
        log "oh-my-zsh: cloning"
        git clone -q --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
    fi
    clone_pinned https://github.com/romkatv/powerlevel10k.git \
        "$P10K_REF" "$custom/themes/powerlevel10k"
    clone_pinned https://github.com/zsh-users/zsh-autosuggestions.git \
        "$AUTOSUGGESTIONS_REF" "$custom/plugins/zsh-autosuggestions"
    clone_pinned https://github.com/zsh-users/zsh-syntax-highlighting.git \
        "$SYNTAX_HIGHLIGHTING_REF" "$custom/plugins/zsh-syntax-highlighting"
}

# Link a stow package into $HOME, moving conflicting files to the backup dir.
link_package() {
    local pkg=$1 src rel dst
    while IFS= read -r -d '' src; do
        rel=${src#"$REPO_DIR/$pkg/"}
        dst="$HOME/$rel"
        if [[ -L $dst && $(readlink -f "$dst") == "$(readlink -f "$src")" ]]; then
            continue
        fi
        if [[ -e $dst || -L $dst ]]; then
            mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
            mv "$dst" "$BACKUP_DIR/$rel"
            log "backed up ~/$rel to $BACKUP_DIR"
        fi
    done < <(find "$REPO_DIR/$pkg" \( -type f -o -type l \) -print0)
    # No --restow: its unstow pass makes stow 2.3.1 (Ubuntu 24.04, Mint 22)
    # print "BUG in find_stowed_path" for every absolute symlink in $HOME.
    # Links already in place are left as they are.
    stow --no-folding -d "$REPO_DIR" -t "$HOME" "$pkg"
    log "linked package: $pkg"
}

# Debian ships bat and fd as batcat and fdfind.
link_debian_tool() {
    local name=$1 debian_name=$2 target
    target=$(command -v "$debian_name" 2>/dev/null) || return 0
    [[ $(readlink "$HOME/.local/bin/$name" 2>/dev/null) == "$target" ]] && return 0
    command -v "$name" >/dev/null 2>&1 && return 0
    mkdir -p "$HOME/.local/bin"
    ln -sfn "$target" "$HOME/.local/bin/$name"
    log "linked ~/.local/bin/$name -> $target"
}

install_fonts() {
    local dir="$HOME/.local/share/fonts" font added=0
    mkdir -p "$dir"
    for font in "${FONTS[@]}"; do
        [[ -f $dir/$font ]] && continue
        curl -fsSL -o "$dir/$font" \
            "https://raw.githubusercontent.com/romkatv/powerlevel10k-media/$FONTS_REF/${font// /%20}"
        added=1
    done
    if (( added )); then
        fc-cache -f "$dir" >/dev/null
        log "fonts: MesloLGS NF installed"
    else
        log "fonts: present"
    fi
}

# Build the GTK/Cinnamon theme from its upstream sources (themes/ only: the
# repository also holds ~500 MB of icons).
install_theme() {
    local src
    if [[ -f $HOME/.themes/$THEME_NAME/cinnamon/cinnamon.css ]]; then
        log "theme: $THEME_NAME present"
        return
    fi
    if ! command -v sassc >/dev/null; then
        warn "sassc is missing, theme $THEME_NAME not built"
        return
    fi
    log "theme: building $THEME_NAME"
    src=$(mktemp -d)
    git -C "$src" init -q
    git -C "$src" remote add origin https://github.com/Fausto-Korpsvart/Catppuccin-GTK-Theme.git
    git -C "$src" sparse-checkout set themes
    git -C "$src" fetch -q --depth 1 --filter=blob:none origin "$THEME_REF"
    git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD
    (cd "$src/themes" && ./install.sh -d "$HOME/.themes" -c dark >/dev/null)
    rm -rf "$src"
}

# Copy the applet configuration files. They are copies, not links: Cinnamon
# rewrites them by replacing the file, which would break a symlink.
install_applet_configs() {
    local src rel dst changed=0
    while IFS= read -r -d '' src; do
        rel=${src#"$REPO_DIR/cinnamon/spices/"}
        dst="$HOME/.config/cinnamon/spices/$rel"
        [[ -f $dst ]] && cmp -s "$src" "$dst" && continue
        if [[ -e $dst ]]; then
            mkdir -p "$BACKUP_DIR/.config/cinnamon/spices/$(dirname "$rel")"
            cp -p "$dst" "$BACKUP_DIR/.config/cinnamon/spices/$rel"
        fi
        mkdir -p "$(dirname "$dst")"
        cp "$src" "$dst"
        changed=$((changed + 1))
    done < <(find "$REPO_DIR/cinnamon/spices" -type f -name '*.json' -print0)
    if (( changed )); then
        log "applets: $changed configuration file(s) updated (previous ones in $BACKUP_DIR)"
    else
        log "applets: up to date"
    fi
}

# dconf needs the session bus of the graphical session, also over SSH.
ensure_session_bus() {
    local bus
    [[ -n ${DBUS_SESSION_BUS_ADDRESS:-} ]] && return 0
    bus="/run/user/$(id -u)/bus"
    [[ -S $bus ]] || return 1
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$bus"
}

# Apply cinnamon/dconf.ini merged with ~/.cinnamon.local.ini, in a single
# `dconf load` and only when a value differs.
apply_dconf() {
    local tmp section key value changed=()
    if ! command -v dconf >/dev/null; then
        warn "dconf is missing, Cinnamon settings not applied"
        return
    fi
    if ! ensure_session_bus; then
        warn "no D-Bus session bus, Cinnamon settings not applied"
        return
    fi
    tmp=$(mktemp -d)
    ini_to_pairs "$REPO_DIR/cinnamon/dconf.ini" > "$tmp/common"
    : > "$tmp/local"
    [[ -f $CINNAMON_LOCAL_INI ]] && ini_to_pairs "$CINNAMON_LOCAL_INI" > "$tmp/local"
    merge_pairs "$tmp/common" "$tmp/local" > "$tmp/merged"

    while IFS=$'\t' read -r section key value; do
        [[ $(dconf read "/$section/$key") == "$value" ]] || changed+=("/$section/$key")
    done < "$tmp/merged"

    if (( ${#changed[@]} == 0 )); then
        log "cinnamon settings: up to date"
    else
        mkdir -p "$BACKUP_DIR"
        dconf dump / > "$BACKUP_DIR/dconf.ini"
        pairs_to_ini < "$tmp/merged" | dconf load /
        log "cinnamon settings: ${#changed[@]} key(s) changed (previous dump in $BACKUP_DIR/dconf.ini)"
        printf '      %s\n' "${changed[@]}"
    fi
    rm -rf "$tmp"
}

set_login_shell() {
    local user zsh_path current
    user=$(id -un)
    zsh_path=$(command -v zsh)
    current=$(getent passwd "$user" | cut -d: -f7)
    if [[ $current == "$zsh_path" ]]; then
        log "login shell: already zsh"
        return
    fi
    log "login shell: $current -> $zsh_path"
    "${SUDO[@]}" chsh -s "$zsh_path" "$user"
}

main() {
    PROFILE=""
    while (( $# )); do
        case $1 in
            --headless) PROFILE=headless ;;
            --desktop) PROFILE=desktop ;;
            -h|--help) usage; exit 0 ;;
            *) usage >&2; exit 2 ;;
        esac
        shift
    done
    [[ -n $PROFILE ]] || PROFILE=$(detect_profile)
    command -v apt-get >/dev/null || die "only Debian-family systems are supported"
    log "profile: $PROFILE"

    install_packages
    check_requirements
    install_zsh_framework

    link_package zsh
    link_package git
    if [[ $PROFILE == desktop ]]; then
        link_package kitty
        link_package rofi
    fi

    link_debian_tool bat batcat
    link_debian_tool fd fdfind
    if [[ $PROFILE == desktop ]]; then
        install_fonts
        if has_cinnamon; then
            install_theme
            install_applet_configs
            apply_dconf
        else
            log "cinnamon: not installed, skipped"
        fi
    fi

    set_login_shell
    log "done (machine-specific settings go in ~/.zshrc.local and ~/.gitconfig.local)"
}

main "$@"
