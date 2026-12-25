set -eo pipefail
. /lighty/env.sh
lighty_begin liberation-fonts 2.1.5
cd /sources
rm -rf liberation-fonts-ttf-2.1.5
tar xf liberation-fonts-ttf-2.1.5.tar.gz
install -Dm644 liberation-fonts-ttf-2.1.5/*.ttf -t /usr/share/fonts/liberation
if command -v fc-cache >/dev/null; then fc-cache; fi
rm -rf liberation-fonts-ttf-2.1.5
lighty_end
