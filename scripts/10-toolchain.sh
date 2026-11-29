#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 10-toolchain && exit 0

mkdir -p "$LFS"/{etc,var,usr/bin,usr/lib,usr/lib32,usr/libx32,usr/sbin,lib64,tools,sources,lighty,pkgs}
for i in bin lib sbin; do
    [ -e "$LFS/$i" ] || ln -s "usr/$i" "$LFS/$i"
done
[ -e "$LFS/lib32" ] || ln -s usr/lib32 "$LFS/lib32"

cp -n "$SRC_CACHE"/* "$LFS/sources/" 2>/dev/null || true

cat >"$LFS/lighty/host-env.sh" <<EOF
set +h
umask 022
export LFS=$LFS
export LC_ALL=POSIX
export LFS_TGT=x86_64-lfs-linux-gnu
export LFS_TGT32=i686-lfs-linux-gnu
export PATH=$LFS/tools/bin:/usr/bin:/bin
export CONFIG_SITE=$LFS/usr/share/config.site
export MAKEFLAGS=-j$JOBS
export NINJAJOBS=$JOBS
export LIGHTY_SRC=$LFS/sources
export LIGHTY_TRACK=0
export CFLAGS="$LIGHTY_CFLAGS"
export CXXFLAGS="$LIGHTY_CFLAGS"
unset CC CXX
. $LIGHTY_ROOT/lib/pkg.sh
EOF

mapfile -t pages < <(grep -v '^$' "$LIGHTY_ROOT/config/lfs-cross.list")
for p in "${pages[@]}"; do
    s=$(slug_of "$p")
    [ -f "$STATE/cross-$s.done" ] && [ -z "${FORCE:-}" ] && continue
    log "cross: $p"
    book2sh gen --wget-list "$CACHE/wget-list-systemd" --subst-dir "$LIGHTY_ROOT/config/subst" "$p" "$SCRIPTS/cross-$s.sh"
    LIGHTY_ENV=$LFS/lighty/host-env.sh bash "$SCRIPTS/cross-$s.sh" >"$BUILD/cross-$s.log" 2>&1 || { tail -n 40 "$BUILD/cross-$s.log"; die "failed: $p (log: $BUILD/cross-$s.log)"; }
    : >"$STATE/cross-$s.done"
done

done_mark 10-toolchain
