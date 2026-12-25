#!/usr/bin/env bash
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$HERE" || exit 1
fail=0

files=(build.sh lib/*.sh scripts/*.sh recipes/*.sh tools/*.sh tests/*.sh initramfs/init rootfs/overlay/usr/bin/*
    rootfs/overlay/usr/lib/lighty/{installer,lighty-sys,disklib.sh,steamlib.sh,vdf.sh,osk.sh,netlib.sh,live-session})

printf '== shellcheck\n'
shellcheck -x -s bash -S warning "${files[@]}" || fail=1

if command -v gcc >/dev/null 2>&1; then
    printf '== padkeys build\n'
    gcc -fsyntax-only -Wall -Wextra -Werror src/padkeys.c || fail=1
fi

printf '== unit tests\n'
for t in tests/test_vdf.sh tests/test_steamlib.sh tests/test_disklib.sh tests/test_sys.sh tests/test_input.sh; do
    if bash "$t"; then printf 'PASS %s\n' "$t"; else printf 'FAIL %s\n' "$t"; fail=1; fi
done

if [ "$(id -u)" -eq 0 ] && [ "$(uname -s)" = Linux ]; then
    printf '== loop device partitioning\n'
    bash tests/test_loop_shrink.sh || fail=1
else
    printf 'SKIP loop device test (needs Linux root)\n'
fi
exit "$fail"
