#!/bin/sh
# Builds this repository's packages and a BusyLinux root file system from
# Alpine edge, inside the builder container. See the README.
set -eu

# Alpine's own CDN, which has new packages as soon as they are built.
ALPINE_MIRROR=${ALPINE_MIRROR:-https://cdn.alpinelinux.org}
PACKAGES=${PACKAGES:-}
BASE="alpine-baselayout alpine-keys apk-tools busybox busybox-binsh
      doas e2fsprogs mdev-conf mdevd musl-utils amd-ucode nftables@busylinux busybox-runit@busylinux limine-efi-x86_64
      linux-busylinux@busylinux busylinux-init@busylinux"

PKGS=/usr/local/share/busylinux/pkgs
CACHE=/build/cache OUT=/build/out WORK=/build/work ROOT=/build/rootfs
SRC=$CACHE/sources REPO=$CACHE/packages/x86_64 KEY=$CACHE/keys/busylinux.rsa
LOCAL=/var/lib/busylinux/repo
export VM_SUPPORT=${VM_SUPPORT:-0} MENUCONFIG=${MENUCONFIG:-0}
# shellcheck source=tools/lib.sh
. /usr/local/share/busylinux/lib.sh

# Everything a package is built from; a change rebuilds it.
stamp() {
    { (cd "$PKGS/$1" && find . -type f | LC_ALL=C sort | xargs sha256sum)
      cat /usr/local/share/busylinux/lib.sh /etc/alpine-release
      echo "VM_SUPPORT=$VM_SUPPORT"; } | sha256sum | cut -d' ' -f1
}

mkdir -p "$CACHE/keys/pub" "$CACHE/stamps" "$OUT" "$REPO" "$WORK"
new_key "$CACHE/keys/pub"
cp "$CACHE/keys/pub/busylinux.rsa.pub" /etc/apk/keys/

keep=''
for r in $(recipes); do
    # options="manual": built on the machine only, when named (update.sh firefox).
    case " $(field "$r" options) " in *" manual "*) log "$r: manual, skipped"; continue ;; esac
    pkgver=$(field "$r" version)-r$(field "$r" release)
    keep="$keep $r-$pkgver.apk"
    s="$pkgver $(stamp "$r")"
    if [ -f "$REPO/$r-$pkgver.apk" ] && [ "$(cat "$CACHE/stamps/$r" 2>/dev/null)" = "$s" ]; then
        log "$r $pkgver: cached"
    elif [ -f "/build/prebuilt/$r.apk" ]; then
        # Built by an earlier run from the same recipe (CI), signed with that
        # run's key: sign it again with this one. adbsign exits 0 on errors.
        log "$r $pkgver: prebuilt"
        cp "/build/prebuilt/$r.apk" "$REPO/$r-$pkgver.apk"
        apk adbsign --allow-untrusted --reset-signatures --sign-key "$KEY" "$REPO/$r-$pkgver.apk"
        apk verify "$REPO/$r-$pkgver.apk" > /dev/null || die "$r: could not sign the prebuilt package"
        echo "$s" > "$CACHE/stamps/$r"
    else
        build_pkg "$r" "$(field "$r" release)"
        echo "$s" > "$CACHE/stamps/$r"
    fi
done
for f in "$REPO"/*.apk "$SRC"/*; do
    case " $keep $(cat "$PKGS"/*/sha256sums | awk '{print $2}' | tr '\n' ' ') " in
        *" ${f##*/} "*) ;;
        *) rm -f "$f" ;;
    esac
done
index

log "Installing the image from Alpine edge"
rm -rf "$ROOT"
mkdir -p "$ROOT/etc/apk/keys" "$ROOT$LOCAL"
cp /etc/apk/keys/* "$ROOT/etc/apk/keys/"
cp -R "$REPO" "$ROOT$LOCAL/"
repos() {
    printf '%s\n' "v3 @busylinux $1" "$ALPINE_MIRROR/edge/main" \
        "$ALPINE_MIRROR/edge/community" "@testing $ALPINE_MIRROR/edge/testing"
}
repos "${REPO%/*}" > "$WORK/repositories"
# shellcheck disable=SC2086
apk --root "$ROOT" --repositories-file "$WORK/repositories" add --initdb -q $BASE $PACKAGES
repos "$LOCAL" > "$ROOT/etc/apk/repositories"
sed -i 's/^root:[^:]*:/root::/' "$ROOT/etc/shadow"
[ -x "$ROOT/sbin/init" ] || die "the image has no /sbin/init"

log "rootfs.tar.gz"
tar -C "$ROOT" -czf "$OUT/rootfs.tar.gz" .
[ -z "${HOST_UID:-}" ] || chown "$HOST_UID:${HOST_GID:-$HOST_UID}" "$OUT/rootfs.tar.gz"
info "$(du -sh "$ROOT" | cut -f1) installed, $(apk --root "$ROOT" list -I | wc -l) packages"
