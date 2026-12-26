#!/usr/bin/env bash

UP_ROOT=${UP_ROOT:-}
UP_URL=${UP_URL:-https://github.com/OrangeDevvv/LightyOS/releases}
UP_DIR=$UP_ROOT/var/lib/lighty/update
UP_STAGE=$UP_ROOT/.lighty-new
UP_ISO=${UP_ISO:-/run/lighty/update-iso}
UP_WINDOWS=${UP_WINDOWS:-/run/lighty/windows}
UP_REQUEST="LightyOS Update/update.cfg"
UP_MAGIC=LIGHTYOS-UPDATE-V1
UP_UNPACKED=$((2600 * 1048576))

up_progress() { printf 'XXX\n%s\n%s\nXXX\n' "$1" "$2"; }

up_current() { cat "$UP_ROOT/usr/share/lighty/version"; }

up_is_newer() {
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1)" = "$2" ]
}

up_read_manifest() {
    UP_VER="" UP_NAME="" UP_SIZE="" UP_SUM=""
    read -r UP_VER UP_NAME UP_SIZE UP_SUM _ <"$1" || true
    [[ $UP_VER =~ ^[0-9]+(\.[0-9]+)+$ ]] && [[ $UP_NAME =~ ^[A-Za-z0-9][A-Za-z0-9._-]*\.iso$ ]] &&
        [[ $UP_SIZE =~ ^[1-9][0-9]{0,11}$ ]] && [[ $UP_SUM =~ ^[0-9a-f]{64}$ ]]
}

up_fetch_manifest() {
    mkdir -p "$UP_DIR"
    curl -fsSL --proto '=https' --max-time 30 "$UP_URL/latest/download/latest.txt" -o "$UP_DIR/latest.txt" 2>/dev/null ||
        fail "The update server could not be reached. Check the internet connection."
    up_read_manifest "$UP_DIR/latest.txt" || fail "The update information is damaged. Try again later."
}

up_free_bytes() { df --output=avail -B1 "$1" | tail -n1 | tr -d ' '; }

up_download() {
    local iso=$UP_DIR/$UP_NAME have=0 pid need
    find "$UP_DIR" -maxdepth 1 -name '*.iso' ! -name "$UP_NAME" -delete
    [ ! -f "$iso" ] || have=$(stat -c %s "$iso")
    [ "$have" -le "$UP_SIZE" ] || { rm -f "$iso"; have=0; }
    need=$((UP_SIZE - have + UP_UNPACKED))
    [ "$(up_free_bytes "$UP_DIR")" -gt "$need" ] || fail "There is not enough free space. LightyOS needs $((need / 1000000000 + 1)) GB to update. Uninstall a game and try again."
    if [ "$have" -lt "$UP_SIZE" ]; then
        curl -fsL --proto '=https' --retry 5 --retry-delay 3 --connect-timeout 20 --speed-limit 1000 --speed-time 60 -C - \
            "$UP_URL/download/v$UP_VER/$UP_NAME" -o "$iso" &
        pid=$!
        while kill -0 "$pid" 2>/dev/null; do
            have=$(stat -c %s "$iso" 2>/dev/null || echo 0)
            up_progress $((have * 40 / UP_SIZE)) "Downloading LightyOS $UP_VER ($((have / 1000000)) of $((UP_SIZE / 1000000)) MB)"
            sleep 1
        done
        wait "$pid" || fail "The download stopped. Check the internet connection and try again. It continues where it stopped."
    fi
    UP_SOURCE=$iso
}

up_check_image() {
    up_progress 40 "Checking the update"
    [ "$(stat -c %s "$UP_SOURCE")" = "$UP_SIZE" ] && [ "$(sha256sum "$UP_SOURCE" | cut -d' ' -f1)" = "$UP_SUM" ] && return 0
    case $UP_SOURCE in "$UP_DIR"/*) rm -f "$UP_SOURCE" ;; esac
    fail "The update is damaged. Nothing was changed. Try again."
}

up_windows_open() {
    local dev
    mkdir -p "$UP_WINDOWS"
    while IFS= read -r dev; do
        mount -t ntfs3 -o ro "$dev" "$UP_WINDOWS" 2>/dev/null || continue
        if [ "$(head -n1 "$UP_WINDOWS/$UP_REQUEST" 2>/dev/null | tr -d '\r')" = "$UP_MAGIC" ]; then
            return 0
        fi
        umount "$UP_WINDOWS"
    done < <(blkid -t TYPE=ntfs -o device)
    return 1
}

up_windows_close() { umount "$UP_WINDOWS" 2>/dev/null || true; }

up_windows_manifest() {
    mkdir -p "$UP_DIR"
    sed -n 2p "$UP_WINDOWS/$UP_REQUEST" | tr -d '\r' >"$UP_DIR/windows.txt"
    up_read_manifest "$UP_DIR/windows.txt" || return 1
    UP_SOURCE=$UP_WINDOWS/${UP_REQUEST%/*}/$UP_NAME
    [ -f "$UP_SOURCE" ]
}

up_etc_sums() {
    local base=$1 f
    (cd "$base/etc" && find . -mindepth 1 \( -type f -o -type l \) -print | LC_ALL=C sort) | while IFS= read -r f; do
        f=${f#./}
        printf '%s  %s\n' "$(up_etc_id "$base/etc/$f")" "$f"
    done
}

up_etc_id() {
    if [ -L "$1" ]; then
        printf 'link:%s' "$(readlink "$1")" | sha256sum | cut -d' ' -f1
    elif [ -f "$1" ]; then
        sha256sum <"$1" | cut -d' ' -f1
    else
        echo none
    fi
}

up_etc_is_personal() {
    case $1 in
        fstab | hostname | hosts | adjtime | localtime | machine-id | mtab | resolv.conf | vconsole.conf | locale.conf | ld.so.cache) ;;
        passwd | passwd- | group | group- | shadow | shadow- | gshadow | gshadow- | subuid* | subgid*) ;;
        default/grub | modprobe.d/nvidia.conf | lighty/* | ssh/ssh_host_*) ;;
        systemd/system/getty@tty1.service.d/*) ;;
        *) return 1 ;;
    esac
}

up_replace() {
    local from=$1 to=$2
    mkdir -p "$(dirname "$to")"
    rm -rf "$to.lighty-tmp"
    cp -a "$from" "$to.lighty-tmp"
    mv -fT "$to.lighty-tmp" "$to"
}

up_merge_etc() {
    local new=$1 sums=$2 etc=$UP_ROOT/etc f id sum
    local -A old=()
    if [ -f "$sums" ]; then
        while read -r sum f; do old[$f]=$sum; done <"$sums"
    fi
    while IFS= read -r f; do
        f=${f#./}
        if [ ! -e "$etc/$f" ] && [ ! -L "$etc/$f" ]; then
            [ -z "${old[$f]:-}" ] || continue
            up_replace "$new/etc/$f" "$etc/$f"
            continue
        fi
        up_etc_is_personal "$f" && continue
        id=$(up_etc_id "$etc/$f")
        [ "$id" != "$(up_etc_id "$new/etc/$f")" ] || continue
        if [ ! -f "$sums" ] || [ "$id" = "${old[$f]:-}" ]; then
            up_replace "$new/etc/$f" "$etc/$f"
        fi
    done < <(cd "$new/etc" && find . -mindepth 1 \( -type f -o -type l \) -print)
    for f in "${!old[@]}"; do
        if [ ! -e "$new/etc/$f" ] && [ ! -L "$new/etc/$f" ] && ! up_etc_is_personal "$f" && [ "$(up_etc_id "$etc/$f")" = "${old[$f]}" ]; then
            rm -f "$etc/$f"
        fi
    done
}

up_merge_accounts() {
    local new=$1 name line
    for name in group gshadow passwd shadow; do
        [ -f "$new/etc/$name" ] && [ -f "$UP_ROOT/etc/$name" ] || continue
        cp -a "$UP_ROOT/etc/$name" "$UP_ROOT/etc/$name.lighty-tmp"
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            grep -q "^${line%%:*}:" "$UP_ROOT/etc/$name" || printf '%s\n' "$line" >>"$UP_ROOT/etc/$name.lighty-tmp"
        done <"$new/etc/$name"
        mv -f "$UP_ROOT/etc/$name.lighty-tmp" "$UP_ROOT/etc/$name"
    done
}

up_kernel_of() { find "$1/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -n1; }

up_install_boot() {
    local kver=$1
    cp "$UP_ISO/boot/vmlinuz" "$UP_ROOT/boot/lighty-kernel.tmp"
    cp "$UP_ISO/boot/initramfs.img" "$UP_ROOT/boot/lighty-initramfs.tmp"
    sync
    mv -f "$UP_ROOT/boot/lighty-initramfs.tmp" "$UP_ROOT/boot/initramfs-$kver.img"
    mv -f "$UP_ROOT/boot/lighty-kernel.tmp" "$UP_ROOT/boot/vmlinuz-$kver"
}

up_link_modules() {
    local dir name
    for dir in "$1/usr/lib/modules"/*/; do
        name=$(basename "$dir")
        [ -e "$2/usr/lib/modules/$name" ] || cp -al "$dir" "$2/usr/lib/modules/$name"
    done
}

up_unpack() {
    local kver
    mkdir -p "$UP_ISO"
    mount -o ro,loop "$UP_SOURCE" "$UP_ISO" || fail "The update could not be opened. Nothing was changed."
    rm -rf "$UP_STAGE"
    [ "$(up_free_bytes "${UP_ROOT:-/}")" -gt "$UP_UNPACKED" ] || fail "There is not enough free space to update. Uninstall a game and try again."
    unsquashfs -f -n -percentage -d "$UP_STAGE" "$UP_ISO/lighty/rootfs.squashfs" 2>/dev/null | tr '\r' '\n' |
        while read -r p; do
            if [[ $p =~ ^[0-9]+$ ]]; then up_progress $((45 + p * 40 / 100)) "Unpacking LightyOS $UP_VER"; fi
        done || fail "The update could not be unpacked. Nothing was changed."
    [ -x "$UP_STAGE/usr/bin/lighty" ] && [ "$(cat "$UP_STAGE/usr/share/lighty/version")" = "$UP_VER" ] || fail "The update is not valid. Nothing was changed."
    if [ -f "$UP_ROOT/etc/modprobe.d/nvidia.conf" ] || compgen -G "$UP_ROOT/usr/lib/modules/*/*/nvidia*" >/dev/null || compgen -G "$UP_ROOT/usr/lib/libnvidia-glcore.so*" >/dev/null; then
        if [ -f "$UP_ISO/nvidia.tar.zst" ]; then
            tar --zstd -xf "$UP_ISO/nvidia.tar.zst" -C "$UP_STAGE" || fail "The NVIDIA driver could not be unpacked. Nothing was changed."
        fi
    fi
    if [ -d "$UP_ROOT/usr/local" ]; then cp -an "$UP_ROOT/usr/local/." "$UP_STAGE/usr/local/" 2>/dev/null || true; fi
    kver=$(up_kernel_of "$UP_STAGE")
    [ -n "$kver" ] || fail "The update is not valid. Nothing was changed."
    depmod -b "$UP_STAGE" "$kver"
    printf '%s %s\n' "$UP_VER" "$kver" >"$UP_STAGE/target"
    up_progress 88 "Preparing the new system"
    sync
    up_link_modules "$UP_STAGE" "$UP_ROOT"
    up_link_modules "$UP_ROOT" "$UP_STAGE"
    up_install_boot "$kver"
    sync
    umount "$UP_ISO"
    mv "$UP_STAGE/target" "$UP_DIR/pending"
    sync
}

up_exchange() {
    [ "$(cat "$UP_STAGE/usr/share/lighty/version")" = "$1" ] || return 0
    [ "$(up_current)" != "$1" ] || return 0
    mv --exchange -T "$UP_STAGE/usr" "$UP_ROOT/usr"
    sync
}

up_make_menu() {
    grub-mkconfig -o "$UP_ROOT/boot/grub/grub.cfg.new" >/dev/null 2>&1 && grep -q "vmlinuz-$1" "$UP_ROOT/boot/grub/grub.cfg.new" || return 1
    mv -f "$UP_ROOT/boot/grub/grub.cfg.new" "$UP_ROOT/boot/grub/grub.cfg"
    sync
}

up_remove_old_kernels() {
    local f
    for f in "$UP_ROOT"/boot/vmlinuz-* "$UP_ROOT"/boot/initramfs-*.img "$UP_ROOT"/usr/lib/modules/*; do
        case $f in */vmlinuz-"$1" | */initramfs-"$1".img | */modules/"$1") ;; *) rm -rf "$f" ;; esac
    done
}

up_finish() {
    local ver kver f
    [ -f "$UP_DIR/pending" ] || return 0
    read -r ver kver <"$UP_DIR/pending"
    if [ ! -d "$UP_STAGE/usr" ] || [ -z "$kver" ]; then
        rm -f "$UP_DIR/pending"
        return 0
    fi
    up_progress 90 "Installing LightyOS $ver"
    up_exchange "$ver"
    [ "$(up_current)" = "$ver" ] || fail "The update could not be installed. Your current system was not changed."
    up_progress 93 "Updating the settings"
    up_merge_etc "$UP_STAGE" "$UP_STAGE/usr/share/lighty/etc.sums"
    up_merge_accounts "$UP_STAGE"
    cp -an "$UP_STAGE/var/." "$UP_ROOT/var/" 2>/dev/null || true
    for f in "$UP_STAGE"/*; do
        [ -e "$UP_ROOT/${f##*/}" ] || [ -L "$UP_ROOT/${f##*/}" ] || cp -a "$f" "$UP_ROOT/"
    done
    ldconfig ${UP_ROOT:+-r "$UP_ROOT"}
    sync
    up_progress 96 "Updating the start menu"
    up_make_menu "$kver" || fail "The start menu could not be updated. Choose Update again to finish."
    up_remove_old_kernels "$kver"
    up_make_menu "$kver" || fail "The start menu could not be updated. Choose Update again to finish."
    rm -f "$UP_DIR/pending"
    rm -rf "$UP_STAGE"
    find "$UP_DIR" -maxdepth 1 -name '*.iso' -delete
    sync
    up_progress 100 "LightyOS $ver is installed"
}

up_apply() {
    up_is_newer "$(up_current)" "$UP_VER" || fail "LightyOS is already up to date."
    up_check_image
    up_unpack
    if [ -f "$UP_STAGE/usr/lib/lighty/updatelib.sh" ]; then
        . "$UP_STAGE/usr/lib/lighty/updatelib.sh"
    fi
    up_finish
}
