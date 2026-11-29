#!/usr/bin/env bash
set -euo pipefail

printf 'rootfs used (df):\n'
df -h / | tail -n1
printf '\nMemory (free -m):\n'
free -m
printf '\nMemAvailable and used after boot:\n'
awk '/MemTotal/ {t=$2} /MemAvailable/ {a=$2} END {printf "used: %d MiB of %d MiB\n", (t-a)/1024, t/1024}' /proc/meminfo
printf '\nTop RSS processes:\n'
ps -eo rss,comm --sort=-rss | head -n 10
printf '\nInstalled size without ~/.local/share/Steam:\n'
du -xsm --exclude=/home / 2>/dev/null | cut -f1
if [ -d "$HOME/.local/share/Steam" ]; then
    printf 'Steam bootstrap size (MiB): '
    du -sm "$HOME/.local/share/Steam" | cut -f1
fi
