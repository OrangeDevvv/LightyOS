#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export HOME LIGHTY_LIB="$here/../rootfs/overlay/usr/lib/lighty"
HOME=$(mktemp -d)
. "$here/../rootfs/overlay/usr/lib/lighty/steamlib.sh"
fail=0
check() {
    if [ "$2" != "$3" ]; then
        printf 'FAIL %s: expected [%s] got [%s]\n' "$1" "$2" "$3"
        fail=1
    else
        printf 'ok   %s\n' "$1"
    fi
}
mkdir -p "$STEAM_ROOT/config"
check login_none "none" "$(steam_login_complete || echo none)"
cp "$here/fixtures/loginusers.vdf" "$STEAM_ROOT/config/loginusers.vdf"
check login_user "gamer42" "$(steam_login_complete)"
conf_set "$CONF_DIR/x.conf" a 1
conf_set "$CONF_DIR/x.conf" b "two words=x"
conf_set "$CONF_DIR/x.conf" a 3
check conf_a 3 "$(conf_get "$CONF_DIR/x.conf" a)"
check conf_b "two words=x" "$(conf_get "$CONF_DIR/x.conf" b)"
conf_set "$CONF_DIR/gamescope.conf" width 1280
conf_set "$CONF_DIR/gamescope.conf" height 720
conf_set "$CONF_DIR/gamescope.conf" fps 60
conf_set "$CONF_DIR/gamescope.conf" fsr 1
conf_set "$CONF_DIR/gamescope.conf" vrr 1
check gs_opts "-w 1280 -h 720 --framerate-limit 60 -F fsr --adaptive-sync" "$(gs_opts)"
check appid_ok yes "$(valid_appid 730 && echo yes)"
check appid_bad no "$(valid_appid '7;3' && echo yes || echo no)"
mkdir -p "$STEAM_COMMON/Team Fortress 2" "$STEAM_LIB/compatdata/440" "$STEAM_LIB/compatdata/730"
cp "$here/fixtures/appmanifest_440.acf" "$STEAM_LIB/appmanifest_440.acf"
printf '"AppState"\n{\n\t"appid"\t\t"1493710"\n\t"name"\t\t"Proton Experimental"\n\t"StateFlags"\t\t"4"\n}\n' >"$STEAM_LIB/appmanifest_1493710.acf"
check games_list $'440\tTeam Fortress 2' "$(list_games)"
check downloads_idle no "$(downloads_busy && echo yes || echo no)"
printf '"AppState"\n{\n\t"appid"\t\t"730"\n\t"name"\t\t"Half Done"\n\t"StateFlags"\t\t"1026"\n}\n' >"$STEAM_LIB/appmanifest_730.acf"
check downloads_active yes "$(downloads_busy && echo yes || echo no)"
check games_skip_partial $'440\tTeam Fortress 2' "$(list_games)"
uninstall_game 440
check uninstall_dir no "$([ -e "$STEAM_COMMON/Team Fortress 2" ] && echo yes || echo no)"
check uninstall_manifest no "$([ -e "$STEAM_LIB/appmanifest_440.acf" ] && echo yes || echo no)"
check uninstall_keeps_others yes "$([ -d "$STEAM_LIB/compatdata/730" ] && echo yes || echo no)"
steam_logout
check logout none "$(steam_login_complete || echo none)"
mkdir -p "$STEAM_ROOT/virtio/virtio0"
probe='. "$LIGHTY_LIB/steamlib.sh"; printf %s "${MESA_LOADER_DRIVER_OVERRIDE:-native}"'
check gpu_virtual zink "$(env -u MESA_LOADER_DRIVER_OVERRIDE LIGHTY_LIB="$LIGHTY_LIB" VIRTIO_GPU_DIR="$STEAM_ROOT/virtio" bash -c "$probe")"
check gpu_real native "$(env -u MESA_LOADER_DRIVER_OVERRIDE LIGHTY_LIB="$LIGHTY_LIB" VIRTIO_GPU_DIR="$STEAM_ROOT/none" bash -c "$probe")"
exit "$fail"
