#!/bin/sh
# Points pkgs/linux-busylinux at kernel.org's newest stable release, after
# checking the tarball's signature by Linus Torvalds or Greg Kroah-Hartman,
# whose keys are in .github/kernel-keys.gpg (from kernel.org's key directory;
# GitHub's runners often cannot reach that host).
# Prints the new version, or nothing when the recipe is current.
set -eu

# kernel.org's hosts sometimes stop answering for a while: wait and try again.
get() { curl -fsS --connect-timeout 30 --retry 5 --retry-delay 20 --retry-all-errors "$@"; }

R=pkgs/linux-busylinux
old=$(sed -n 's/^version=//p' $R/meta)
new=$(get https://www.kernel.org/releases.json | tr -d '\n' |
      sed -n 's/.*"latest_stable": *{ *"version": *"\([0-9.]*\)".*/\1/p')
[ -n "$new" ] || { echo "kernel.org lists no stable release" >&2; exit 1; }
[ "$new" != "$old" ] || exit 0

url=https://cdn.kernel.org/pub/linux/kernel/v${new%%.*}.x/linux-$new
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
get -o "$tmp/linux.tar.xz" "$url.tar.xz"
get -o "$tmp/linux.tar.sign" "$url.tar.sign"
cp .github/kernel-keys.gpg "$tmp/keys.gpg"
xz -dc "$tmp/linux.tar.xz" |
    gpgv --homedir "$tmp" --keyring "$tmp/keys.gpg" --status-fd 1 "$tmp/linux.tar.sign" - 2>/dev/null |
    grep -Eq '^\[GNUPG:\] VALIDSIG .* (ABAF11C65A2970B130ABE3C479BE3E4300411886|647F28654894E3BD457199BE38DBBDC86092693E)$' ||
    { echo "linux-$new.tar.xz: no good signature" >&2; exit 1; }

sed -i "s/^version=.*/version=$new/; s/^release=.*/release=0/" $R/meta
echo "$url.tar.xz" > $R/sources
echo "$(sha256sum "$tmp/linux.tar.xz" | cut -d' ' -f1)  linux-$new.tar.xz" > $R/sha256sums
echo "$new"
# A new series needs BORE's patch for it, from the address in its header.
series=$(echo "$new" | cut -d. -f1,2)
[ "$series" = "$(echo "$old" | cut -d. -f1,2)" ] ||
    echo "new series $series: replace $R/files/bore.patch" >&2
