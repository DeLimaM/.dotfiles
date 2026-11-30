#!/usr/bin/env bash
# Capture the current Cinnamon settings into the repository:
#   cinnamon/dconf.ini   dconf settings selected by cinnamon/filter.conf
#   cinnamon/spices/     configuration of the enabled panel applets
#
# Keys set in ~/.cinnamon.local.ini are machine-specific: their shared value
# already in cinnamon/dconf.ini is kept as is.
# Review the result with `dot diff` before committing.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=cinnamon/lib.sh
source "$DIR/lib.sh"

LOCAL_INI="$HOME/.cinnamon.local.ini"
SPICES_DIR="$HOME/.config/cinnamon/spices"

command -v dconf >/dev/null || { echo "error: dconf is not installed" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

: > "$tmp/local.pairs"
[[ -f $LOCAL_INI ]] && ini_to_pairs "$LOCAL_INI" > "$tmp/local.pairs"
: > "$tmp/shared.pairs"
[[ -f $DIR/dconf.ini ]] && ini_to_pairs "$DIR/dconf.ini" > "$tmp/shared.pairs"

dconf dump / | ini_to_pairs | filter_pairs "$DIR/filter.conf" |
    keep_shared_values "$tmp/local.pairs" "$tmp/shared.pairs" > "$tmp/common.pairs"
pairs_to_ini < "$tmp/common.pairs" > "$DIR/dconf.ini"
echo "wrote cinnamon/dconf.ini ($(wc -l < "$tmp/common.pairs") settings)"

rm -rf "$DIR/spices"
count=0
while IFS= read -r rel; do
    [[ -f $SPICES_DIR/$rel ]] || continue
    mkdir -p "$DIR/spices/$(dirname "$rel")"
    cp "$SPICES_DIR/$rel" "$DIR/spices/$rel"
    count=$((count + 1))
done < <(applet_files < "$tmp/common.pairs")
echo "wrote cinnamon/spices/ ($count applet files)"
