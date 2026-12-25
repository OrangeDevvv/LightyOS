set -eo pipefail
. /lighty/env.sh
lighty_begin os-prober 1.85
cd /sources
rm -rf os-prober-1.85
tar xf os-prober_1.85.tar.xz
cd os-prober-1.85
make newns
install -Dm755 os-prober linux-boot-prober -t /usr/bin
install -Dm755 newns /usr/lib/os-prober/newns
install -Dm755 common.sh /usr/share/os-prober/common.sh
for dir in os-probes os-probes/mounted os-probes/init linux-boot-probes linux-boot-probes/mounted; do
    install -dm755 "/usr/lib/$dir"
    find "$dir/common" -maxdepth 1 -type f -exec install -m755 -t "/usr/lib/$dir" {} +
    if [ -d "$dir/x86" ]; then find "$dir/x86" -type f -exec install -m755 -t "/usr/lib/$dir" {} +; fi
done
install -dm755 /var/lib/os-prober
cd /sources
rm -rf os-prober-1.85
lighty_end
