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
check platform_linux linux "$(pick_platform 'windows linux')"
check platform_win windows "$(pick_platform 'windows')"
printf 'Update state (0x61) downloading, progress: 42.50 (100 / 235)\r\n' | progress_gauge >"$HOME/g.txt"
check gauge "42" "$(sed -n 2p "$HOME/g.txt")"
exit "$fail"
