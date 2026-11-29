#!/usr/bin/env bash

LIGHTY_LIB=${LIGHTY_LIB:-/usr/lib/lighty}
. "$LIGHTY_LIB/vdf.sh"

STEAM_ROOT=${STEAM_ROOT:-$HOME/.local/share/Steam}
STEAM_LIB=$STEAM_ROOT/steamapps
STEAM_COMMON=$STEAM_LIB/common
CMD_DIR=${CMD_DIR:-$HOME/.local/share/lighty/steamcmd}
CONF_DIR=${CONF_DIR:-$HOME/.config/lighty}
GAMES_DIR=$CONF_DIR/games
STEAMCMD_URL=https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz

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

steam_user() {
    conf_get "$CONF_DIR/steam.conf" user
}

valid_appid() {
    case ${1:-} in '' | *[!0-9]*) return 1 ;; esac
    [ "${#1}" -le 10 ]
}

steamcmd_ensure() {
    [ -x "$CMD_DIR/steamcmd.sh" ] && return 0
    mkdir -p "$CMD_DIR"
    curl -fsSL "$STEAMCMD_URL" | tar -xz -C "$CMD_DIR"
}

steamcmd_pty() {
    script -qfec "$(printf '%q ' "$CMD_DIR/steamcmd.sh" "$@")" /dev/null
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

store_platforms_for() {
    curl -fsSL --max-time 20 "https://store.steampowered.com/api/appdetails?appids=$1&filters=platforms" | store_platforms
}

pick_platform() {
    case " $1 " in
        *" linux "*) echo linux ;;
        *" windows "*) echo windows ;;
        *) echo "" ;;
    esac
}

fetch_app_info() {
    local id=$1 user
    user=$(steam_user)
    [ -n "$user" ] || return 1
    steamcmd_pty +@NoPromptForPassword 1 +login "$user" +app_info_update 1 +app_info_print "$id" +quit | tr -d '\r'
}

progress_gauge() {
    tr '\r' '\n' | awk '
        match($0, /progress: [0-9]+(\.[0-9]+)?/) {
            v = substr($0, RSTART + 10, RLENGTH - 10) + 0
            printf "XXX\n%d\n%s\nXXX\n", v, "Downloading... " int(v) "%"
            fflush()
        }'
}

game_conf() {
    printf '%s/%s.conf\n' "$GAMES_DIR" "$1"
}

list_games() {
    local f id
    [ -d "$GAMES_DIR" ] || return 0
    for f in "$GAMES_DIR"/*.conf; do
        [ -f "$f" ] || continue
        id=$(basename "$f" .conf)
        printf '%s\t%s\n' "$id" "$(conf_get "$f" name)"
    done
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
