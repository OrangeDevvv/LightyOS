set -eo pipefail
. /lighty/env.sh
lighty_begin terminus-font 4.49.1
cd /sources
rm -rf terminus-font-4.49.1
tar xf terminus-font-4.49.1.tar.gz
cd terminus-font-4.49.1
./configure --prefix=/usr
make ter-v16n.psf ter-v32n.psf
install -Dm644 ter-v16n.psf ter-v32n.psf -t /usr/share/consolefonts
cd /sources
rm -rf terminus-font-4.49.1
lighty_end
