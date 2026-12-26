#!/usr/bin/env bash

DL_MIB=1048576
DL_BIOSBOOT_GUID=21686148-6449-6E6F-744E-656564454649

dl_is_uefi() {
    [ -d "${DL_SYSFS:-/sys}/firmware/efi" ]
}

dl_part_path() {
    local disk=$1 n=$2
    case $disk in
        *[0-9]) printf '%sp%s\n' "$disk" "$n" ;;
        *) printf '%s%s\n' "$disk" "$n" ;;
    esac
}

dl_disk_of() {
    local part=$1 pk
    pk=$(lsblk -no PKNAME "$part" 2>/dev/null | head -n1)
    if [ -n "$pk" ]; then printf '/dev/%s\n' "$pk"; else printf '%s\n' "$part"; fi
}

dl_boot_disk() {
    local src
    src=$(findmnt -no SOURCE "${LIGHTY_MEDIUM:-/run/lighty/medium}" 2>/dev/null || true)
    [ -n "$src" ] || return 0
    dl_disk_of "$src"
}

dl_list_disks() {
    local boot
    boot=$(dl_boot_disk)
    lsblk -dnbpo NAME,SIZE,TYPE,MODEL | while read -r name size type model; do
        [ "$type" = disk ] || continue
        case $name in /dev/loop* | /dev/zram* | /dev/sr* | /dev/ram* | /dev/fd*) continue ;; esac
        [ "${size:-0}" -gt 0 ] || continue
        [ "$name" = "$boot" ] && continue
        printf '%s\t%s\t%s\n' "$name" "$size" "$model"
    done
}

dl_human() {
    awk -v b="$1" 'BEGIN { if (b >= 1073741824) printf "%.1f GiB", b / 1073741824; else printf "%.0f MiB", b / 1048576 }'
}

dl_free_regions() {
    local disk=$1 ss
    ss=$(blockdev --getss "$disk")
    sfdisk -F "$disk" 2>/dev/null | awk -v ss="$ss" '
        $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { printf "%s\t%s\t%s\n", $1, $3, $3 * ss }'
}

dl_largest_free() {
    sort -t "$(printf '\t')" -k3,3nr | head -n1
}

dl_table_type() {
    sfdisk -d "$1" 2>/dev/null | awk -F': ' '$1 == "label" { print $2; exit }'
}

dl_backup_table() {
    local disk=$1 dir=$2 name
    mkdir -p "$dir"
    name=$(basename "$disk")
    if [ "$(dl_table_type "$disk")" = gpt ]; then
        sgdisk --backup="$dir/$name.gpt.bak" "$disk" >/dev/null
    fi
    sfdisk -d "$disk" >"$dir/$name.sfdisk.bak" 2>/dev/null || true
}

dl_fstype() {
    blkid -o value -s TYPE "$1" 2>/dev/null || true
}

dl_is_bitlocker() {
    local part=$1 t
    t=$(dl_fstype "$part")
    [ "$t" = BitLocker ] && return 0
    [ "$(dd if="$part" bs=1 skip=3 count=8 2>/dev/null)" = "-FVE-FS-" ]
}

dl_esp_parts() {
    local disk=$1
    lsblk -lnpo NAME,PARTTYPE "$disk" | awk 'tolower($2) == "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" { print $1 }'
}

dl_has_windows_esp() {
    local esp=$1 mnt rc=1
    mnt=$(mktemp -d)
    if mount -o ro "$esp" "$mnt" 2>/dev/null; then
        if [ -e "$mnt/EFI/Microsoft/Boot/bootmgfw.efi" ] || [ -e "$mnt/efi/microsoft/boot/bootmgfw.efi" ]; then rc=0; fi
        umount "$mnt"
    fi
    rmdir "$mnt"
    return "$rc"
}

dl_has_windows_part() {
    local part=$1 t mnt rc=1
    t=$(dl_fstype "$part")
    [ "$t" = ntfs ] || return 1
    mnt=$(mktemp -d)
    if mount -t ntfs3 -o ro "$part" "$mnt" 2>/dev/null || ntfs-3g -o ro "$part" "$mnt" 2>/dev/null; then
        if [ -d "$mnt/Windows/System32" ]; then rc=0; fi
        umount "$mnt"
    fi
    rmdir "$mnt"
    return "$rc"
}

dl_detect_systems() {
    local disk=$1 part t
    lsblk -lnpo NAME,TYPE "$disk" | awk '$2 == "part" { print $1 }' | while read -r part; do
        t=$(dl_fstype "$part")
        case $t in
            BitLocker) printf 'bitlocker\t%s\n' "$part" ;;
            ntfs)
                if dl_is_bitlocker "$part"; then
                    printf 'bitlocker\t%s\n' "$part"
                elif dl_has_windows_part "$part"; then
                    printf 'windows\t%s\n' "$part"
                else
                    printf 'ntfs-data\t%s\n' "$part"
                fi
                ;;
            ext4 | ext3 | ext2 | btrfs | xfs) printf 'linux\t%s\n' "$part" ;;
            vfat) dl_has_windows_esp "$part" && printf 'windows-esp\t%s\n' "$part" || true ;;
        esac
    done
}

dl_ntfs_info() {
    local part=$1 out rc=0
    out=$(ntfsresize --info -f -P "$part" 2>&1) || rc=$?
    printf '%s\n' "$out"
    return "$rc"
}

dl_ntfs_parse_min() {
    awk '
        /You might resize at/ { for (i = 1; i <= NF; i++) if ($i == "at") { print $(i + 1); exit } }'
}

dl_ntfs_parse_size() {
    awk -F': ' '/^Current volume size/ { split($2, a, " "); print a[1]; exit }'
}

dl_ntfs_blocked_reason() {
    local out=$1
    case $out in
        *hibernat*) echo "Windows is hibernated. Disable Fast Startup and do a full shutdown (shutdown /s /f /t 0), then retry." ;;
        *"scheduled for check"* | *"inconsistent"* | *"dirty"*) echo "The NTFS volume is marked dirty. In Windows run chkdsk /f, disable Fast Startup and do a full shutdown, then retry." ;;
        *"BitLocker"*) echo "The volume is encrypted with BitLocker and cannot be resized." ;;
        *) return 1 ;;
    esac
}

dl_shrinkable_bytes() {
    local part=$1 t out min size
    t=$(dl_fstype "$part")
    case $t in
        ntfs)
            out=$(dl_ntfs_info "$part") || { echo 0; return 0; }
            min=$(printf '%s\n' "$out" | dl_ntfs_parse_min)
            size=$(printf '%s\n' "$out" | dl_ntfs_parse_size)
            [ -n "$min" ] && [ -n "$size" ] || { echo 0; return 0; }
            echo $((size - min))
            ;;
        ext4 | ext3 | ext2)
            local bc bs fb
            bc=$(dumpe2fs -h "$part" 2>/dev/null | awk -F': *' '/^Block count/ { print $2 }')
            bs=$(dumpe2fs -h "$part" 2>/dev/null | awk -F': *' '/^Block size/ { print $2 }')
            fb=$(dumpe2fs -h "$part" 2>/dev/null | awk -F': *' '/^Free blocks/ { print $2 }')
            [ -n "$bc" ] && [ -n "$bs" ] && [ -n "$fb" ] || { echo 0; return 0; }
            echo $((fb * bs * 9 / 10))
            ;;
        *) echo 0 ;;
    esac
}

dl_align_up() {
    echo $((($1 + DL_MIB - 1) / DL_MIB * DL_MIB))
}

dl_shrink_target() {
    local cur=$1 take=$2 margin=${3:-$((256 * DL_MIB))}
    local fs=$((cur - take))
    dl_align_up $((fs + margin))
}

dl_part_number() {
    local part=$1
    cat "/sys/class/block/$(basename "$part")/partition"
}

dl_part_start() {
    cat "/sys/class/block/$(basename "$1")/start"
}

dl_part_size_bytes() {
    blockdev --getsize64 "$1"
}

dl_shrink_part() {
    local part=$1 new_bytes=$2 t disk n ss sectors clean=1
    t=$(dl_fstype "$part")
    disk=$(dl_disk_of "$part")
    n=$(dl_part_number "$part")
    ss=$(blockdev --getss "$disk")
    case $t in
        ntfs)
            ntfsresize --info -P "$part" >/dev/null 2>&1 || clean=0
            ntfsresize -n -f -P -s "$new_bytes" "$part" || return 1
            printf 'y\n' | ntfsresize -f -P -s "$new_bytes" "$part" || return 1
            if [ "$clean" = 1 ] && ntfsresize --info -f -P "$part" >/dev/null 2>&1; then ntfsfix -d "$part" || true; fi
            ;;
        ext4 | ext3 | ext2)
            e2fsck -fy "$part" || [ $? -le 1 ] || return 1
            resize2fs "$part" "$((new_bytes / 1024))K" || return 1
            ;;
        *) return 1 ;;
    esac
    sectors=$((new_bytes / ss))
    printf ',%s\n' "$sectors" | sfdisk --no-reread -N "$n" "$disk" || return 1
    partprobe "$disk" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
}

dl_add_part() {
    local disk=$1 start=$2 sectors=$3 type=$4 before after
    before=$(lsblk -lnpo NAME "$disk" | sort)
    if [ -n "$sectors" ]; then
        printf 'start=%s, size=%s, type=%s\n' "$start" "$sectors" "$type" | sfdisk --no-reread --append "$disk" >/dev/null || return 1
    else
        printf 'start=%s, type=%s\n' "$start" "$type" | sfdisk --no-reread --append "$disk" >/dev/null || return 1
    fi
    partprobe "$disk" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
    after=$(lsblk -lnpo NAME "$disk" | sort)
    comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | head -n1
}

dl_region_is_free() {
    local start=$1 sectors=$2
    awk -v s="$start" -v n="$sectors" '$1 <= s && $1 + $2 >= s + n { found = 1 } END { exit !found }'
}

dl_region_end() {
    awk -v s="$1" '$1 <= s && $1 + $2 > s { print $1 + $2; exit }'
}

dl_free_after() {
    local part=$1 disk ss end
    disk=$(dl_disk_of "$part")
    ss=$(blockdev --getss "$disk")
    end=$(($(dl_part_start "$part") * 512 / ss + $(dl_part_size_bytes "$part") / ss))
    dl_free_regions "$disk" | awk -v e="$end" -v slack=$((DL_MIB / ss)) '
        $1 >= e && $1 <= e + slack { found = $3 } END { print found + 0 }'
}

dl_has_slot() {
    local disk=$1
    [ "$(dl_table_type "$disk")" = dos ] || return 0
    [ "$(sfdisk -l -o Device "$disk" 2>/dev/null | sed -nE 's#^/dev/.*[^0-9]([0-9]+) *$#\1#p' | awk '$1 <= 4' | wc -l)" -lt 4 ]
}

dl_has_partitions() {
    [ -n "$(lsblk -lnpo TYPE "$1" | awk '$1 == "part"')" ]
}

dl_list_internal_disks() {
    dl_list_disks | while IFS=$'\t' read -r name size model; do
        [ "$(lsblk -dno TRAN "$name")" != usb ] || continue
        printf '%s\t%s\t%s\n' "$name" "$size" "$model"
    done
}

dl_delete_part() {
    local part=$1 disk n
    disk=$(dl_disk_of "$part")
    n=$(dl_part_number "$part")
    wipefs -a "$part" >/dev/null || return 1
    sfdisk --no-reread --delete "$disk" "$n" >/dev/null || return 1
    partprobe "$disk" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
}

dl_grow_root() {
    local part=$1 disk n
    disk=$(dl_disk_of "$part")
    n=$(dl_part_number "$part")
    printf ', +\n' | sfdisk --no-reread -N "$n" "$disk" >/dev/null || return 1
    partprobe "$disk" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
    e2fsck -fy "$part" || [ $? -le 1 ] || return 1
    resize2fs "$part"
}

dl_layout_erase() {
    local disk=$1 uefi=$2
    if [ "$uefi" = 1 ]; then
        printf 'label: gpt\nsize=1GiB, type=U, name=ESP\ntype=L, name=lighty-root\n' | sfdisk --no-reread "$disk" >/dev/null
    else
        printf 'label: gpt\nsize=1MiB, type=%s, name=biosboot\ntype=L, name=lighty-root\n' "$DL_BIOSBOOT_GUID" | sfdisk --no-reread "$disk" >/dev/null
    fi
    partprobe "$disk" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
}

dl_wipe_disk() {
    local disk=$1
    wipefs -a "$disk" >/dev/null
    sgdisk --zap-all "$disk" >/dev/null 2>&1 || true
}

dl_mkfs_root() {
    mkfs.ext4 -F -q -L lighty-root -m 1 "$1"
}

dl_mkfs_esp() {
    mkfs.vfat -F32 -n LIGHTYESP "$1" >/dev/null
}

dl_uuid() {
    blkid -o value -s UUID "$1"
}

dl_partuuid() {
    blkid -o value -s PARTUUID "$1"
}

dl_plan_alongside() {
    local disk=$1 want_bytes=$2 uefi=$3 regions best sz
    if [ "$uefi" = 1 ] && [ "$(dl_table_type "$disk")" != gpt ]; then
        echo "UEFI boot requires a GPT disk; this disk uses $(dl_table_type "$disk")."
        return 1
    fi
    regions=$(dl_free_regions "$disk")
    best=$(printf '%s\n' "$regions" | dl_largest_free)
    sz=${best##*	}
    if [ -n "$sz" ] && [ "$sz" -ge "$want_bytes" ]; then
        printf 'free\t%s\n' "$best"
        return 0
    fi
    printf 'shrink\n'
}
