#!/usr/bin/env bash
set -eo pipefail
. /lighty/env.sh
lighty_begin xcb-util-wm 0.4.2
cd /sources
rm -rf xcb-util-wm-0.4.2
tar xf xcb-util-wm-0.4.2.tar.xz
cd xcb-util-wm-0.4.2
./configure --prefix=/usr --disable-static
make
make install
cd /sources
rm -rf xcb-util-wm-0.4.2
lighty_end
