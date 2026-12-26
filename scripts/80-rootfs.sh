#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 80-rootfs && exit 0

R=$BUILD/rootfs
rm -rf "$R"
mkdir -p "$R"
rsync -aHAX --exclude='/dev/*' --exclude='/proc/*' --exclude='/sys/*' --exclude='/run/*' --exclude='/sources' --exclude='/tools' --exclude='/pkgs' --exclude='/lighty' --exclude='/tmp/*' "$LFS/" "$R/"
mkdir -p "$R"/{dev,proc,sys,run,tmp,efi}
chmod 1777 "$R/tmp"

rsync -a --chown=root:root "$LIGHTY_ROOT/rootfs/overlay/" "$R/"
mapfile -t uids < <(awk -F: '{ print $3 }' "$R/etc/passwd")
mapfile -t gids < <(awk -F: '{ print $3 }' "$R/etc/group")
mapfile -t uid_filter < <(printf '!\n-uid\n%s\n' "${uids[@]}")
mapfile -t gid_filter < <(printf '!\n-gid\n%s\n' "${gids[@]}")
find "$R" -xdev "${uid_filter[@]}" -exec chown -h root {} +
find "$R" -xdev "${gid_filter[@]}" -exec chgrp -h root {} +
for f in usr/bin/grub-mount usr/bin/lighty usr/bin/lighty-play usr/bin/lighty-steam-run usr/bin/lighty-steam-login usr/bin/lighty-steam-library usr/lib/lighty/installer usr/lib/lighty/lighty-sys usr/lib/lighty/live-session; do
    [ -f "$R/$f" ] && chmod 755 "$R/$f"
done
chmod 440 "$R/etc/sudoers.d/lighty"

install -m644 "$LIGHTY_ROOT/src/padkeys.c" "$R/tmp/padkeys.c"
read -ra cflags <<<"$LIGHTY_CFLAGS"
chroot "$R" /usr/bin/gcc "${cflags[@]}" -o /usr/lib/lighty/padkeys /tmp/padkeys.c
rm -f "$R/tmp/padkeys.c"

theme=$R/usr/share/grub/themes/lightyos
fonts=$(dirname "$(find "$R/usr/share/fonts" -name LiberationSans-Regular.ttf -print -quit)")
grub-mkfont -n "Lighty Body" -s 18 -o "$theme/body.pf2" "$fonts/LiberationSans-Regular.ttf"
grub-mkfont -n "Lighty Menu" -s 28 -o "$theme/menu.pf2" "$fonts/LiberationSans-Regular.ttf"
grub-mkfont -n "Lighty Title" -s 44 -o "$theme/title.pf2" "$fonts/LiberationSans-Bold.ttf"
find "$R/etc/grub.d" -type f ! -name '00_header' -exec chmod 644 {} +
chmod 755 "$R/etc/grub.d/10_lightyos" "$R/etc/grub.d/30_systems"

ver=$(cat "$LFS/lighty/kernel-version")
mkdir -p "$R/usr/share/lighty" "$R/etc/lighty"
printf '%s\n' "$BUILD_DATE" >"$R/usr/share/lighty/version"
sed -i "s/^VERSION_ID=.*/VERSION_ID=$BUILD_DATE/" "$R/etc/os-release" 2>/dev/null || true
printf 'lighty\n' >"$R/etc/hostname"
printf 'LANG=en_US.UTF-8\n' >"$R/etc/locale.conf"
printf 'KEYMAP=us\nFONT=ter-v16n\n' >"$R/etc/vconsole.conf"
ln -sf /usr/share/zoneinfo/UTC "$R/etc/localtime"

chroot "$R" /usr/sbin/pwconv
chroot "$R" /usr/sbin/grpconv
sed -i 's#^root:[^:]*:#root:*:#' "$R/etc/shadow"

for u in systemd-networkd.service systemd-resolved.service iwd.service bluetooth.service fstrim.timer lighty-perf.service lighty-live.service lighty-pad.service; do
    systemctl --root="$R" enable "$u" 2>/dev/null || warn "cannot enable $u"
done
systemctl --root="$R" mask systemd-networkd-wait-online.service 2>/dev/null || true
ln -sf /run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"

log "shrinking"
rm -f "$R/usr/lib/locale/locale-archive"
chroot "$R" /usr/bin/localedef -i en_US -f UTF-8 en_US.UTF-8
chroot "$R" /usr/bin/localedef -i C -f UTF-8 C.UTF-8
rm -rf "$R"/usr/share/{doc,man,info,gtk-doc,help} "$R"/usr/doc "$R"/usr/man
find "$R/usr/share/locale" -mindepth 1 -maxdepth 1 ! -name 'en*' -exec rm -rf {} + 2>/dev/null || true
rm -rf "$R/usr/share/i18n" "$R/usr/share/aclocal" "$R/usr/share/pkgconfig/.keep"
find "$R/usr/lib/locale" -mindepth 1 -maxdepth 1 ! -name 'en_US*' ! -name 'locale-archive' -exec rm -rf {} + 2>/dev/null || true
find "$R" -xdev \( -name '*.a' -o -name '*.la' -o -name '*.pyc' \) -delete 2>/dev/null || true
rm -rf "$R"/usr/include "$R"/usr/lib/pkgconfig "$R"/usr/lib32/pkgconfig "$R"/usr/share/pkgconfig "$R"/usr/lib/cmake "$R"/usr/lib32/cmake "$R"/usr/share/cmake*
rm -rf "$R"/usr/lib/gcc "$R"/usr/libexec/gcc "$R"/usr/lib32/gcc "$R"/usr/x86_64-pc-linux-gnu "$R"/usr/lib/ldscripts
for t in gcc g++ cpp c++ cc c99 c89 gcov gcov-dump gcov-tool gcc-ar gcc-nm gcc-ranlib lto-dump x86_64-pc-linux-gnu-gcc x86_64-pc-linux-gnu-g++ \
    ld ld.bfd ld.gold as ar nm objdump objcopy ranlib readelf strip size strings addr2line c++filt elfedit gprof gold dwp ld.bfd \
    make m4 bison yacc flex lex autoconf automake aclocal libtool libtoolize pkgconf pkg-config ninja meson autoreconf autoheader autom4te \
    bc gettext msgfmt xgettext msgmerge gperf texinfo makeinfo info install-info perl perlbug cpan pod2man; do
    rm -f "$R/usr/bin/$t" "$R/usr/bin/"*-"$t" 2>/dev/null || true
done
rm -rf "$R"/usr/lib/perl5 "$R"/usr/share/{automake*,autoconf,libtool,gettext*,texinfo,perl5,bison,aclocal*}
if [ "$WITH_PYTHON" != 1 ]; then
    rm -rf "$R"/usr/lib/python3* "$R"/usr/bin/python* "$R"/usr/bin/pydoc* "$R"/usr/bin/pip "$R"/usr/bin/pip3 "$R"/usr/bin/pip3.* "$R"/usr/include/python*
fi
rm -rf "$R"/usr/share/{bash-completion,zsh,fish,vala,gdb,gcc-*,licenses,readline,tabset} 2>/dev/null || true
find "$R/usr/share/terminfo" -mindepth 2 ! -name linux ! -name 'vt100' ! -name 'vt220' ! -name 'xterm*' ! -name dumb ! -name 'screen*' -delete 2>/dev/null || true
rm -rf "$R"/usr/bin/{llvm-*,*clang*,c-index-test,diagtool,cmake,ccmake,ctest,cpack} "$R"/usr/lib{,32}/libclang* "$R"/usr/lib{,32}/libLTO* "$R/usr/lib/clang" "$R/usr/share/gir-1.0" "$R/usr/share/vulkan/registry" "$R/usr/share/texi2any"
[ -e "$R/usr/lib/steam/bin_steamdeps.py" ] && ln -sfn /usr/bin/true "$R/usr/lib/steam/bin_steamdeps.py"

log "stripping"
find "$R" -xdev -type f \( -perm -u+x -o -name '*.so*' -o -name '*.ko' \) -print0 2>/dev/null | while IFS= read -r -d '' f; do
    case $(head -c4 "$f" 2>/dev/null | od -An -c | tr -d ' ') in
        '177ELF'*) case $f in *.ko) strip --strip-debug "$f" 2>/dev/null || true ;; *) strip --strip-unneeded "$f" 2>/dev/null || true ;; esac ;;
    esac
done
rm -rf "$R/usr/lib/debug"

rm -f "$R/var/lib/lighty/stamp."* 2>/dev/null || true
rm -rf "$R/var/cache"/* "$R/var/log"/* "$R/root"/.[a-z]* 2>/dev/null || true
mkdir -p "$R/var/log"

(. "$R/usr/lib/lighty/updatelib.sh" && up_etc_sums "$R") >"$BUILD/etc.sums"
install -m644 "$BUILD/etc.sums" "$R/usr/share/lighty/etc.sums"

du -sm "$R" | cut -f1 >"$BUILD/rootfs.mb"
done_mark 80-rootfs
