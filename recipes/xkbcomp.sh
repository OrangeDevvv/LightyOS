set -eo pipefail
. /lighty/env.sh
lighty_begin xkbcomp 1.5.0
cd /sources
rm -rf xkbcomp-1.5.0
tar xf xkbcomp-1.5.0.tar.xz
cd xkbcomp-1.5.0
./configure --prefix=/usr
make
make install
cd /sources
rm -rf xkbcomp-1.5.0
lighty_end
