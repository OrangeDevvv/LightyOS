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
check acf_installdir "Team Fortress 2" "$(acf_get installdir <"$fx/appmanifest_440.acf")"
check acf_appid "440" "$(acf_get appid <"$fx/appmanifest_440.acf")"
tmp=$(mktemp)
cp "$fx/appmanifest_440.acf" "$tmp"
cp "$fx/config.vdf" "$tmp"
compat_inject "$tmp"
compat_inject "$tmp"
check compat_name "proton_experimental" "$(vdf_get InstallConfigStore/Software/Valve/Steam/CompatToolMapping/0/name <"$tmp")"
check compat_once "1" "$(grep -c '"CompatToolMapping"' "$tmp")"
check compat_keep "0" "$(vdf_get InstallConfigStore/Software/Valve/Steam/AutoUpdateWindowStart <"$tmp")"
rm -f "$tmp"
exit "$fail"
