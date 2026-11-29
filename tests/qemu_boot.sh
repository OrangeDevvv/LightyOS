#!/usr/bin/env bash
set -euo pipefail

usage() {
    printf 'usage: %s iso|disk bios|uefi ISO_OR_DISK [DISK] [--windows]\n' "$0"
    printf '  iso  : boot the live ISO with an attached target DISK (create with: qemu-img create -f qcow2 disk.qcow2 40G)\n'
    printf '  disk : boot the installed DISK only and check the serial log\n'
}

[ $# -ge 3 ] || { usage; exit 1; }
mode=$1
fw=$2
first=$3
disk=${4:-}
log=${LOG:-qemu-$mode-$fw.log}
ram=${RAM:-4096}

args=(-m "$ram" -smp 4 -enable-kvm -cpu host -serial "file:$log" -monitor none
    -device virtio-vga-gl -display egl-headless -nic "user,model=virtio-net-pci" -device qemu-xhci -device usb-kbd)
if ! [ -w /dev/kvm ]; then
    args=(-m "$ram" -smp 4 -cpu max -display none -serial "file:$log" -monitor none -vga virtio -nic "user,model=virtio-net-pci")
fi

case $fw in
    uefi)
        code=$(ls /usr/share/OVMF/OVMF_CODE*.fd /usr/share/edk2/ovmf/OVMF_CODE.fd 2>/dev/null | head -n1)
        [ -n "$code" ] || { echo "OVMF not found" >&2; exit 1; }
        args+=(-drive "if=pflash,format=raw,readonly=on,file=$code")
        ;;
    bios) ;;
    *) usage; exit 1 ;;
esac

case $mode in
    iso)
        [ -n "$disk" ] || { usage; exit 1; }
        args+=(-cdrom "$first" -drive "file=$disk,if=virtio,format=qcow2" -boot d)
        ;;
    disk)
        args+=(-drive "file=$first,if=virtio,format=qcow2")
        ;;
    *) usage; exit 1 ;;
esac

rm -f "$log"
timeout "${TIMEOUT:-240}" qemu-system-x86_64 "${args[@]}" || true

for pat in 'LightyOS' 'systemd\[1\]'; do
    if grep -qE "$pat" "$log" 2>/dev/null; then printf 'PASS: found %s\n' "$pat"; else printf 'FAIL: %s not found in %s\n' "$pat" "$log"; fi
done
