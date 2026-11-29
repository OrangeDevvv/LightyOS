set -eo pipefail
. /lighty/env.sh
ver=$(ls /sources/grub-*.tar.xz | sed 's#.*/grub-##; s#\.tar\.xz##' | sort -V | tail -n1)
lighty_begin grub-efi "$ver"
cd /sources
rm -rf "grub-$ver-efi"
mkdir "grub-$ver-efi"
tar xf "grub-$ver.tar.xz" -C "grub-$ver-efi" --strip-components=1
cd "grub-$ver-efi"
unset CFLAGS CXXFLAGS
mkdir -p build
cd build
../configure --prefix=/usr --sysconfdir=/etc --disable-efiemu --disable-werror --with-platform=efi --target=x86_64
make
make install
cd /sources
rm -rf "grub-$ver-efi"
lighty_end
