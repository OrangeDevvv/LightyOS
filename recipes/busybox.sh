set -eo pipefail
. /lighty/env.sh
lighty_begin busybox 1.38.0
cd /sources
rm -rf busybox-1.38.0
tar xf busybox-1.38.0.tar.bz2
cd busybox-1.38.0
make defconfig
sed -i 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/; s/^CONFIG_TC=y/# CONFIG_TC is not set/; s/^CONFIG_FEATURE_HAVE_RPC=y/# CONFIG_FEATURE_HAVE_RPC is not set/' .config
make oldconfig < <(yes "") >/dev/null
make
install -m755 busybox /usr/bin/busybox
cd /sources
rm -rf busybox-1.38.0
lighty_end
