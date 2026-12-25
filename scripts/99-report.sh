#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs

iso=$(ls -1 "$OUT"/lightyos-*-x86_64.iso | tail -n1)
rep=$OUT/size-report.txt
rootmb=$(cat "$BUILD/rootfs.mb")
kern=$(du -m "$LFS/boot"/vmlinuz-* | cut -f1 | sed -n 1p)
fw=$(du -sm "$LFS/lib/firmware" | cut -f1)
mods=$(du -sm "$LFS"/lib/modules | cut -f1)

{
    printf 'LightyOS size report (%s)\n\n' "$BUILD_DATE"
    printf 'ISO:                          %s MiB\n' "$(du -m "$iso" | cut -f1)"
    printf 'SHA256:                       %s\n' "$(cut -d' ' -f1 "$iso.sha256")"
    printf 'Installed rootfs (no Steam):  %s MiB\n' "$rootmb"
    printf '  of which kernel image:      %s MiB\n' "$kern"
    printf '  of which modules:           %s MiB\n' "$mods"
    printf '  of which firmware:          %s MiB\n' "$fw"
    printf '\nMeasured at runtime (not available at build time):\n'
    printf '  installed size with bootstrapped Steam, idle RAM in the menu\n'
    printf '  Run tools/measure.sh inside a booted LightyOS to fill these in.\n'
    printf '\nTop 25 packages by size are listed in out/top-files.txt\n'
} >"$rep"
du -a "$BUILD/rootfs" 2>/dev/null | sort -rn | sed -n "1,25p" >"$OUT/top-files.txt" || true
cat "$rep"
