#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
mapfile -t files < <(grep -rlIE -m1 '^#!.*\b(ba)?sh\b' --exclude-dir={.git,build,out,bin,obj} .)
shellcheck -x -s bash -S warning "${files[@]}"
gcc -fsyntax-only -Wall -Wextra -Werror src/padkeys.c
