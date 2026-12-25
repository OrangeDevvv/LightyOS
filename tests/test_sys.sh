#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
sys=rootfs/overlay/usr/lib/lighty/lighty-sys
fails=0

expect() {
    local name=$1 want=$2 out
    shift 2
    out=$(bash "$sys" "$@" 2>&1)
    case $out in
        *"$want"*) printf 'ok   %s\n' "$name" ;;
        *) printf 'FAIL %s: %s\n' "$name" "$out"; fails=$((fails + 1)) ;;
    esac
}

expect one_arg_reaches_command "invalid governor" governor bogus
expect missing_arg "bad argument count" governor
expect extra_arg "bad argument count" reboot now
expect unknown "unknown command" nothing

for f in rootfs.squashfs boot/vmlinuz boot/initramfs.img nvidia.tar.zst; do
    case $f in
        rootfs.squashfs) pat='$MEDIUM/lighty/rootfs.squashfs' built='$I/lighty/rootfs.squashfs' ;;
        *) pat="\$MEDIUM/$f" built="\$I/$f" ;;
    esac
    if grep -qF "$pat" rootfs/overlay/usr/lib/lighty/installer && grep -qF "$built" scripts/95-iso.sh; then
        printf 'ok   medium_%s\n' "$f"
    else
        printf 'FAIL medium_%s\n' "$f"
        fails=$((fails + 1))
    fi
done

[ "$fails" -eq 0 ]
