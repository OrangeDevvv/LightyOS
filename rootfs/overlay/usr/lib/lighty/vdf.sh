#!/usr/bin/env bash

vdf_flatten() {
    awk '
    function tokens(s, out,    n, m, t) {
        n = 0
        while (match(s, /"([^"\\]|\\.)*"/)) {
            t = substr(s, RSTART + 1, RLENGTH - 2)
            gsub(/\\n/, "\n", t)
            gsub(/\\t/, "\t", t)
            gsub(/\\\\/, "\\", t)
            gsub(/\\"/, "\"", t)
            out[++n] = t
            s = substr(s, RSTART + RLENGTH)
        }
        return n
    }
    function path(    i, p) {
        p = ""
        for (i = 1; i <= depth; i++) p = p (i > 1 ? "/" : "") stack[i]
        return p
    }
    {
        sub(/\r$/, "")
        if ($0 ~ /^[ \t]*\{[ \t]*$/) {
            stack[++depth] = pending
            pending = ""
            next
        }
        if ($0 ~ /^[ \t]*\}[ \t]*$/) {
            if (depth > 0) depth--
            next
        }
        if ($0 !~ /^[ \t]*"/) next
        n = tokens($0, tk)
        if (n == 1) {
            pending = tk[1]
        } else if (n >= 2) {
            p = path()
            printf "%s%s%s\t%s\n", p, (p == "" ? "" : "/"), tk[1], tk[2]
        }
    }'
}

vdf_get() {
    local key=$1
    vdf_flatten | awk -F '\t' -v k="$key" '$1 == k { sub(/^[^\t]*\t/, ""); print; exit }'
}

vdf_children() {
    local prefix=$1
    vdf_flatten | awk -F '\t' -v p="$prefix/" '
        index($1, p) == 1 { rest = substr($1, length(p) + 1); split(rest, a, "/"); if (!(a[1] in seen)) { seen[a[1]] = 1; print a[1] } }'
}

acf_get() {
    vdf_get "AppState/$1"
}

compat_inject() {
    local file=$1 tool=${2:-proton_experimental} tmp
    if vdf_flatten <"$file" | awk -F '\t' '$1 ~ /\/CompatToolMapping\/0\/name$/ && $2 != "" { f = 1 } END { exit !f }'; then
        return 0
    fi
    tmp=$(mktemp)
    awk '
    /^[ \t]*"CompatToolMapping"[ \t]*\r?$/ { inmap = 1 }
    inmap && !skip && /^[ \t]*"0"[ \t]*\r?$/ { skip = 1; next }
    skip { if ($0 ~ /^[ \t]*\}[ \t]*\r?$/) { skip = 0; inmap = 0 } next }
    inmap && /^[ \t]*\}[ \t]*\r?$/ && --depth == 0 { inmap = 0 }
    inmap && /^[ \t]*\{[ \t]*\r?$/ { depth++ }
    { print }' "$file" >"$tmp"
    cat "$tmp" >"$file"
    awk -v tool="$tool" '
    function entry(ind) {
        printf "%s\"0\"\n%s{\n%s\t\"name\"\t\t\"%s\"\n%s\t\"config\"\t\t\"\"\n%s\t\"priority\"\t\t\"75\"\n%s}\n", ind, ind, ind, tool, ind, ind, ind
    }
    function jp(    i, p) {
        p = ""
        for (i = 1; i <= depth; i++) p = p (i > 1 ? "/" : "") stack[i]
        return p
    }
    { sub(/\r$/, "") }
    $0 ~ /^[ \t]*"[^"]*"[ \t]*$/ { match($0, /"[^"]*"/); pending = substr($0, RSTART + 1, RLENGTH - 2) }
    /^[ \t]*\{[ \t]*$/ {
        stack[++depth] = pending
        print
        p = jp()
        if (p ~ /\/CompatToolMapping$/) { entry("\t\t\t\t\t"); done = 1 }
        else if (p ~ /\/Valve\/Steam$/ && !hascompat) {
            printf "\t\t\t\"CompatToolMapping\"\n\t\t\t{\n"
            entry("\t\t\t\t")
            printf "\t\t\t}\n"
            done = 1
        }
        next
    }
    /^[ \t]*\}[ \t]*$/ { if (depth > 0) depth--; print; next }
    { print }' hascompat="$(grep -c '"CompatToolMapping"' "$file" || true)" "$file" >"$tmp"
    cat "$tmp" >"$file"
    rm -f "$tmp"
}
