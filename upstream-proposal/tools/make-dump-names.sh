#!/bin/sh
# make-dump-names.sh OUTFILE: write the `btrfs receive --dump` of a profile whose files have
# awkward names, made on a throwaway btrfs filesystem. The lines in tests/dump-names.sh were
# taken from this output (btrfs-progs 6.6.3).
#
# Needs root, btrfs-progs and loop devices. Everything happens inside a fresh temporary
# directory: a 300 MiB image file, loop-mounted there, then unmounted and deleted. No existing
# filesystem or subvolume is touched.
set -eu
[ $# -eq 1 ] || { echo "usage: $0 OUTFILE" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "error: needs root (mount -o loop)" >&2; exit 1; }
for c in btrfs mkfs.btrfs; do
    command -v "$c" >/dev/null || { echo "error: needs btrfs-progs ($c)" >&2; exit 1; }
done
out=$(realpath -m "$1")

T=$(mktemp -d)
cleanup() { umount "$T/mnt" 2>/dev/null || true; rm -rf "$T"; }
trap cleanup EXIT INT TERM
truncate -s 300M "$T/img"
mkfs.btrfs -q "$T/img"
mkdir "$T/mnt"
mount -o loop "$T/img" "$T/mnt"
cd "$T/mnt"

d=etc/NetworkManager/system-connections
btrfs subvolume create @base >/dev/null
mkdir -p "@base/$d"
echo x > "@base/$d/old net.nmconnection"
echo y > @base/etc/plain
btrfs subvolume snapshot -r @base @base_stock >/dev/null
btrfs subvolume snapshot @base_stock @prof >/dev/null

P="@prof/$d"
echo a > "$P/Home WiFi.nmconnection"
echo b > "$P/Дом.nmconnection"
echo c > "$P/café wifi.nmconnection"
echo d > "$P/back\\slash.nmconnection"
printf e > "$P/$(printf 'tab\there')"
printf f > "$P/$(printf 'new\nline')"
echo g > "$P/x dest=y"
echo h > "$P/ lead and trail "
mv "$P/old net.nmconnection" "$P/renamed é.nmconnection"
rm @prof/etc/plain
ln -s "target with space" "$P/link name"
printf i > "$P/$(printf 'esc\033bell\007')"
printf j > "$P/$(printf 'ctl\001del\177')"
printf k > "$P/ends with\\"
printf l > "$P/back\\ space"
mkdir "$P/dir with space"
printf m > "$P/dir with space/inner é"
printf n > "$P/eq=sign;semi'quote\"dq"
btrfs subvolume snapshot -r @prof @prof_snap >/dev/null

btrfs send -q --no-data -p @base_stock @prof_snap -f "$T/stream"
btrfs receive --dump -f "$T/stream" > "$out"
cd /
echo "wrote $out ($(btrfs --version))"
