#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 60-steam && exit 0

rules=$LFS/usr/lib/udev/rules.d
mkdir -p "$rules"
for f in 60-steam-input.rules 60-steam-vr.rules; do
    curl -fsSL "https://raw.githubusercontent.com/ValveSoftware/steam-devices/master/$f" -o "$rules/$f" || warn "could not fetch $f"
done

missing=0
for b in steam gamescope dialog pipewire wireplumber bluetoothd iwd udevadm; do
    found=0
    for d in usr/bin usr/sbin usr/libexec usr/lib/bluetooth usr/libexec/bluetooth usr/lib/systemd; do
        if [ -e "$LFS/$d/$b" ] || [ -L "$LFS/$d/$b" ]; then found=1; fi
    done
    if [ "$found" -eq 0 ]; then warn "not found in image: $b"; missing=1; fi
done
[ "$missing" -eq 0 ] || warn "some expected binaries are missing; review the stage 30 logs"

done_mark 60-steam
