#!/usr/bin/env bash

. "$(dirname "${BASH_SOURCE[0]}")/osk.sh"

SYS_NET=${SYS_NET:-/sys/class/net}

net_msg() { dialog --backtitle "$BT" --msgbox "$1" 12 70; }
net_wait() { dialog --backtitle "$BT" --infobox "$1" 7 60; }

wifi_device() {
    local d
    for d in "$SYS_NET"/*; do
        if [ -e "$d/phy80211" ]; then
            printf '%s\n' "${d##*/}"
            return 0
        fi
    done
    return 1
}

wifi_parse() {
    local line re='^[[:space:]]*(>[[:space:]]+)?(.*[^[:space:]])[[:space:]]{2,}(open|psk|wep|8021x)([[:space:]]+(\**))?[[:space:]]*$'
    sed -e 's/\x1b\[1;90m\**\x1b\[0m//g' -e 's/\x1b\[[0-9;]*m//g' | while IFS= read -r line; do
        [[ $line =~ $re ]] || continue
        printf '%s\t%s\t%s\n' "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[5]}"
    done
}

wifi_connect() {
    local dev=$1 ssid=$2 pass=${3:-}
    if [ -n "$pass" ]; then
        iwctl --dont-ask --passphrase "$pass" station "$dev" connect "$ssid" </dev/null >/dev/null 2>&1 || return 1
    else
        iwctl --dont-ask station "$dev" connect "$ssid" </dev/null >/dev/null 2>&1 || return 1
    fi
}

wifi_menu() {
    local dev ssid sec bars sel pass n
    local -a items ssids secs
    dev=$(wifi_device) || {
        net_msg "No Wi-Fi adapter was found.\n\nUse a network cable or a supported adapter."
        return 1
    }
    while :; do
        net_wait "Searching for Wi-Fi networks..."
        iwctl device "$dev" set-property Powered on >/dev/null 2>&1
        iwctl station "$dev" scan >/dev/null 2>&1
        sleep 4
        items=()
        ssids=()
        secs=()
        n=0
        while IFS=$'\t' read -r ssid sec bars; do
            ssids+=("$ssid")
            secs+=("$sec")
            items+=("$n" "$(printf '%-32s %-5s %s' "$ssid" "$sec" "$bars")")
            n=$((n + 1))
        done < <(iwctl station "$dev" get-networks 2>/dev/null | wifi_parse)
        items+=(again "Search again")
        sel=$(dialog --backtitle "$BT" --menu "Select Wi-Fi" 20 70 12 "${items[@]}" 3>&1 1>&2 2>&3) || return 1
        [ "$sel" != again ] || continue
        ssid=${ssids[sel]}
        sec=${secs[sel]}
        pass=""
        case $sec in
            open) ;;
            psk) pass=$(osk "Password for $ssid (empty = saved password)" "" 1) || continue ;;
            *)
                net_msg "This network uses $sec security, which this menu does not support."
                continue
                ;;
        esac
        net_wait "Connecting to $ssid..."
        if wifi_connect "$dev" "$ssid" "$pass"; then
            net_msg "Connected to $ssid."
            return 0
        fi
        net_msg "Could not connect to $ssid.\n\nCheck the password and try again."
    done
}

bt_parse() {
    local line re='^Device ([0-9A-Fa-f:]{17}) (.+)$'
    sed -e 's/\x1b\[[0-9;]*m//g' | while IFS= read -r line; do
        [[ $line =~ $re ]] || continue
        [ "${BASH_REMATCH[2]}" != "${BASH_REMATCH[1]//:/-}" ] || continue
        printf '%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    done
}

bt_menu() {
    local mac name sel scan
    local -a items
    bluetoothctl power on >/dev/null 2>&1 || {
        net_msg "No Bluetooth adapter was found."
        return 1
    }
    bluetoothctl --timeout 90 scan on >/dev/null 2>&1 &
    scan=$!
    while :; do
        net_wait "Put the controller in pairing mode.\n\nSearching..."
        sleep 8
        items=()
        while IFS=$'\t' read -r mac name; do
            items+=("$mac" "$name")
        done < <(bluetoothctl devices 2>/dev/null | bt_parse)
        items+=(again "Search again")
        sel=$(dialog --backtitle "$BT" --menu "Select a Bluetooth device" 20 70 12 "${items[@]}" 3>&1 1>&2 2>&3) || break
        if [ "$sel" = again ]; then
            kill "$scan" 2>/dev/null
            bluetoothctl --timeout 90 scan on >/dev/null 2>&1 &
            scan=$!
            continue
        fi
        net_wait "Pairing..."
        bluetoothctl --timeout 30 pair "$sel" >/dev/null 2>&1
        bluetoothctl trust "$sel" >/dev/null 2>&1
        bluetoothctl --timeout 20 connect "$sel" >/dev/null 2>&1
        if bluetoothctl info "$sel" 2>/dev/null | grep -q 'Connected: yes'; then
            net_msg "Connected."
            break
        fi
        net_msg "Could not connect. Put the device in pairing mode and try again."
    done
    kill "$scan" 2>/dev/null
    return 0
}
