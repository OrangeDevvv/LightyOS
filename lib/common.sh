#!/usr/bin/env bash

LIGHTY_ROOT=${LIGHTY_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
. "$LIGHTY_ROOT/config/lighty.conf"

BUILD=${BUILD:-$LIGHTY_ROOT/build}
LFS=${LFS:-$BUILD/lfs}
CACHE=${CACHE:-$BUILD/cache}
SRC_CACHE=$CACHE/sources
OUT=${OUT:-$LIGHTY_ROOT/out}
STATE=$BUILD/state
SCRIPTS=$BUILD/scripts
export LIGHTY_CACHE=$CACHE

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

need_root() { [ "$(id -u)" -eq 0 ] || die "this stage must run as root (use Docker --privileged)"; }

mkdirs() { mkdir -p "$BUILD" "$LFS" "$CACHE" "$SRC_CACHE" "$OUT" "$STATE" "$SCRIPTS"; }

done_mark() { : >"$STATE/$1.done"; }
is_done() { [ -f "$STATE/$1.done" ] && [ -z "${FORCE:-}" ]; }

slug_of() { printf '%s' "$1" | sed 's#[:/]#-#g; s#\.html$##'; }

CURL_LIMITS=(--connect-timeout 20 --speed-limit 1000 --speed-time 60 --retry 3 --retry-delay 5)

valid_download() {
    [ -s "$1" ] || return 1
    case ${2:-$1} in
        *.tar.* | *.tgz | *.tbz2 | *.txz) tar -tf "$1" >/dev/null 2>&1 ;;
        *) ! head -c 256 "$1" | grep -qiE '<!doctype html|<html' ;;
    esac
}

book2sh() { python3 -I "$LIGHTY_ROOT/tools/book2sh.py" "$@"; }

chroot_run() {
    chroot "$LFS" /usr/bin/env -i HOME=/root TERM="${TERM:-xterm}" PATH=/usr/bin:/usr/sbin \
        LIGHTY_ENV=/lighty/env.sh LIGHTY_SRC=/sources MAKEFLAGS="-j$JOBS" NINJAJOBS="$JOBS" \
        /bin/bash -e "$@"
}

latest_kernel() {
    python3 -I -c '
import json, sys, urllib.request
d = json.load(urllib.request.urlopen(sys.argv[1], timeout=60))
print(d["latest_stable"]["version"])
' "$KERNEL_RELEASES"
}

mount_kernfs() {
    mkdir -p "$LFS"/{dev,proc,sys,run}
    mountpoint -q "$LFS/dev" || mount --bind /dev "$LFS/dev"
    mountpoint -q "$LFS/dev/pts" || mount -t devpts devpts -o gid=5,mode=0620 "$LFS/dev/pts"
    mountpoint -q "$LFS/proc" || mount -t proc proc "$LFS/proc"
    mountpoint -q "$LFS/sys" || mount -t sysfs sysfs "$LFS/sys"
    mountpoint -q "$LFS/run" || mount -t tmpfs tmpfs "$LFS/run"
    if [ -h "$LFS/dev/shm" ]; then mkdir -p "$LFS/$(readlink "$LFS/dev/shm")"; fi
}

umount_kernfs() {
    for m in run sys proc dev/pts dev; do
        if mountpoint -q "$LFS/$m"; then umount -l "$LFS/$m" || true; fi
    done
}
