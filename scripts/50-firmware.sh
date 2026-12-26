#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
mkdirs
is_done 50-firmware && cmp -s "$0" "$LFS/lighty/firmware.sh" && exit 0

fwdir=$CACHE/linux-firmware
if [ ! -d "$fwdir/.git" ]; then
    git clone --depth 1 https://gitlab.com/kernel-firmware/linux-firmware.git "$fwdir"
else
    git -C "$fwdir" pull --ff-only || true
fi

dest=$LFS/lib/firmware
rm -rf "$dest"
mkdir -p "$dest"

want=(
    amdgpu
    i915
    xe
    nvidia
    iwlwifi-*
    rtw88
    rtw89
    mediatek/mt76*
    mediatek/mt79*
    mediatek/BT_RAM_CODE_*
    mediatek/WIFI_*
    intel/ibt-*
    intel/sof
    intel/sof-tplg
    intel/sof-ipc4
    intel/sof-ace-tplg
    rtl_bt
    rtlwifi
    ath9k_htc
    ath10k/QCA6174
    ath10k/QCA9377
    ath10k/QCA9888
    ath10k/QCA988X
    brcm/bcm43xx-0.fw
    brcm/bcm43xx_hdr-0.fw
    rt2*.bin
    rt3*.bin
    mt7601u.bin
    regulatory.db
    regulatory.db.p7s
    amd-ucode
    intel-ucode
)

cd "$fwdir"
for pat in "${want[@]}"; do
    for f in $pat; do
        [ -e "$f" ] || continue
        cp -a --parents "$f" "$dest/"
    done
done

find "$dest" -type f \( -name '*.xz' -o -name '*.zst' \) -prune -o -type f -print0 | xargs -0 -r zstd -q -19 --rm
find "$dest" -xtype l -delete

du -sh "$dest" | tee "$BUILD/firmware.size"
cp "$0" "$LFS/lighty/firmware.sh"
done_mark 50-firmware
