#!/usr/bin/env bash
# Runs inside a throwaway Debian-family container, as root, with the repository
# mounted read-only at /src. Installs twice as an unprivileged user and checks
# the result.
#
# Usage: container.sh <headless|desktop> [fresh|existing]
#   fresh:    nothing configured yet (new machine)
#   existing: Oh My Zsh and plugins already cloned from master, and existing
#             .gitconfig / kitty.conf / applet config / ~/.cinnamon.local.ini
#             (machine set up by hand before)
# The desktop profile runs as a Cinnamon machine: a stub `cinnamon` command
# triggers detection and dbus-run-session provides the session bus for dconf.
set -euo pipefail

PROFILE=${1:?usage: container.sh <headless|desktop> [fresh|existing]}
STATE=${2:-fresh}
USER_NAME=tester
USER_HOME=/home/$USER_NAME
REPO=$USER_HOME/.dotfiles
THEME=Catppuccin-Dark
FAILURES=0

pass() { printf 'ok   %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; FAILURES=$((FAILURES + 1)); }
check() {
    local desc=$1; shift
    if "$@"; then pass "$desc"; else fail "$desc"; fi
}
as_user() { sudo -u "$USER_NAME" -H env -C "$USER_HOME" "$@"; }
# Same, inside a D-Bus session on desktop (needed by dconf).
as_user_bus() {
    if [[ $PROFILE == desktop ]]; then as_user dbus-run-session -- "$@"; else as_user "$@"; fi
}

# --- Fresh machine: only sudo and git, as after a minimal install ------------
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq sudo git >/dev/null
if [[ $PROFILE == desktop ]]; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq dbus >/dev/null
    printf '#!/bin/sh\nexit 0\n' > /usr/local/bin/cinnamon
    chmod +x /usr/local/bin/cinnamon
fi
useradd -m -s /bin/bash "$USER_NAME"
echo "$USER_NAME ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$USER_NAME
cp -a /src "$REPO"
chown -R "$USER_NAME:" "$REPO"
# A pre-existing file that the install must back up, not overwrite.
echo '# pre-existing zshrc' > "$USER_HOME/.zshrc"
chown "$USER_NAME:" "$USER_HOME/.zshrc"
# An absolute symlink in $HOME, as Steam creates (~/.steampid): stow 2.3.1
# reports a "BUG in find_stowed_path" for it when unstowing.
as_user mkdir -p "$USER_HOME/.steam"
as_user touch "$USER_HOME/.steam/steam.pid"
as_user ln -s "$USER_HOME/.steam/steam.pid" "$USER_HOME/.steampid"

if [[ $STATE == existing ]]; then
    as_user git clone -q --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$USER_HOME/.oh-my-zsh"
    as_user git clone -q --depth 1 https://github.com/zsh-users/zsh-autosuggestions.git \
        "$USER_HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions"
    as_user git config --file "$USER_HOME/.gitconfig" user.name 'pre-existing gitconfig'
    as_user mkdir -p "$USER_HOME/.config/kitty"
    as_user bash -c "echo '# pre-existing kitty.conf' > $USER_HOME/.config/kitty/kitty.conf"
    as_user mkdir -p "$USER_HOME/.config/cinnamon/spices/menu@cinnamon.org"
    as_user bash -c "echo '{\"pre-existing\": true}' > $USER_HOME/.config/cinnamon/spices/menu@cinnamon.org/35.json"
    as_user bash -c "printf '[org/cinnamon]\nalttab-switcher-style=%s\n' \"'coverflow'\" > $USER_HOME/.cinnamon.local.ini"
fi

# --- First run ---------------------------------------------------------------
first=$(as_user_bus "$REPO/install.sh" "--$PROFILE" 2>&1) || { printf '%s\n' "$first"; exit 1; }
printf '%s\n' "$first"
check "no stow warning about absolute symlinks in \$HOME" \
    bash -c "! grep -q 'BUG in' <<<\"\$1\"" _ "$first"
check "unrelated absolute symlink left alone" \
    test "$(readlink "$USER_HOME/.steampid")" = "$USER_HOME/.steam/steam.pid"

backed_up() { grep -rqs "$2" "$USER_HOME"/.dotfiles-backup/*/"$1"; }
links_to() { [[ $(readlink -f "$USER_HOME/$1") == "$REPO/$2" ]]; }
check ".zshrc linked" links_to .zshrc zsh/.zshrc
check ".p10k.zsh linked" links_to .p10k.zsh zsh/.p10k.zsh
check ".gitconfig linked" links_to .gitconfig git/.gitconfig
check ".config/git/ignore linked" links_to .config/git/ignore git/.config/git/ignore
check ".config/git is a real directory (no folding)" test -d "$USER_HOME/.config/git" -a ! -L "$USER_HOME/.config/git"
check "previous .zshrc backed up" \
    bash -c "grep -rqs 'pre-existing zshrc' $USER_HOME/.dotfiles-backup/*/.zshrc"

pinned() {
    local var=$1 dir=$2 ref
    ref=$(sed -n "s/^$var=\([0-9a-f]*\).*/\1/p" "$REPO/install.sh")
    [[ -n $ref && $(as_user git -C "$dir" rev-parse HEAD) == "$ref" ]]
}
custom=$USER_HOME/.oh-my-zsh/custom
check "oh-my-zsh cloned" test -f "$USER_HOME/.oh-my-zsh/oh-my-zsh.sh"
check "powerlevel10k pinned" pinned P10K_REF "$custom/themes/powerlevel10k"
check "zsh-autosuggestions pinned" pinned AUTOSUGGESTIONS_REF "$custom/plugins/zsh-autosuggestions"
check "zsh-syntax-highlighting pinned" pinned SYNTAX_HIGHLIGHTING_REF "$custom/plugins/zsh-syntax-highlighting"

check "login shell is zsh" bash -c "[[ \$(getent passwd $USER_NAME | cut -d: -f7) == \$(command -v zsh) ]]"
for tool in rg fzf eza jq stow; do
    check "$tool installed" bash -c "command -v $tool >/dev/null"
done
check "bat available as bat" test -x "$USER_HOME/.local/bin/bat"
check "fd available as fd" test -x "$USER_HOME/.local/bin/fd"

zsh_out=$(as_user env TERM=xterm-256color POWERLEVEL9K_DISABLE_GITSTATUS=true \
    zsh -i -c 'whence -w dot ll; print -r -- ZSH_OK' 2>&1 || true)
check "interactive zsh starts and defines dot/ll" \
    bash -c "grep -q 'dot: function' <<<\"\$1\" && grep -q 'll: alias' <<<\"\$1\" && grep -q ZSH_OK <<<\"\$1\"" _ "$zsh_out"
check "no error printed by zsh startup" \
    bash -c "! grep -qiE 'not found|no such file|error' <<<\"\$1\"" _ "$zsh_out"

if [[ $PROFILE == desktop ]]; then
    check "kitty.conf linked" links_to .config/kitty/kitty.conf kitty/.config/kitty/kitty.conf
    check "kitty theme linked" links_to .config/kitty/themes/mocha.conf kitty/.config/kitty/themes/mocha.conf
    check "4 MesloLGS NF fonts installed" \
        bash -c "[[ \$(ls $USER_HOME/.local/share/fonts/MesloLGS*.ttf | wc -l) -eq 4 ]]"
    check "rofi config linked" links_to .config/rofi/config.rasi rofi/.config/rofi/config.rasi

    dconf_read() { as_user_bus dconf read "$1"; }
    check "theme $THEME built" test -f "$USER_HOME/.themes/$THEME/cinnamon/cinnamon.css"
    check "theme set in dconf" bash -c "[[ \$1 == \"'$THEME'\" ]]" _ "$(dconf_read /org/cinnamon/theme/name)"
    check "panels set in dconf" bash -c "[[ -n \$1 ]]" _ "$(dconf_read /org/cinnamon/enabled-applets)"
    if [[ $STATE == existing ]]; then
        expected_alttab="'coverflow'"
    else
        expected_alttab="$(sed -n 's/^alttab-switcher-style=//p' "$REPO/cinnamon/dconf.ini")"
    fi
    check "alt-tab style from ${STATE/fresh/repo}${STATE/existing/ (local override)}" \
        bash -c "[[ \$1 == \"\$2\" ]]" _ "$(dconf_read /org/cinnamon/alttab-switcher-style)" "$expected_alttab"
    check "applet configs copied" \
        diff -rq "$REPO/cinnamon/spices" "$USER_HOME/.config/cinnamon/spices"
    if [[ $STATE == existing ]]; then
        check "previous applet config backed up" \
            backed_up .config/cinnamon/spices/menu@cinnamon.org/35.json 'pre-existing'
    fi
else
    check "kitty not linked on headless" test ! -L "$USER_HOME/.config/kitty/kitty.conf"
fi

if [[ $STATE == existing ]]; then
    check "previous .gitconfig backed up" backed_up .gitconfig 'pre-existing gitconfig'
    if [[ $PROFILE == desktop ]]; then
        check "previous kitty.conf backed up" backed_up .config/kitty/kitty.conf 'pre-existing kitty.conf'
    else
        check "kitty.conf left alone on headless" \
            grep -q 'pre-existing kitty.conf' "$USER_HOME/.config/kitty/kitty.conf"
    fi
fi

# --- Second run: must change nothing ------------------------------------------
second=$(as_user_bus "$REPO/install.sh" "--$PROFILE" 2>&1)
printf '%s\n' "$second" | sed 's/^/  2nd run | /'
check "second run succeeds without backups or installs" \
    bash -c "! grep -qE 'backed up|installing|checking out|login shell: /|building|file\\(s\\) updated|key\\(s\\) changed|^==> linked ~|BUG in' <<<\"\$1\"" _ "$second"
check "only one backup directory" \
    bash -c "[[ \$(ls -d $USER_HOME/.dotfiles-backup/*/ | wc -l) -eq 1 ]]"

# --- Export round trip: exporting what was applied gives back the repository --
if [[ $PROFILE == desktop ]]; then
    cp -a "$REPO/cinnamon" /tmp/cinnamon-before
    as_user_bus "$REPO/cinnamon/export.sh" >/dev/null
    check "export after install reproduces cinnamon/ exactly" \
        diff -r /tmp/cinnamon-before "$REPO/cinnamon"
fi

# --- Machine-specific overrides ----------------------------------------------
echo 'alias local_override_ok="true"' > "$USER_HOME/.zshrc.local"
chown "$USER_NAME:" "$USER_HOME/.zshrc.local"
check ".zshrc.local is sourced" \
    as_user env TERM=xterm-256color POWERLEVEL9K_DISABLE_GITSTATUS=true zsh -i -c 'whence local_override_ok >/dev/null'

if (( FAILURES )); then
    printf '\n%d check(s) failed\n' "$FAILURES"
    exit 1
fi
printf '\nall checks passed (%s, %s)\n' "$PROFILE" "$STATE"
