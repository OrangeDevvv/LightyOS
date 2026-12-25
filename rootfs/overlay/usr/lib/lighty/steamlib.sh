#!/usr/bin/env bash

LIGHTY_LIB=${LIGHTY_LIB:-/usr/lib/lighty}
. "$LIGHTY_LIB/vdf.sh"

STEAM_ROOT=${STEAM_ROOT:-$HOME/.local/share/Steam}
STEAM_LIB=$STEAM_ROOT/steamapps
STEAM_COMMON=$STEAM_LIB/common
CONF_DIR=${CONF_DIR:-$HOME/.config/lighty}
GAMES_DIR=$CONF_DIR/games
VIRTIO_GPU_DIR=${VIRTIO_GPU_DIR:-/sys/bus/virtio/drivers/virtio_gpu}

if compgen -G "$VIRTIO_GPU_DIR/virtio*" >/dev/null; then
    export MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink
fi

conf_get() {
    local file=$1 key=$2
    [ -f "$file" ] || return 0
    awk -F= -v k="$key" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$file"
}

conf_set() {
    local file=$1 key=$2 val=$3 tmp
    mkdir -p "$(dirname "$file")"
    tmp=$(mktemp)
    if [ -f "$file" ]; then grep -v "^${key}=" "$file" >"$tmp" || true; fi
    printf '%s=%s\n' "$key" "$val" >>"$tmp"
    cat "$tmp" >"$file"
    rm -f "$tmp"
}

valid_appid() {
    case ${1:-} in '' | *[!0-9]*) return 1 ;; esac
    [ "${#1}" -le 10 ]
}

steam_login_complete() {
    local f=$STEAM_ROOT/config/loginusers.vdf
    [ -f "$f" ] || return 1
    vdf_flatten <"$f" | awk -F '\t' '
        $1 ~ /\/MostRecent$/ && $2 == "1" { split($1, a, "/"); recent[a[2]] = 1 }
        $1 ~ /\/RememberPassword$/ && $2 == "1" { split($1, a, "/"); rem[a[2]] = 1 }
        $1 ~ /\/AccountName$/ { split($1, a, "/"); name[a[2]] = $2 }
        END { for (i in recent) if (i in rem) { print name[i]; found = 1; exit } exit !found }'
}

game_conf() {
    printf '%s/%s.conf\n' "$GAMES_DIR" "$1"
}

list_games() {
    local acf id name flags
    for acf in "$STEAM_LIB"/appmanifest_*.acf; do
        [ -f "$acf" ] || continue
        flags=$(acf_get StateFlags <"$acf")
        case $flags in '' | *[!0-9]*) continue ;; esac
        [ $((flags & 4)) -ne 0 ] || continue
        id=$(acf_get appid <"$acf")
        name=$(acf_get name <"$acf")
        valid_appid "$id" || continue
        case $name in Proton* | "Steam Linux Runtime"* | "Steamworks "*) continue ;; esac
        printf '%s\t%s\n' "$id" "$name"
    done
}

downloads_busy() {
    local acf flags
    for acf in "$STEAM_LIB"/appmanifest_*.acf; do
        [ -f "$acf" ] || continue
        flags=$(acf_get StateFlags <"$acf")
        [ "$flags" = 4 ] || return 0
    done
    return 1
}

uninstall_game() {
    local id=$1 acf dir
    valid_appid "$id" || return 1
    acf=$STEAM_LIB/appmanifest_$id.acf
    [ -f "$acf" ] || return 1
    dir=$(acf_get installdir <"$acf")
    case $dir in '' | . | .. | */*) ;; *) rm -rf -- "${STEAM_COMMON:?}/$dir" ;; esac
    rm -rf -- "${STEAM_LIB:?}/compatdata/$id" "${STEAM_LIB:?}/shadercache/$id"
    rm -f -- "$acf" "$(game_conf "$id")"
}

steam_logout() {
    rm -f -- "$STEAM_ROOT/config/loginusers.vdf" "$STEAM_ROOT/local.vdf" "$HOME/.steam/registry.vdf"
}

steam_close() {
    local t=0
    if pgrep -x steam >/dev/null 2>&1; then steam -shutdown >/dev/null 2>&1 || true; fi
    while pgrep -x steam >/dev/null 2>&1 && [ "$t" -lt 30 ]; do
        sleep 1
        t=$((t + 1))
    done
    pkill -KILL -x steam 2>/dev/null || true
    pkill -KILL -x steamwebhelper 2>/dev/null || true
}

ensure_compat() {
    local cfg=$STEAM_ROOT/config/config.vdf
    [ -f "$cfg" ] || return 0
    if pgrep -x steam >/dev/null 2>&1; then return 1; fi
    compat_inject "$cfg" proton_experimental
}

gs_opts() {
    local f=$CONF_DIR/gamescope.conf w h fps fsr vrr out=""
    w=$(conf_get "$f" width)
    h=$(conf_get "$f" height)
    fps=$(conf_get "$f" fps)
    fsr=$(conf_get "$f" fsr)
    vrr=$(conf_get "$f" vrr)
    case $w in '' | 0 | *[!0-9]*) ;; *)
        case $h in '' | 0 | *[!0-9]*) ;; *) out="$out -w $w -h $h" ;; esac
        ;;
    esac
    case $fps in '' | 0 | *[!0-9]*) ;; *) out="$out --framerate-limit $fps" ;; esac
    [ "$fsr" = 1 ] && out="$out -F fsr"
    [ "$vrr" = 1 ] && out="$out --adaptive-sync"
    printf '%s\n' "${out# }"
}
