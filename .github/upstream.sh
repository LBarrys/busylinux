#!/bin/sh
# Prints one line for each source in pkgs/*/sources that upstream has a newer
# release of: "recipe: what current -> latest". Sources it cannot check are
# listed after "unchecked:". The kernel is left to kernel.yml.
set -u
cd "$(dirname "$0")/.." || exit 1

# Each URL is fetched once per run, with a retry: several sources share one.
cache=$(mktemp -d)
trap 'rm -rf "$cache"' EXIT
fetch() {
    k=$cache/$(echo "$1" | md5sum | cut -c1-16)
    [ -f "$k" ] || curl -fsSL --retry 2 --max-time 60 "$1" > "$k" 2>/dev/null || { rm -f "$k"; return 1; }
    cat "$k"
}
# Release tags only: digits and dots, with an optional leading v.
release() { grep -E '^v?[0-9]+(\.[0-9]+)*$'; }
# tags URL: a git repository's release tags.
tags() {
    k=$cache/$(echo "$1" | md5sum | cut -c1-16)
    [ -f "$k" ] || git ls-remote --tags --refs "$1" > "$k" 2>/dev/null || { rm -f "$k"; return 1; }
    sed 's|.*refs/tags/||' "$k" | release
}
# newest: the highest version on stdin.
newest() { sort -V | tail -n 1; }
# listing URL PREFIX SUFFIX: the versions in a directory listing's file names.
listing() {
    fetch "$1" | grep -oE "$2[0-9][0-9.]*$3" | sed "s|^$2||; s|$3\$||" | sort -u
}
norm() { echo "${1#v}"; }

out='' unchecked=''
report() {   # recipe what current latest
    [ -n "$4" ] || { unchecked="$unchecked $1:$2"; return; }
    [ "$(norm "$3")" = "$(norm "$4")" ] && return
    # Only newer, never a tag that merely sorts differently.
    [ "$(printf '%s\n%s\n' "$(norm "$3")" "$(norm "$4")" | newest)" = "$(norm "$4")" ] || return
    out="$out$1: $2 $3 -> $4
"
}

for f in pkgs/*/sources; do
    r=${f#pkgs/} r=${r%/sources}
    while read -r src _; do
        case $src in ''|'#'*) continue ;; esac
        case $src in
            git+*)
                url=${src#git+} cur=${url##*#} url=${url%#*}
                report "$r" "${url##*/}" "$cur" "$(tags "$url" | newest)" ;;
            https://github.com/*/releases/download/*)
                p=${src#https://github.com/} repo=$(echo "$p" | cut -d/ -f1-2)
                cur=$(echo "$p" | cut -d/ -f5)
                report "$r" "${repo#*/}" "$cur" "$(tags "https://github.com/$repo" | newest)" ;;
            https://codeberg.org/*/archive/*)
                p=${src#https://codeberg.org/} repo=$(echo "$p" | cut -d/ -f1-2)
                cur=${p##*/} cur=${cur%.tar.gz}
                report "$r" "${repo#*/}" "$cur" "$(tags "https://codeberg.org/$repo.git" | newest)" ;;
            https://cdn.kernel.org/*)
                ;;   # kernel.yml bumps the kernel every week
            https://busybox.net/downloads/busybox-*)
                cur=${src##*/busybox-} cur=${cur%.tar.bz2}
                report "$r" busybox "$cur" "$(listing https://busybox.net/downloads/ busybox- '\.tar\.bz2' | newest)" ;;
            https://netfilter.org/projects/nftables/files/*)
                cur=${src##*/nftables-} cur=${cur%.tar.xz}
                report "$r" nftables "$cur" "$(tags https://git.netfilter.org/nftables | newest)" ;;
            https://registry.npmjs.org/*)
                p=${src#https://registry.npmjs.org/} pkg=${p%%/-/*}
                cur=${src##*-} cur=${cur%.tgz}
                latest=$(fetch "https://registry.npmjs.org/$pkg/latest" |
                    sed -n 's/.*"version":"\([^"]*\)".*/\1/p' | head -n 1)
                report "$r" "${pkg##*/}" "$cur" "$latest" ;;
            https://download.kde.org/stable/plasma/*)
                cur=$(echo "$src" | cut -d/ -f6)
                report "$r" "plasma ($(echo "${src##*/}" | sed 's/-[0-9].*//'))" "$cur" \
                    "$(listing https://download.kde.org/stable/plasma/ 'href="' '/"' | release | newest)" ;;
            https://ftp.mozilla.org/pub/firefox/releases/*)
                cur=$(echo "$src" | cut -d/ -f7)
                report "$r" firefox "$cur" "$(fetch https://product-details.mozilla.org/1.0/firefox_versions.json |
                    sed -n 's/.*"LATEST_FIREFOX_VERSION": *"\([^"]*\)".*/\1/p')" ;;
            https://ftp.gnu.org/gnu/unifont/*)
                cur=$(echo "$src" | cut -d/ -f6) cur=${cur#unifont-}
                report "$r" unifont "$cur" "$(listing https://ftp.gnu.org/gnu/unifont/ 'unifont-' '/' | release | newest)" ;;
            *)
                unchecked="$unchecked $r:${src##*/}" ;;
        esac
    done < "$f"
done

printf '%s' "$out" | sort -u
[ -z "$unchecked" ] || echo "unchecked: $(echo "$unchecked" | tr ' ' '\n' | sort -u | tr '\n' ' ')"
