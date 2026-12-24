set -eo pipefail
. /lighty/env.sh
lighty_begin meson 1.12.0
cd /sources
rm -rf meson-1.12.0
tar xf meson-1.12.0.tar.gz
cd meson-1.12.0
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps "$PWD"
pip3 install --no-index --find-links dist --upgrade meson
cd /sources
rm -rf meson-1.12.0
lighty_end
