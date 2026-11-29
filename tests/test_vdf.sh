#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/../rootfs/overlay/usr/lib/lighty/vdf.sh"
fail=0
check() {
    if [ "$2" != "$3" ]; then
        printf 'FAIL %s: expected [%s] got [%s]\n' "$1" "$2" "$3"
        fail=1
    else
        printf 'ok   %s\n' "$1"
    fi
}
fx=$here/fixtures
check name "Team Fortress 2" "$(appinfo_name <"$fx/app_info.txt")"
check installdir "Team Fortress 2" "$(appinfo_installdir <"$fx/app_info.txt")"
check oslist "windows,macos,linux" "$(appinfo_oslist <"$fx/app_info.txt")"
check launch_linux $'hl2.sh\t-game tf -steam' "$(appinfo_launch linux <"$fx/app_info.txt")"
check launch_windows $'hl2.exe\t-steam -game tf' "$(appinfo_launch windows <"$fx/app_info.txt")"
check acf_installdir "Team Fortress 2" "$(acf_get installdir <"$fx/appmanifest_440.acf")"
check acf_appid "440" "$(acf_get appid <"$fx/appmanifest_440.acf")"
tmp=$(mktemp)
cp "$fx/appmanifest_440.acf" "$tmp"
acf_set_installdir "$tmp" ".lighty-dl-440"
check acf_set ".lighty-dl-440" "$(acf_get installdir <"$tmp")"
check acf_set_name "Team Fortress 2" "$(acf_get name <"$tmp")"
cp "$fx/config.vdf" "$tmp"
compat_inject "$tmp"
compat_inject "$tmp"
check compat_name "proton_experimental" "$(vdf_get InstallConfigStore/Software/Valve/Steam/CompatToolMapping/0/name <"$tmp")"
check compat_once "1" "$(grep -c '"CompatToolMapping"' "$tmp")"
check compat_keep "0" "$(vdf_get InstallConfigStore/Software/Valve/Steam/AutoUpdateWindowStart <"$tmp")"
rm -f "$tmp"
check platforms "windows linux" "$(store_platforms <"$fx/platforms.json")"
check search "$(printf '220\tHalf-Life 2\n999\tSay "Hi" Game')" "$(store_search_parse <"$fx/search.json")"
exit "$fail"
