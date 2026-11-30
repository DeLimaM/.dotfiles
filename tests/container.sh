#!/usr/bin/env bash
# Runs inside a throwaway Debian-family container, as root, with the repository
# mounted read-only at /src. Installs twice as an unprivileged user and checks
# the result.
#
# Usage: container.sh <headless|desktop> [fresh|existing]
#   fresh:    nothing configured yet (new machine)
#   existing: Oh My Zsh and plugins already cloned from master, and existing
#             .gitconfig / kitty.conf (machine set up by hand before)
set -euo pipefail

PROFILE=${1:?usage: container.sh <headless|desktop> [fresh|existing]}
STATE=${2:-fresh}
USER_NAME=tester
USER_HOME=/home/$USER_NAME
REPO=$USER_HOME/.dotfiles
FAILURES=0

pass() { printf 'ok   %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; FAILURES=$((FAILURES + 1)); }
check() {
    local desc=$1; shift
    if "$@"; then pass "$desc"; else fail "$desc"; fi
}
as_user() { sudo -u "$USER_NAME" -H env -C "$USER_HOME" "$@"; }

# --- Fresh machine: only sudo and git, as after a minimal install ------------
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq sudo git >/dev/null
useradd -m -s /bin/bash "$USER_NAME"
echo "$USER_NAME ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$USER_NAME
cp -a /src "$REPO"
chown -R "$USER_NAME:" "$REPO"
# A pre-existing file that the install must back up, not overwrite.
echo '# pre-existing zshrc' > "$USER_HOME/.zshrc"
chown "$USER_NAME:" "$USER_HOME/.zshrc"

if [[ $STATE == existing ]]; then
    as_user git clone -q --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$USER_HOME/.oh-my-zsh"
    as_user git clone -q --depth 1 https://github.com/zsh-users/zsh-autosuggestions.git \
        "$USER_HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions"
    as_user git config --file "$USER_HOME/.gitconfig" user.name 'pre-existing gitconfig'
    as_user mkdir -p "$USER_HOME/.config/kitty"
    as_user bash -c "echo '# pre-existing kitty.conf' > $USER_HOME/.config/kitty/kitty.conf"
fi

# --- First run ---------------------------------------------------------------
as_user "$REPO/install.sh" "--$PROFILE"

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
else
    check "kitty not linked on headless" test ! -L "$USER_HOME/.config/kitty/kitty.conf"
fi

backed_up() { grep -rqs "$2" "$USER_HOME"/.dotfiles-backup/*/"$1"; }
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
second=$(as_user "$REPO/install.sh" "--$PROFILE" 2>&1)
check "second run succeeds without backups or installs" \
    bash -c "! grep -qE 'backed up|installing|checking out|login shell: /' <<<\"\$1\"" _ "$second"
check "only one backup directory" \
    bash -c "[[ \$(ls -d $USER_HOME/.dotfiles-backup/*/ | wc -l) -eq 1 ]]"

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
