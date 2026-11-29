#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 90-initramfs && exit 0

ver=$(cat "$LFS/lighty/kernel-version")-lighty
bb=$LFS/usr/bin/busybox
[ -x "$bb" ] || die "static busybox missing (stage 30)"

ird=$BUILD/initramfs
rm -rf "$ird"
mkdir -p "$ird"/{bin,sbin,dev,proc,sys,run,mnt,newroot,etc,lib/modules}
install -m755 "$bb" "$ird/bin/busybox"
install -m755 "$LIGHTY_ROOT/initramfs/init" "$ird/init"

mods=(
    nvme-core nvme ahci libahci libata sd_mod usb-storage uas xhci-hcd xhci-pci ehci-hcd ehci-pci
    loop virtio virtio_ring virtio_pci virtio_blk sr_mod cdrom isofs squashfs overlay ext4 jbd2 mbcache vfat fat
    crc16 crc32c_generic
)
moddir=$LFS/lib/modules/$ver
mkdir -p "$ird/lib/modules/$ver"
for m in "${mods[@]}"; do
    f=$(find "$moddir/kernel" \( -name "$m.ko" -o -name "$m.ko.zst" -o -name "$m.ko.xz" \) -print -quit 2>/dev/null || true)
    [ -n "$f" ] || continue
    case $f in *.zst) zstd -dq "$f" -o "$ird/lib/modules/$ver/$m.ko" ;; *.xz) xz -dc "$f" >"$ird/lib/modules/$ver/$m.ko" ;; *) cp "$f" "$ird/lib/modules/$ver/$m.ko" ;; esac
done
cp "$moddir"/modules.{order,builtin,builtin.modinfo} "$ird/lib/modules/$ver/" 2>/dev/null || true
chroot "$LFS" /usr/bin/depmod -b /nonexistent "$ver" >/dev/null 2>&1 || true
depmod -b "$ird" "$ver" 2>/dev/null || true

mkdir -p "$LFS/boot"
(cd "$ird" && find . -print0 | cpio --null -H newc -o --quiet | zstd -q -19 -T0) >"$LFS/boot/initramfs-$ver.img"
ls -l "$LFS/boot/initramfs-$ver.img"

done_mark 90-initramfs
