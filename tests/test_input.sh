#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export OSK_TTY=/dev/null
. "$here/../rootfs/overlay/usr/lib/lighty/netlib.sh"
fail=0
check() {
    if [ "$2" != "$3" ]; then
        printf 'FAIL %s: expected [%s] got [%s]\n' "$1" "$2" "$3"
        fail=1
    else
        printf 'ok   %s\n' "$1"
    fi
}
type_keys() { printf '%b' "$1" | osk t "${2:-}" "${3:-0}" || printf 'CANCEL'; }
up='\e[A' down='\e[B' right='\e[C' left='\e[D'
check osk_keyboard 'My pass!9' "$(type_keys 'My pass!9\n')"
check osk_default lighty "$(type_keys '\n' lighty)"
check osk_backspace ab "$(type_keys 'abc\177\n')"
check osk_pad_letter b "$(type_keys "$up\n$down\n")"
check osk_pad_shift B "$(type_keys "$left$left$left$left\n$right$right$right$right$up\n$down\n")"
check osk_pad_symbols '%' "$(type_keys "$left$left$left\n$right$right$right$up$up$up\n$down$down$down\n")"
check osk_pad_after_space 'a b' "$(type_keys " $up\n$down\n" a)"
check osk_secret_ok pw "$(type_keys '\n' pw 1)"
check osk_escape CANCEL "$(type_keys 'ab\e')"
check osk_cancel_key CANCEL "$(type_keys "$right\n")"

nets=$(printf '%b' '                               Available networks\n--------------------------------------------------------------------------------\n      Network name                      Security            Signal\n--------------------------------------------------------------------------------\n  \e[1;90m> \e[0m  Home  Net 5G                     psk                 ****\n      Cafe                              open                **\e[1;90m**\e[0m\n      Work                              8021x               ***\e[1;90m*\e[0m\n\n' | wifi_parse)
check wifi_parse $'Home  Net 5G\tpsk\t****\nCafe\topen\t**\nWork\t8021x\t***' "$nets"
check wifi_parse_none '' "$(printf 'No networks available\n' | wifi_parse)"

tmp=$(mktemp -d)
mkdir -p "$tmp/eth0"
check wifi_no_device none "$(SYS_NET=$tmp wifi_device || echo none)"
mkdir -p "$tmp/wlan0/phy80211"
check wifi_device wlan0 "$(SYS_NET=$tmp wifi_device)"
rm -rf "$tmp"

check bt_parse $'AA:BB:CC:DD:EE:FF\tWireless Controller' "$(printf 'Device AA:BB:CC:DD:EE:FF Wireless Controller\nDevice 11:22:33:44:55:66 11-22-33-44-55-66\n' | bt_parse)"
exit "$fail"
