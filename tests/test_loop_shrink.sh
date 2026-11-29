#!/usr/bin/env bash
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export LIGHTY_LIB=$HERE/rootfs/overlay/usr/lib/lighty
. "$LIGHTY_LIB/disklib.sh"

work=$(mktemp -d)
img=$work/disk.img
mnt=$work/mnt
mkdir -p "$mnt"
loop=""
cleanup() {
    mountpoint -q "$mnt" && umount "$mnt" || true
    [ -n "$loop" ] && losetup -d "$loop" || true
    rm -rf "$work"
}
trap cleanup EXIT

truncate -s 4G "$img"
loop=$(losetup -Pf --show "$img")

sgdisk -Z "$loop" >/dev/null
sgdisk -n1:2048:+100M -t1:EF00 -c1:EFI "$loop" >/dev/null
sgdisk -n2:0:+2G -t2:0700 -c2:Windows "$loop" >/dev/null
partprobe "$loop"
udevadm settle 2>/dev/null || sleep 1

mkfs.vfat -F32 "${loop}p1" >/dev/null
mkfs.ntfs -F -Q -L WIN "${loop}p2" >/dev/null
mount -t ntfs3 "${loop}p2" "$mnt" 2>/dev/null || mount -t ntfs-3g "${loop}p2" "$mnt"
head -c 50M /dev/urandom >"$mnt/data.bin"
mkdir -p "$mnt/Windows/System32"
echo hello >"$mnt/Windows/System32/marker.txt"
sum_before=$(sha256sum "$mnt/data.bin" | cut -d' ' -f1)
umount "$mnt"

dl_ntfs_info "${loop}p2" >"$work/info.txt"
min=$(dl_ntfs_parse_min <"$work/info.txt")
size=$(dl_ntfs_parse_size <"$work/info.txt")
echo "ntfs size: $size min: $min"
target=$(dl_shrink_target "$size" $((size - min)))
dl_shrink_part "${loop}p2" "$target"
best=$(dl_free_regions "$loop" | dl_largest_free)
start=${best%%	*}
newp=$(dl_add_part "$loop" "$start" "" L)
dl_mkfs_root "$newp"

ntfsfix -n "${loop}p2" >/dev/null
mount -t ntfs3 "${loop}p2" "$mnt" 2>/dev/null || mount -t ntfs-3g "${loop}p2" "$mnt"
sum_after=$(sha256sum "$mnt/data.bin" | cut -d' ' -f1)
marker=$(cat "$mnt/Windows/System32/marker.txt")
umount "$mnt"

[ "$sum_before" = "$sum_after" ] || { echo "FAIL: NTFS data changed"; exit 1; }
[ "$marker" = hello ] || { echo "FAIL: marker lost"; exit 1; }
[ "$(blkid -s TYPE -o value "$newp")" = ext4 ] || { echo "FAIL: new partition is not ext4"; exit 1; }
sgdisk -v "$loop" | grep -q 'No problems found' || { echo "FAIL: GPT has problems"; exit 1; }
echo "PASS: loop shrink test"
