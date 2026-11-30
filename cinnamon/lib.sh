# shellcheck shell=bash
# Helpers shared by install.sh and cinnamon/export.sh to handle dconf dumps.
#
# A "pair" is one line: <section> TAB <key> TAB <value>, where <section> is the
# dconf path relative to / (as in `dconf dump /`) and <value> is in GVariant
# text format.

# Turn a dconf ini file (dconf dump / format) into pairs.
ini_to_pairs() {
    awk '
        /^\[.*\]$/ { section = substr($0, 2, length($0) - 2); next }
        /^[[:space:]]*(#|$)/ { next }
        {
            eq = index($0, "=")
            if (eq == 0 || section == "") next
            printf "%s\t%s\t%s\n", section, substr($0, 1, eq - 1), substr($0, eq + 1)
        }
    ' "$@"
}

# Turn pairs into a dconf ini file, one block per section in order of appearance.
pairs_to_ini() {
    awk -F'\t' '
        {
            if (!($1 in seen)) { seen[$1] = 1; order[++n] = $1 }
            body[$1] = body[$1] $2 "=" substr($0, length($1) + length($2) + 3) "\n"
        }
        END {
            for (i = 1; i <= n; i++) {
                if (i > 1) print ""
                print "[" order[i] "]"
                printf "%s", body[order[i]]
            }
        }
    '
}

# Merge pair streams given as files: for a (section, key) set several times,
# the last file wins. Order of first appearance is kept.
merge_pairs() {
    awk -F'\t' '
        {
            k = $1 FS $2
            if (!(k in value)) order[++n] = k
            value[k] = substr($0, length($1) + length($2) + 3)
        }
        END { for (i = 1; i <= n; i++) print order[i] FS value[order[i]] }
    ' "$@"
}

# Keep the pairs selected by a filter.conf file ($1), read from stdin.
filter_pairs() {
    awk -F'\t' -v rules="$1" '
        BEGIN {
            while ((getline line < rules) > 0) {
                sub(/#.*/, "", line)
                if (split(line, f, /[[:space:]]+/) < 2) continue
                # split() on leading spaces gives an empty first field
                if (f[1] == "") { f[1] = f[2]; f[2] = f[3]; f[3] = f[4] }
                if (f[1] != "include" && f[1] != "exclude") continue
                nrules++
                kind[nrules] = f[1]; sect[nrules] = f[2]; key[nrules] = f[3]
            }
        }
        function matches(i, s, k) {
            if (!(s == sect[i] || index(s, sect[i] "/") == 1)) return 0
            return key[i] == "" || key[i] == k
        }
        {
            inc = 0; exc = 0
            for (i = 1; i <= nrules; i++) {
                if (!matches(i, $1, $2)) continue
                if (kind[i] == "include") inc = 1; else exc = 1
            }
            if (inc && !exc) print
        }
    '
}

# For the pairs of stdin whose (section, key) is set in the pair file $1
# (machine-specific overrides), use the value from the pair file $2 (the
# repository) instead, or drop the pair if $2 does not set it.
keep_shared_values() {
    # FILENAME, not NR == FNR: the latter breaks when a file is empty.
    awk -F'\t' '
        FILENAME == ARGV[1] { local[$1 FS $2] = 1; next }
        FILENAME == ARGV[2] { shared[$1 FS $2] = substr($0, length($1) + length($2) + 3); next }
        {
            k = $1 FS $2
            if (!(k in local)) print
            else if (k in shared) print $1 FS $2 FS shared[k]
        }
    ' "$1" "$2" -
}

# Applet configuration files referenced by the enabled-applets value of a pair
# stream (stdin), as paths relative to ~/.config/cinnamon/spices.
applet_files() {
    awk -F'\t' '$1 == "org/cinnamon" && $2 == "enabled-applets" { print $3 }' |
        grep -o "'[^']*'" | tr -d "'" |
        awk -F: 'NF >= 5 { print $4 "/" $5 ".json"; print $4 "/" $4 ".json" }' |
        sort -u
}
