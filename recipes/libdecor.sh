#!/usr/bin/env bash
set -eo pipefail
. /lighty/env.sh
lighty_begin libdecor 0.2.5
cd /sources
rm -rf libdecor-0.2.5
tar xf libdecor-0.2.5.tar.xz
cd libdecor-0.2.5
sed -i "/^subdir('plugins')/d" src/meson.build
meson setup build --prefix=/usr --buildtype=release -Ddemo=false -Dgtk=disabled
ninja -C build
ninja -C build install
cd /sources
rm -rf libdecor-0.2.5
lighty_end
