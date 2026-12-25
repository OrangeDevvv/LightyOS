#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 30-extra && exit 0
trap umount_kernfs EXIT
mount_kernfs

fetch() {
    local url=$1 out=$2
    if ! valid_download "$SRC_CACHE/$out"; then
        curl -fL "${CURL_LIMITS[@]}" -o "$SRC_CACHE/$out.part" "$url"
        valid_download "$SRC_CACHE/$out.part" "$out" || die "unusable download: $url"
        mv "$SRC_CACHE/$out.part" "$SRC_CACHE/$out"
    fi
    cp "$SRC_CACHE/$out" "$LFS/sources/$out"
}

fetch https://github.com/ccache/ccache/releases/download/v4.14.4/ccache-4.14.4-linux-x86_64-musl-static.tar.xz ccache-4.14.4-linux-x86_64-musl-static.tar.xz
fetch https://github.com/mesonbuild/meson/releases/download/1.12.0/meson-1.12.0.tar.gz meson-1.12.0.tar.gz
fetch https://invisible-island.net/archives/dialog/dialog-1.3-20260721.tgz dialog-1.3-20260721.tgz
fetch https://xorg.freedesktop.org/archive/individual/app/xkbcomp-1.5.0.tar.xz xkbcomp-1.5.0.tar.xz
fetch https://xcb.freedesktop.org/dist/xcb-util-wm-0.4.2.tar.xz xcb-util-wm-0.4.2.tar.xz
fetch https://gitlab.freedesktop.org/libdecor/libdecor/-/releases/0.2.5/downloads/libdecor-0.2.5.tar.xz libdecor-0.2.5.tar.xz
fetch https://github.com/plougher/squashfs-tools/archive/refs/tags/4.7.5.tar.gz squashfs-tools-4.7.5.tar.gz
fetch https://busybox.net/downloads/busybox-1.38.0.tar.bz2 busybox-1.38.0.tar.bz2
fetch https://ftp.debian.org/debian/pool/main/o/os-prober/os-prober_1.85.tar.xz os-prober_1.85.tar.xz
fetch https://mirrors.edge.kernel.org/pub/linux/libs/ell/ell-0.83.tar.xz ell-0.83.tar.xz
fetch https://mirrors.edge.kernel.org/pub/linux/network/wireless/iwd-3.12.tar.xz iwd-3.12.tar.xz
fetch https://sourceforge.net/projects/terminus-font/files/terminus-font-4.49/terminus-font-4.49.1.tar.gz/download terminus-font-4.49.1.tar.gz
fetch https://github.com/liberationfonts/liberation-fonts/files/7261482/liberation-fonts-ttf-2.1.5.tar.gz liberation-fonts-ttf-2.1.5.tar.gz

if [ ! -s "$SRC_CACHE/gamescope.tar.zst" ] || [ ! -f "$SRC_CACHE/gamescope.wraps" ]; then
    tag=$(git ls-remote --tags --refs https://github.com/ValveSoftware/gamescope.git | sed 's#.*refs/tags/##' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1)
    gd=$BUILD/gamescope-src
    rm -rf "$gd"
    git clone --depth 1 --branch "$tag" --recurse-submodules --shallow-submodules https://github.com/ValveSoftware/gamescope.git "$gd"
    for w in glm stb; do
        url=$(sed -n 's/^url *= *//p' "$gd/subprojects/$w.wrap")
        rev=$(sed -n 's/^revision *= *//p' "$gd/subprojects/$w.wrap")
        git init -q "$gd/subprojects/$w"
        git -C "$gd/subprojects/$w" fetch -q --depth 1 "$url" "$rev"
        git -C "$gd/subprojects/$w" checkout -q FETCH_HEAD
        cp -r "$gd/subprojects/packagefiles/$w/." "$gd/subprojects/$w/"
    done
    tar -C "$gd" --exclude=.git -I 'zstd -19' -cf "$SRC_CACHE/gamescope.tar.zst" .
    printf '%s\n' "$tag" >"$SRC_CACHE/gamescope.version"
    : >"$SRC_CACHE/gamescope.wraps"
fi
cp "$SRC_CACHE/gamescope.tar.zst" "$SRC_CACHE/gamescope.version" "$LFS/sources/"

run_recipe() {
    local r=$1
    if [ -f "$STATE/recipe-$r.done" ] && [ -z "${FORCE:-}" ]; then return 0; fi
    log "recipe: $r"
    install -m755 "$LIGHTY_ROOT/recipes/$r.sh" "$LFS/lighty/recipe-$r.sh"
    chroot_run "/lighty/recipe-$r.sh" >"$BUILD/recipe-$r.log" 2>&1 || { tail -n 40 "$BUILD/recipe-$r.log"; die "recipe failed: $r (log: $BUILD/recipe-$r.log)"; }
    : >"$STATE/recipe-$r.done"
}

cp -n "$SRC_CACHE"/* "$LFS/sources/" 2>/dev/null || true
mkdir -p "$LFS/lighty/ccache/bin" "$LFS/lighty/ccache-data"
tar -xf "$SRC_CACHE/ccache-4.14.4-linux-x86_64-musl-static.tar.xz" -C "$LFS/lighty/ccache/bin" --strip-components=1 --wildcards '*/ccache'
for c in gcc g++ cc c++; do ln -sfn ccache "$LFS/lighty/ccache/bin/$c"; done
if ! grep -q CCACHE_DIR "$LFS/lighty/env.sh"; then
    cat >>"$LFS/lighty/env.sh" <<'EOF'
export PATH=/lighty/ccache/bin:$PATH
export CCACHE_DIR=/lighty/ccache-data
export CCACHE_MAXSIZE=3G
EOF
fi

install -d "$LFS/etc/pam.d"
cp "$LIGHTY_ROOT"/rootfs/overlay/etc/pam.d/* "$LFS/etc/pam.d/"

run_recipe meson

mapfile -t pages <"$CACHE/extra.pages"
for p in "${pages[@]}"; do
    [ -n "$p" ] || continue
    s=$(slug_of "$p")
    if [ -f "$STATE/extra-$s.done" ] && [ -z "${FORCE:-}" ] && [ ! -f "$LIGHTY_ROOT/config/subst/$s.sed" ]; then continue; fi
    book2sh gen --wget-list "$CACHE/wget-list-systemd" --subst-dir "$LIGHTY_ROOT/config/subst" "$p" "$SCRIPTS/extra-$s.sh"
    if [ -f "$STATE/extra-$s.done" ] && [ -z "${FORCE:-}" ] && cmp -s "$SCRIPTS/extra-$s.sh" "$LFS/lighty/extra-$s.sh"; then continue; fi
    rm -f "$STATE/extra-$s.done"
    log "extra: $p"
    install -m755 "$SCRIPTS/extra-$s.sh" "$LFS/lighty/extra-$s.sh"
    chroot_run "/lighty/extra-$s.sh" >"$BUILD/extra-$s.log" 2>&1 || { tail -n 40 "$BUILD/extra-$s.log"; die "failed: $p (log: $BUILD/extra-$s.log; add it to config/skip.list if optional)"; }
    : >"$STATE/extra-$s.done"
done

mapfile -t recipes < <(grep -v '^$' "$LIGHTY_ROOT/config/recipes.list")
for r in "${recipes[@]}"; do
    run_recipe "$r"
done

done_mark 30-extra
