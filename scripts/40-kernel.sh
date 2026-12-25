#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
if is_done 40-kernel; then
    built=$(cat "$LFS/lighty/kernel-version")
    if cmp -s "$LIGHTY_ROOT/kernel/lighty.config" "$LFS/lighty/lighty.config" &&
        { [ "$WITH_NVIDIA" != 1 ] || [ -d "$LFS/sources/linux-$built" ]; }; then exit 0; fi
fi
trap umount_kernfs EXIT
mount_kernfs

ver=${KERNEL_VERSION:-$(latest_kernel)}
major=${ver%%.*}
tarball=linux-$ver.tar.xz
[ -s "$SRC_CACHE/$tarball" ] || curl -fL --retry 5 -o "$SRC_CACHE/$tarball" "https://cdn.kernel.org/pub/linux/kernel/v$major.x/$tarball"
curl -fsSL "https://cdn.kernel.org/pub/linux/kernel/v$major.x/sha256sums.asc" -o "$CACHE/kernel-sha256sums.asc"
want=$(awk -v f="$tarball" '$2 == f { print $1 }' "$CACHE/kernel-sha256sums.asc")
have=$(sha256sum "$SRC_CACHE/$tarball" | cut -d' ' -f1)
[ -n "$want" ] && [ "$want" = "$have" ] || die "kernel checksum mismatch"

cp "$SRC_CACHE/$tarball" "$LFS/sources/"
cp "$LIGHTY_ROOT/kernel/lighty.config" "$LFS/lighty/lighty.config"
printf '%s\n' "$ver" >"$LFS/lighty/kernel-version"

cat >"$LFS/lighty/build-kernel.sh" <<EOF
set -eo pipefail
. /lighty/env.sh
lighty_begin linux-kernel $ver
cd /sources
rm -rf linux-$ver
tar xf $tarball
cd linux-$ver
make mrproper
make x86_64_defconfig
scripts/kconfig/merge_config.sh -m .config /lighty/lighty.config
make olddefconfig
make -j$JOBS
rm -rf /lib/modules/*-lighty /boot/vmlinuz-*-lighty /boot/config-*-lighty
make modules_install INSTALL_MOD_STRIP=1
install -Dm644 arch/x86/boot/bzImage /boot/vmlinuz-$ver-lighty
install -Dm644 .config /boot/config-$ver-lighty
rm -f /lib/modules/$ver-lighty/build
lighty_end
EOF
chroot_run /lighty/build-kernel.sh >"$BUILD/kernel.log" 2>&1 || { tail -n 40 "$BUILD/kernel.log"; die "kernel build failed"; }

done_mark 40-kernel
