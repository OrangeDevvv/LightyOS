#!/usr/bin/env bash

ANS_MAGIC=LIGHTYOS-ANSWERS-V1

ans_get() {
    awk -v k="$1" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' <<<"$ANS_TEXT"
}

ans_number() {
    local v
    v=$(ans_get "$1")
    [[ $v =~ ^[0-9]{1,15}$ ]] || v=0
    printf '%s\n' "$((10#$v))"
}

ans_valid() {
    [[ $(ans_get hostname) =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]] || return 1
    [[ $(ans_get username) =~ ^[a-z][a-z0-9_]{0,31}$ ]] || return 1
    [[ $(ans_get password) =~ ^\$6\$[./A-Za-z0-9]{8,16}\$[./A-Za-z0-9]{86}$ ]] || return 1
    ! getent passwd "$(ans_get username)" >/dev/null || return 1
    ! getent group "$(ans_get username)" >/dev/null || return 1
    case $ANS_TARGET in
        usb)
            case $ANS_MODE in erase) ;; alongside) [ "$ANS_SIZE_GB" -ge 8 ] || return 1 ;; *) return 1 ;; esac
            ;;
    esac
}

ans_load() {
    ANS_TEXT=""
    ANS_TARGET=""
    ANS_AUTO=0
    ANS_MODE=""
    ANS_SIZE_GB=0
    ANS_START=0
    ANS_SIZE=0
    [ -f "$1" ] || return 0
    ANS_TEXT=$(tr -d '\0\r' <"$1")
    [ "${ANS_TEXT%%$'\n'*}" = "$ANS_MAGIC" ] && [ "$(ans_get state)" = ready ] || return 0
    case $(ans_get target) in
        usb) ANS_TARGET=usb ;;
        pc)
            ANS_START=$(ans_number start)
            ANS_SIZE=$(ans_number size)
            [ -n "$SETUP_DEV" ] || return 0
            if [ "$ANS_START" -gt 0 ]; then
                [ "$ANS_SIZE" -ge 8589934592 ] || return 0
            else
                [ "$(ans_number size_gb)" -ge 8 ] || return 0
            fi
            ANS_TARGET=pc
            ;;
        *) return 0 ;;
    esac
    ANS_MODE=$(ans_get mode)
    ANS_SIZE_GB=$(ans_number size_gb)
    if [ "$(ans_get auto)" = 1 ] && [ ! -e "${ANS_TRIED:-/run/lighty/auto-tried}" ] && ans_valid; then
        ANS_AUTO=1
    fi
}

ans_apply() {
    HOSTNAME_NEW=$(ans_get hostname)
    USERNAME=$(ans_get username)
    PASS_HASH=$(ans_get password)
    KEYMAP=$(ans_get keymap)
    TZ_NEW=$(ans_get timezone)
    MITIGATIONS_OFF=0
    LOCAL_RTC=$HAS_WINDOWS
    if ! [[ $KEYMAP =~ ^[A-Za-z0-9_-]+$ ]] || [ -z "$(find /usr/share/keymaps -name "$KEYMAP.map*" -print -quit)" ]; then
        KEYMAP=us
    fi
    if ! [[ $TZ_NEW =~ ^[A-Za-z0-9_+/-]+$ ]] || [ ! -f "/usr/share/zoneinfo/$TZ_NEW" ]; then
        TZ_NEW=UTC
    fi
}

ans_consume() {
    local dev=$1 offset
    offset=$(ans_number offset)
    [ -b "$dev" ] || [ -f "$dev" ] || return 1
    [ "$offset" -gt 0 ] && [ $((offset % 2048)) -eq 0 ] || return 1
    [ "$(dd if="$dev" bs=2048 skip=$((offset / 2048)) count=1 2>/dev/null | head -c "${#ANS_MAGIC}" | tr -d "\0")" = "$ANS_MAGIC" ] || return 1
    printf '%-4095s\n' "$(printf '%s\nstate=done\n' "$ANS_MAGIC")" | dd of="$dev" bs=2048 seek=$((offset / 2048)) conv=notrunc,fsync 2>/dev/null
}
