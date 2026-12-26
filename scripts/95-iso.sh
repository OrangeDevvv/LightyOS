#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 95-iso && exit 0

R=$BUILD/rootfs
kv=$(cat "$LFS/lighty/kernel-version")-lighty
I=$BUILD/iso
rm -rf "$I"
mkdir -p "$I"/{boot/grub,lighty}

log "squashfs"
mksquashfs "$R" "$I/lighty/rootfs.squashfs" -comp zstd -Xcompression-level 19 -b 1M -no-xattrs -noappend -e boot -quiet
sha256sum "$I/lighty/rootfs.squashfs" | cut -d' ' -f1 >"$I/lighty/rootfs.sha256"

cp "$LFS/boot/vmlinuz-$kv" "$I/boot/vmlinuz"
cp "$LFS/boot/initramfs-$kv.img" "$I/boot/initramfs.img"
[ -f "$BUILD/nvidia/nvidia.tar.zst" ] && cp "$BUILD/nvidia/nvidia.tar.zst" "$I/nvidia.tar.zst"

printf '%-4095s\n' "$(printf 'LIGHTYOS-ANSWERS-V1\nstate=empty\n')" >"$I/lighty/answers.cfg"
cat >"$I/lighty/setup.cfg" <<EOF
linux /boot/vmlinuz lighty.live lighty.toram lighty.label=LIGHTYSETUP quiet loglevel=3 nowatchdog
initrd /boot/initramfs.img
boot
EOF
cat >"$BUILD/setup-early.cfg" <<EOF
search --no-floppy --label --set=root LIGHTYSETUP
configfile /lighty/setup.cfg
EOF
grub-mkimage -O x86_64-efi -p /boot/grub -c "$BUILD/setup-early.cfg" -o "$I/lighty/setup.efi" \
    part_gpt fat normal configfile linux search search_label all_video efi_gop boot echo test
grub-mkimage -O i386-pc -p /boot/grub -c "$BUILD/setup-early.cfg" -o "$I/lighty/setup.img" \
    biosdisk part_msdos fat normal configfile linux search search_label all_video boot echo test
cp /usr/lib/grub/i386-pc/boot.img "$I/lighty/setup.mbr"

cat >"$I/boot/grub/grub.cfg" <<EOF
set timeout=3
set default=0
insmod all_video
menuentry "LightyOS $BUILD_DATE (live + installer)" {
    linux /boot/vmlinuz lighty.live lighty.label=$ISO_LABEL quiet loglevel=3 nowatchdog
    initrd /boot/initramfs.img
}
menuentry "LightyOS (live, verbose)" {
    linux /boot/vmlinuz lighty.live lighty.label=$ISO_LABEL loglevel=7
    initrd /boot/initramfs.img
}
EOF

iso=$OUT/lightyos-$BUILD_DATE-x86_64.iso
rm -f "$iso"
grub-mkrescue -o "$iso" "$I" -- -volid "$ISO_LABEL" >"$BUILD/iso.log" 2>&1 || { tail -n 30 "$BUILD/iso.log"; die "grub-mkrescue failed"; }
(cd "$OUT" && sha256sum "$(basename "$iso")" >"$(basename "$iso").sha256")
ls -l "$iso"
done_mark 95-iso
