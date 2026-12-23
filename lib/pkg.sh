#!/usr/bin/env bash

LIGHTY_STATE_DIR=${LIGHTY_STATE_DIR:-/var/lib/lighty}
LIGHTY_PKG_DIR=${LIGHTY_PKG_DIR:-/pkgs}
LIGHTY_TRACK=${LIGHTY_TRACK:-1}

lighty_begin() {
    PKG_NAME=$(printf '%s' "$1" | tr 'A-Z ' 'a-z-')
    PKG_VERSION=$2
    [ "$LIGHTY_TRACK" = 1 ] || return 0
    mkdir -p "$LIGHTY_STATE_DIR/files" "$LIGHTY_PKG_DIR"
    PKG_STAMP=$LIGHTY_STATE_DIR/stamp.$PKG_NAME
    : >"$PKG_STAMP"
    sleep 1
}

lighty_end() {
    [ "$LIGHTY_TRACK" = 1 ] || return 0
    local list=$LIGHTY_STATE_DIR/files/$PKG_NAME.list
    find / -xdev \( -path /sources -o -path /tmp -o -path /pkgs -o -path /lighty -o -path /root -o -path "$LIGHTY_STATE_DIR" -o -path /build \) -prune -o \( -type f -o -type l \) -newer "$PKG_STAMP" -print | sort >"$list"
    if command -v zstd >/dev/null 2>&1 && [ -s "$list" ]; then
        tar --no-recursion --zstd -cf "$LIGHTY_PKG_DIR/$PKG_NAME-$PKG_VERSION.tar.zst" -T "$list" 2>/dev/null || true
    fi
    { grep -v "^$PKG_NAME " "$LIGHTY_STATE_DIR/manifest" 2>/dev/null || true; printf '%s %s\n' "$PKG_NAME" "$PKG_VERSION"; } | sort >"$LIGHTY_STATE_DIR/manifest.new"
    mv "$LIGHTY_STATE_DIR/manifest.new" "$LIGHTY_STATE_DIR/manifest"
    rm -f "$PKG_STAMP"
}

lighty_pkg_list() { cat "$LIGHTY_STATE_DIR/manifest"; }

lighty_pkg_files() { cat "$LIGHTY_STATE_DIR/files/$1.list"; }

lighty_pkg_remove() {
    local name=$1 f
    [ -f "$LIGHTY_STATE_DIR/files/$name.list" ] || { echo "unknown package $name" >&2; return 1; }
    while IFS= read -r f; do rm -f -- "$f"; done <"$LIGHTY_STATE_DIR/files/$name.list"
    rm -f "$LIGHTY_STATE_DIR/files/$name.list"
    { grep -v "^$name " "$LIGHTY_STATE_DIR/manifest" || true; } >"$LIGHTY_STATE_DIR/manifest.new"
    mv "$LIGHTY_STATE_DIR/manifest.new" "$LIGHTY_STATE_DIR/manifest"
}

lighty_pkg_audit() {
    local name f missing=0
    for name in $(cut -d' ' -f1 "$LIGHTY_STATE_DIR/manifest"); do
        while IFS= read -r f; do
            [ -e "$f" ] || [ -L "$f" ] || { printf 'missing: %s (%s)\n' "$f" "$name"; missing=1; }
        done <"$LIGHTY_STATE_DIR/files/$name.list"
    done
    return "$missing"
}

lighty_pkg_restore() {
    tar --zstd -xpf "$1" -C /
}

as_root() { "$@"; }
