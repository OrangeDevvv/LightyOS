#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/../rootfs/overlay/usr/lib/lighty/disklib.sh"
fx=$here/fixtures
fail=0
check() {
    if [ "$2" != "$3" ]; then
        printf 'FAIL %s: expected [%s] got [%s]\n' "$1" "$2" "$3"
        fail=1
    else
        printf 'ok   %s\n' "$1"
    fi
}
sfdisk() { cat "$fx/sfdisk_free.txt"; }
blockdev() { echo 512; }
check part_sda /dev/sda1 "$(dl_part_path /dev/sda 1)"
check part_nvme /dev/nvme0n1p2 "$(dl_part_path /dev/nvme0n1 2)"
check part_mmc /dev/mmcblk0p3 "$(dl_part_path /dev/mmcblk0 3)"
check part_loop /dev/loop0p1 "$(dl_part_path /dev/loop0 1)"
check align_up 2097152 "$(dl_align_up 1048577)"
check align_exact 1048576 "$(dl_align_up 1048576)"
check shrink_target 1073741824 "$(dl_shrink_target 2147483648 1342177280 268435456)"
check free_regions "$(printf '2048\t2048\t1048576\n2099200\t18872287\t9662611\n' | sed 's/9662611/9662610944/')" "$(dl_free_regions /dev/sda)"
check largest_free "2099200	18872287	9662610944" "$(dl_free_regions /dev/sda | dl_largest_free)"
check ntfs_min 13631488 "$(dl_ntfs_parse_min <"$fx/ntfsresize_info.txt")"
check ntfs_size 2147483648 "$(dl_ntfs_parse_size <"$fx/ntfsresize_info.txt")"
check blocked_hib "yes" "$(dl_ntfs_blocked_reason 'Windows is hibernated' >/dev/null && echo yes)"
check blocked_none "no" "$(dl_ntfs_blocked_reason 'all fine' >/dev/null && echo yes || echo no)"
check human_gib "9.0 GiB" "$(dl_human 9663676416)"
check human_mib "512 MiB" "$(dl_human 536870912)"
exit "$fail"
