#!/usr/bin/env bash

osk_rows() {
    if [ "$1" = 0 ]; then
        printf '%s\n' '1 2 3 4 5 6 7 8 9 0' 'q w e r t y u i o p' 'a s d f g h j k l -' 'z x c v b n m . _ @'
    else
        printf '%s\n' '1 2 3 4 5 6 7 8 9 0' '! " # $ % & '\'' ( ) *' '+ , - . / : ; < = >' '? [ \ ] ^ { | } ~ `'
    fi
    if [ "$2" = 1 ]; then
        printf '%s\n' 'SHIFT SYM SPACE DEL SHOW OK CANCEL'
    else
        printf '%s\n' 'SHIFT SYM SPACE DEL OK CANCEL'
    fi
}

osk_draw() {
    local r i label shown=$value
    local -a keys
    if [ "$secret" = 1 ] && [ "$show" = 0 ]; then
        shown=${value//?/*}
    fi
    printf '\033[2J\033[H\n  %b\n\n  > %s_\n\n' "$title" "$shown"
    for r in "${!rows[@]}"; do
        read -ra keys <<<"${rows[r]}"
        printf '   '
        for i in "${!keys[@]}"; do
            label=${keys[i]}
            [ "$shift" = 1 ] && [ "${#label}" = 1 ] && label=${label^^}
            if [ "$r" = "$row" ] && [ "$i" = "$col" ]; then
                printf '\033[7m %s \033[0m ' "$label"
            else
                printf ' %s  ' "$label"
            fi
        done
        printf '\n\n'
    done
    printf '  D-pad/arrows: move   A/Enter: press   X: delete   Y: space   B/Esc: cancel\n'
    printf '  A physical keyboard also works: type and press Enter.\n'
}

osk() {
    local title=$1 value=${2:-} secret=${3:-0}
    local tty=${OSK_TTY:-/dev/tty}
    local page=0 shift=0 show=0 typed=0 row=4 col=4 c rest key
    local -a rows keys
    [ "$secret" = 1 ] && col=5
    while :; do
        mapfile -t rows < <(osk_rows "$page" "$secret")
        read -ra keys <<<"${rows[row]}"
        [ "$col" -lt "${#keys[@]}" ] || col=$((${#keys[@]} - 1))
        osk_draw >"$tty"
        IFS= read -rsn1 c || return 1
        case $c in
            $'\e')
                IFS= read -rsn1 -t 0.1 rest || return 1
                [ "$rest" = '[' ] || [ "$rest" = O ] || return 1
                IFS= read -rsn1 -t 0.1 rest || continue
                typed=0
                case $rest in
                    A) row=$(((row + ${#rows[@]} - 1) % ${#rows[@]})) ;;
                    B) row=$(((row + 1) % ${#rows[@]})) ;;
                    C) col=$(((col + 1) % ${#keys[@]})) ;;
                    D) col=$(((col + ${#keys[@]} - 1) % ${#keys[@]})) ;;
                    [0-9]) while IFS= read -rsn1 -t 0.1 rest && [ "$rest" != '~' ]; do :; done ;;
                esac
                ;;
            $'\t') typed=0; col=$(((col + 1) % ${#keys[@]})) ;;
            $'\177' | $'\b') value=${value%?} ;;
            ' ') value+=' ' ;;
            '')
                if [ "$typed" = 1 ]; then
                    printf '%s' "$value"
                    return 0
                fi
                key=${keys[col]}
                case $key in
                    SHIFT) shift=$((1 - shift)) ;;
                    SYM) page=$((1 - page)) ;;
                    SHOW) show=$((1 - show)) ;;
                    SPACE) value+=' ' ;;
                    DEL) value=${value%?} ;;
                    OK)
                        printf '%s' "$value"
                        return 0
                        ;;
                    CANCEL) return 1 ;;
                    *)
                        [ "$shift" = 1 ] && key=${key^^}
                        value+=$key
                        ;;
                esac
                ;;
            [[:print:]])
                value+=$c
                typed=1
                ;;
        esac
    done
}
