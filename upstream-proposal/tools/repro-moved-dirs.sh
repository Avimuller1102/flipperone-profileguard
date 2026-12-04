#!/bin/sh
# repro-moved-dirs.sh CHECKOUT: does migrate-profile carry a directory the user renamed or removed?
#
# CHECKOUT is a flipperos-btrfs-tools tree. Its migrate-profile runs from a copy whose
# /usr/lib/flipper-* paths point into that tree, so nothing gets installed. Needs root,
# btrfs-progs, rsync and git. Everything happens on a 1 GiB image file in a fresh temporary
# directory, loop-mounted there, then unmounted and deleted; no other filesystem is touched.
#
# Two cases, each on a fresh layout: an old _stock with opt/app/{a,b,c}.conf and opt/app/sub/,
# a profile made from it, a newer _stock (only b.conf differs), and the profile migrated onto it.
#   rename  the user renames opt/app to opt/app-renamed and edits b.conf in it
#   rm      the user deletes opt/app with rm -rf
set -eu
[ $# -eq 1 ] || { echo "usage: $0 FLIPPEROS-BTRFS-TOOLS-CHECKOUT" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "error: needs root (loop mount)" >&2; exit 1; }
for c in btrfs mkfs.btrfs losetup rsync git; do
    command -v "$c" >/dev/null || { echo "error: needs $c" >&2; exit 1; }
done
R=$(CDPATH='' cd -- "$1" && pwd)
[ -r "$R/scripts/migrate-profile" ] || { echo "error: $R/scripts/migrate-profile not found" >&2; exit 1; }

T=$(mktemp -d)
LOOP=""
# shellcheck disable=SC2317 # run by the trap below
cleanup() {
    cd /
    while umount "$T/top" 2>/dev/null; do :; done
    [ -z "$LOOP" ] || losetup -d "$LOOP" 2>/dev/null || true
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
mkdir "$T/lib" "$T/top"
for f in "$R"/libs/*; do sed "s|/usr/lib/flipper-|$T/lib/flipper-|g" "$f" > "$T/lib/${f##*/}"; done
sed "s|/usr/lib/flipper-|$T/lib/flipper-|g" "$R/scripts/migrate-profile" > "$T/migrate-profile"
truncate -s 1G "$T/img"
mkfs.btrfs -q "$T/img"
LOOP=$(losetup -f --show "$T/img")

mkroot() { # mkroot DIR BUILD
    mkdir -p "$1/etc" "$1/opt/app/sub" "$1/var/lib/dpkg"
    printf 'root:x:0:0:root:/root:/bin/sh\n' > "$1/etc/passwd"
    printf 'root:*:1:0:99999:7:::\n' > "$1/etc/shadow"
    printf 'root:x:0:\n' > "$1/etc/group"
    printf 'root:*::\n' > "$1/etc/gshadow"
    printf 'origin_stock_name=@Desktop_%s_stock\n' "$2" > "$1/etc/profile_origin"
    : > "$1/var/lib/dpkg/status"
    printf 'a\n' > "$1/opt/app/a.conf"
    printf 'b from build %s\n' "$2" > "$1/opt/app/b.conf"
    printf 'c\n' > "$1/opt/app/c.conf"
    printf 'x\n' > "$1/opt/app/sub/x.conf"
}
layout() {
    mount "$LOOP" "$T/top"
    for s in "$T"/top/@snapshots/* "$T"/top/@stock-snapshots/* "$T"/top/@*; do
        [ -e "$s" ] || continue
        btrfs property set -ts "$s" ro false 2>/dev/null || true
    done
    for s in "$T"/top/@snapshots/* "$T"/top/@stock-snapshots/* "$T"/top/@*; do
        [ -e "$s" ] || continue
        btrfs subvolume delete "$s" >/dev/null 2>&1 || true
    done
    btrfs subvolume create "$T/top/@snapshots" >/dev/null
    btrfs subvolume create "$T/top/@stock-snapshots" >/dev/null
    for b in 1 2; do
        btrfs subvolume create "$T/top/@tmp" >/dev/null
        mkroot "$T/top/@tmp" "$b"
        btrfs subvolume snapshot -r "$T/top/@tmp" "$T/top/@stock-snapshots/@Desktop_${b}_stock" >/dev/null
        btrfs subvolume delete "$T/top/@tmp" >/dev/null
    done
    btrfs subvolume snapshot "$T/top/@stock-snapshots/@Desktop_1_stock" "$T/top/@Desktop" >/dev/null
    btrfs subvolume snapshot "$T/top/@stock-snapshots/@Desktop_2_stock" "$T/top/@Desktop-new" >/dev/null
}
migrate() {
    umount "$T/top"
    sh "$T/migrate-profile" -a -y --keep-identity --no-packages -d "$LOOP" @Desktop @Desktop-new \
        > "$T/log" 2>&1 || { cat "$T/log" >&2; echo "error: migrate-profile failed" >&2; exit 1; }
    mount "$LOOP" "$T/top"
}
fail=0
ck() { # ck <what> <test...>
    _w=$1; shift
    if "$@"; then echo "PASS $_w"; else echo "FAIL $_w"; fail=1; fi
}
N=$T/top/@Desktop-new

layout
printf 'mine\n' > "$T/top/@Desktop/opt/app/b.conf"
mv "$T/top/@Desktop/opt/app" "$T/top/@Desktop/opt/app-renamed"
migrate
ck "rename: a.conf the user left alone is in the renamed directory" test -f "$N/opt/app-renamed/a.conf"
ck "rename: c.conf the user left alone is in the renamed directory" test -f "$N/opt/app-renamed/c.conf"
ck "rename: sub/x.conf is in the renamed directory" test -f "$N/opt/app-renamed/sub/x.conf"
ck "rename: the user's b.conf is in the renamed directory" grep -qx mine "$N/opt/app-renamed/b.conf"
ck "rename: a.conf is gone from the old name" test ! -e "$N/opt/app/a.conf"
umount "$T/top"

layout
rm -rf "$T/top/@Desktop/opt/app"
migrate
ck "rm: a.conf the user deleted stays deleted" test ! -e "$N/opt/app/a.conf"
ck "rm: sub/ the user deleted stays deleted" test ! -e "$N/opt/app/sub"
umount "$T/top"

[ "$fail" = 0 ] && echo "all moved-directory checks pass"
exit "$fail"
