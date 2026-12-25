set -eo pipefail
. /lighty/env.sh
ver=$(cat /sources/gamescope.version)
lighty_begin gamescope "$ver"
cd /sources
rm -rf gamescope-src
mkdir gamescope-src
tar xf gamescope.tar.zst -C gamescope-src
cd gamescope-src
sed -i "s/^vcs_tag = .*/vcs_tag = '$ver'/" src/meson.build
meson setup build --prefix=/usr --buildtype=release -Dwrap_mode=nodownload -Dbenchmark=disabled -Denable_openvr_support=false -Denable_tests=false -Denable_zenity=false -Dpipewire=enabled
ninja -C build
ninja -C build install
cd /sources
rm -rf gamescope-src
lighty_end
