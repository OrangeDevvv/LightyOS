#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 00-fetch && exit 0

wl=$CACHE/wget-list-systemd
md5=$CACHE/md5sums
[ -s "$wl" ] || curl -fsSL "$MLFS_WGET" -o "$wl"
[ -s "$md5" ] || curl -fsSL "$MLFS_MD5" -o "$md5"

failed=()

fetch_one() {
    local url=$1 f want got base mirror
    local -a mirrors=()
    base=$(basename "$url")
    f=$SRC_CACHE/$base
    want=$(awk -v n="$base" '$2 == n || $2 == "*" n {print $1; exit}' "$md5")
    case $url in
        https://ftp.gnu.org/gnu/* | http://ftp.gnu.org/gnu/*)
            mirrors+=("https://mirrors.kernel.org/gnu/${url#*//ftp.gnu.org/gnu/}" "https://ftpmirror.gnu.org/${url#*//ftp.gnu.org/gnu/}")
            ;;
    esac
    mirrors+=("$url" "https://ftp.osuosl.org/pub/lfs/lfs-packages/13.0/$base" "$url")
    for mirror in "${mirrors[@]}"; do
        if valid_download "$f"; then
            [ -n "$want" ] || return 0
            got=$(md5sum "$f" | cut -d' ' -f1)
            [ "$got" = "$want" ] && return 0
        fi
        rm -f "$f"
        if curl -fL "${CURL_LIMITS[@]}" -o "$f.part" "$mirror"; then mv "$f.part" "$f"; else rm -f "$f.part"; fi
    done
    valid_download "$f" || { rm -f "$f"; warn "failed: $url"; failed+=("$url"); return 0; }
    if [ -n "$want" ]; then
        got=$(md5sum "$f" | cut -d' ' -f1)
        [ "$got" = "$want" ] || warn "checksum mismatch: $base"
    fi
    return 0
}

log "downloading MLFS sources"
while IFS= read -r url; do
    [ -n "$url" ] || continue
    fetch_one "$url"
done <"$wl"

log "verifying md5sums"
(cd "$SRC_CACHE" && grep -F -f <(ls) "$md5" | md5sum -c --quiet -) || warn "some MLFS checksums failed or were missing"

log "downloading GLFS/BLFS sources"
mapfile -t roots < <(grep -v '^$' "$LIGHTY_ROOT/config/roots.list")
book2sh resolve --skip "$LIGHTY_ROOT/config/skip.list" "${roots[@]}" >"$CACHE/extra.pages"
xargs -r python3 -I "$LIGHTY_ROOT/tools/book2sh.py" sources <"$CACHE/extra.pages" >"$CACHE/extra.sources" || warn "some extra sources could not be listed"
while IFS= read -r line; do
    url=${line%%[[:space:]]*}
    case $url in http*) ;; *) continue ;; esac
    fetch_one "$url"
done <"$CACHE/extra.sources"

while IFS= read -r url; do
    [ -n "$url" ] || continue
    fetch_one "$url"
done < <(book2sh list glfs:core/x7lib.html; book2sh list glfs:core/vulkan-sdk.html)

[ "${#failed[@]}" -eq 0 ] || die "unusable downloads: ${failed[*]}"

done_mark 00-fetch
