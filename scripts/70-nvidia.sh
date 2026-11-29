#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 70-nvidia && exit 0

if [ "$WITH_NVIDIA" != 1 ]; then
    log "NVIDIA package disabled"
    done_mark 70-nvidia
    exit 0
fi
trap umount_kernfs EXIT
mount_kernfs

ver=${NVIDIA_VERSION:-$(curl -fsSL "$NVIDIA_LATEST" | awk '{print $1}')}
kver=$(cat "$LFS/lighty/kernel-version")
run=NVIDIA-Linux-x86_64-$ver.run
[ -s "$SRC_CACHE/$run" ] || curl -fL --retry 5 -o "$SRC_CACHE/$run" "https://download.nvidia.com/XFree86/Linux-x86_64/$ver/$run"
[ -s "$SRC_CACHE/open-gpu-kernel-modules-$ver.tar.gz" ] || curl -fL --retry 5 -o "$SRC_CACHE/open-gpu-kernel-modules-$ver.tar.gz" "https://github.com/NVIDIA/open-gpu-kernel-modules/archive/refs/tags/$ver.tar.gz"
cp "$SRC_CACHE/open-gpu-kernel-modules-$ver.tar.gz" "$LFS/sources/"

cat >"$LFS/lighty/build-nvidia.sh" <<EOF
set -eo pipefail
cd /sources
rm -rf open-gpu-kernel-modules-$ver
tar xf open-gpu-kernel-modules-$ver.tar.gz
cd open-gpu-kernel-modules-$ver
make modules -j$JOBS SYSSRC=/sources/linux-$kver-src SYSOUT=/sources/linux-$kver-src
mkdir -p /lighty/nvidia-ko
cp kernel-open/*.ko /lighty/nvidia-ko/
cd /sources
rm -rf open-gpu-kernel-modules-$ver
EOF

if [ ! -d "$LFS/sources/linux-$kver" ]; then
    die "kernel build tree /sources/linux-$kver missing; rerun stage 40 with FORCE=1"
fi
ln -sfn "linux-$kver" "$LFS/sources/linux-$kver-src"
chroot_run /lighty/build-nvidia.sh >"$BUILD/nvidia-build.log" 2>&1 || { tail -n 40 "$BUILD/nvidia-build.log"; die "nvidia module build failed"; }

N=$BUILD/nvidia
rm -rf "$N"
mkdir -p "$N/pkg"
cp "$SRC_CACHE/$run" "$N/"
(cd "$N" && sh "$run" -x --target extracted >/dev/null)
X=$N/extracted

mkdir -p "$N/pkg/usr/lib/modules/$kver-lighty/extra" "$N/pkg/usr/lib" "$N/pkg/usr/lib32" "$N/pkg/usr/lib/firmware/nvidia/$ver" "$N/pkg/usr/share/vulkan/icd.d" "$N/pkg/usr/share/glvnd/egl_vendor.d" "$N/pkg/etc/modprobe.d"
cp "$LFS"/lighty/nvidia-ko/*.ko "$N/pkg/usr/lib/modules/$kver-lighty/extra/"
for f in "$X"/*.so.*; do
    [ -f "$f" ] && cp -a "$f" "$N/pkg/usr/lib/"
done
for f in "$X"/32/*.so.*; do
    [ -f "$f" ] && cp -a "$f" "$N/pkg/usr/lib32/"
done
cp "$X"/firmware/gsp_*.bin "$N/pkg/usr/lib/firmware/nvidia/$ver/" 2>/dev/null || true
[ -f "$X/nvidia_icd.json" ] && sed 's#libGLX_nvidia.so.0#/usr/lib/libGLX_nvidia.so.0#' "$X/nvidia_icd.json" >"$N/pkg/usr/share/vulkan/icd.d/nvidia_icd.json"
[ -f "$X/10_nvidia.json" ] && cp "$X/10_nvidia.json" "$N/pkg/usr/share/glvnd/egl_vendor.d/"
printf 'options nvidia_drm modeset=1 fbdev=1\nblacklist nouveau\noptions nouveau modeset=0\n' >"$N/pkg/etc/modprobe.d/nvidia.conf"
printf '%s\n' "$ver" >"$N/pkg/usr/lib/nvidia-version"

(cd "$N/pkg" && tar --zstd -cf "$N/nvidia.tar.zst" .)
ls -l "$N/nvidia.tar.zst"
done_mark 70-nvidia
