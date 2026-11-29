#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 00-fetch && exit 0

wl=$CACHE/wget-list-systemd
md5=$CACHE/md5sums
[ -s "$wl" ] || curl -fsSL "$MLFS_WGET" -o "$wl"
[ -s "$md5" ] || curl -fsSL "$MLFS_MD5" -o "$md5"

log "downloading MLFS sources"
while IFS= read -r url; do
    [ -n "$url" ] || continue
    f=$SRC_CACHE/$(basename "$url")
    [ -s "$f" ] && continue
    if curl -fL --retry 5 --retry-delay 3 -o "$f.part" "$url"; then mv "$f.part" "$f"; else warn "failed: $url"; fi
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
    f=$SRC_CACHE/$(basename "$url")
    [ -s "$f" ] && continue
    if curl -fL --retry 5 --retry-delay 3 -o "$f.part" "$url"; then mv "$f.part" "$f"; else warn "failed: $url"; fi
done <"$CACHE/extra.sources"

done_mark 00-fetch
