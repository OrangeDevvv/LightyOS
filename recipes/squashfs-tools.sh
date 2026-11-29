set -eo pipefail
. /lighty/env.sh
lighty_begin squashfs-tools 4.7.5
cd /sources
rm -rf squashfs-tools-4.7.5
tar xf squashfs-tools-4.7.5.tar.gz
cd squashfs-tools-4.7.5/squashfs-tools
make XZ_SUPPORT=0 LZO_SUPPORT=0 LZ4_SUPPORT=0 LZMA_XZ_SUPPORT=0 ZSTD_SUPPORT=1 GZIP_SUPPORT=1 COMP_DEFAULT=zstd
make INSTALL_PREFIX=/usr install
cd /sources
rm -rf squashfs-tools-4.7.5
lighty_end
