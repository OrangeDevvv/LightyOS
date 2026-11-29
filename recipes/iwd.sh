set -eo pipefail
. /lighty/env.sh
lighty_begin ell 0.83
cd /sources
rm -rf ell-0.83
tar xf ell-0.83.tar.xz
cd ell-0.83
./configure --prefix=/usr
make
make install
cd /sources
rm -rf ell-0.83
lighty_end
lighty_begin iwd 3.12
cd /sources
rm -rf iwd-3.12
tar xf iwd-3.12.tar.xz
cd iwd-3.12
./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-manual-pages
make
make install
cd /sources
rm -rf iwd-3.12
lighty_end
