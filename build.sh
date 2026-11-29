#!/usr/bin/env bash
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
STAGES=(00-fetch 10-toolchain 20-system 30-extra 40-kernel 50-firmware 60-steam 70-nvidia 80-rootfs 90-initramfs 95-iso 99-report)

usage() {
    printf 'usage: ./build.sh [--inside] [--only STAGE] [--from STAGE] [--force]\n'
    printf 'stages: %s\n' "${STAGES[*]}"
    printf 'env: LIGHTY_MARCH=x86-64-v3 WITH_NVIDIA=0 MESA_LLVM=0 JOBS=N\n'
}

inside=0
only=""
from=""
while [ $# -gt 0 ]; do
    case $1 in
        --inside) inside=1 ;;
        --only) only=$2; shift ;;
        --from) from=$2; shift ;;
        --force) export FORCE=1 ;;
        -h | --help) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
    shift
done

if [ "$inside" -eq 0 ]; then
    command -v docker >/dev/null 2>&1 || { echo "docker is required (or run with --inside as root in a Linux VM)" >&2; exit 1; }
    docker build -t lightyos-builder "$HERE/docker"
    exec docker run --rm --privileged -v "$HERE:/work" -w /work \
        -e LIGHTY_MARCH -e WITH_NVIDIA -e WITH_UMU -e WITH_PYTHON -e MESA_LLVM -e JOBS -e FORCE -e BUILD_DATE \
        lightyos-builder ./build.sh --inside ${only:+--only "$only"} ${from:+--from "$from"}
fi

. "$HERE/lib/common.sh"
need_root
mkdirs

started=0
[ -z "$from" ] && started=1
for s in "${STAGES[@]}"; do
    if [ -n "$only" ] && [ "$s" != "$only" ]; then continue; fi
    if [ "$started" -eq 0 ] && [ "$s" = "$from" ]; then started=1; fi
    [ "$started" -eq 1 ] || continue
    log "stage $s"
    bash "$HERE/scripts/$s.sh"
done
log "done"
