set -eo pipefail
. /lighty/env.sh
lighty_begin dialog 1.3-20260721
cd /sources
rm -rf dialog-1.3-20260721
tar xf dialog-1.3-20260721.tgz
cd dialog-1.3-20260721
./configure --prefix=/usr --with-ncursesw --disable-nls
make
make install
cd /sources
rm -rf dialog-1.3-20260721
lighty_end
