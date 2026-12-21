#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 20-system && exit 0

trap umount_kernfs EXIT

chown -R root:root "$LFS"/{usr,lib,lib32,var,etc,tools,lib64,sbin,bin} 2>/dev/null || true
mount_kernfs

mkdir -p "$LFS"/{boot,home,mnt,opt,srv,efi}
mkdir -p "$LFS"/etc/{opt,sysconfig} "$LFS"/lib/firmware "$LFS"/media/{floppy,cdrom}
mkdir -p "$LFS"/usr/{,local/}{include,src}
mkdir -p "$LFS"/usr/lib/locale "$LFS"/usr/local/{bin,lib,lib32,sbin}
mkdir -p "$LFS"/var/{cache,local,log,mail,opt,spool} "$LFS"/var/lib/{color,misc,locate}
install -d -m 0750 "$LFS/root"
install -d -m 1777 "$LFS/tmp" "$LFS/var/tmp"
ln -sfv /run "$LFS/var/run"
ln -sfv /run/lock "$LFS/var/lock"

cat >"$LFS/etc/passwd" <<'EOF'
root:x:0:0:root:/root:/bin/bash
bin:x:1:1:bin:/dev/null:/usr/bin/false
daemon:x:6:6:Daemon User:/dev/null:/usr/bin/false
messagebus:x:18:18:D-Bus Message Daemon User:/run/dbus:/usr/bin/false
systemd-journal-gateway:x:73:73:systemd Journal Gateway:/:/usr/bin/false
systemd-journal-remote:x:74:74:systemd Journal Remote:/:/usr/bin/false
systemd-journal-upload:x:75:75:systemd Journal Upload:/:/usr/bin/false
systemd-network:x:76:76:systemd Network Management:/:/usr/bin/false
systemd-resolve:x:77:77:systemd Resolver:/:/usr/bin/false
systemd-timesync:x:78:78:systemd Time Synchronization:/:/usr/bin/false
systemd-coredump:x:79:79:systemd Core Dumper:/:/usr/bin/false
uuidd:x:80:80:UUID Generation Daemon User:/dev/null:/usr/bin/false
systemd-oom:x:81:81:systemd Out Of Memory Daemon:/:/usr/bin/false
nobody:x:65534:65534:Unprivileged User:/dev/null:/usr/bin/false
EOF

cat >"$LFS/etc/group" <<'EOF'
root:x:0:
bin:x:1:daemon
sys:x:2:
kmem:x:3:
tape:x:4:
tty:x:5:
daemon:x:6:
floppy:x:7:
disk:x:8:
lp:x:9:
dialout:x:10:
audio:x:11:
video:x:12:
utmp:x:13:
clock:x:14:
cdrom:x:15:
adm:x:16:
messagebus:x:18:
systemd-journal:x:23:
input:x:24:
mail:x:34:
kvm:x:61:
systemd-journal-gateway:x:73:
systemd-journal-remote:x:74:
systemd-journal-upload:x:75:
systemd-network:x:76:
systemd-resolve:x:77:
systemd-timesync:x:78:
systemd-coredump:x:79:
uuidd:x:80:
systemd-oom:x:81:
wheel:x:97:
render:x:98:
netdev:x:99:
users:x:999:
nogroup:x:65534:
EOF

touch "$LFS"/var/log/{btmp,lastlog,faillog,wtmp}
chgrp utmp "$LFS/var/log/lastlog" 2>/dev/null || chown 0:13 "$LFS/var/log/lastlog"
chmod 664 "$LFS/var/log/lastlog"
chmod 600 "$LFS/var/log/btmp"

cat >"$LFS/lighty/env.sh" <<EOF
set +h
umask 022
export LC_ALL=POSIX
export LIGHTY_SRC=/sources
export LIGHTY_TRACK=1
export MAKEFLAGS="-j$JOBS"
export NINJAJOBS="$JOBS"
export CFLAGS="$LIGHTY_CFLAGS"
export CXXFLAGS="$LIGHTY_CFLAGS"
export PATH=/usr/bin:/usr/sbin
export XORG_PREFIX=/usr
export XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"
. /lighty/pkg.sh
EOF
cp "$LIGHTY_ROOT/lib/pkg.sh" "$LFS/lighty/pkg.sh"
cp -n "$SRC_CACHE"/* "$LFS/sources/" 2>/dev/null || true
printf '%s\n' "$LIGHTY_MARCH" >"$LFS/lighty/march"
[ -e "$LFS/etc/mtab" ] || ln -s /proc/self/mounts "$LFS/etc/mtab"
[ -e "$LFS/etc/hosts" ] || printf '127.0.0.1 localhost lighty\n::1 localhost\n' >"$LFS/etc/hosts"
cp /etc/resolv.conf "$LFS/etc/resolv.conf" 2>/dev/null || true

mapfile -t pages < <(grep -v '^$' "$LIGHTY_ROOT/config/lfs-chroot.list")
for p in "${pages[@]}"; do
    s=$(slug_of "$p")
    [ -f "$STATE/chroot-$s.done" ] && [ -z "${FORCE:-}" ] && continue
    log "system: $p"
    book2sh gen --wget-list "$CACHE/wget-list-systemd" --subst-dir "$LIGHTY_ROOT/config/subst" "$p" "$SCRIPTS/chroot-$s.sh"
    install -m 755 "$SCRIPTS/chroot-$s.sh" "$LFS/lighty/chroot-$s.sh"
    chroot_run "/lighty/chroot-$s.sh" >"$BUILD/chroot-$s.log" 2>&1 || { tail -n 40 "$BUILD/chroot-$s.log"; die "failed: $p (log: $BUILD/chroot-$s.log)"; }
    : >"$STATE/chroot-$s.done"
done

done_mark 20-system
