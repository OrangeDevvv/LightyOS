FROM debian:stable-slim
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential bison gawk texinfo m4 python3 wget curl ca-certificates xz-utils zstd bzip2 patch \
    git rsync file cpio xorriso mtools grub-pc-bin grub-efi-amd64-bin squashfs-tools dosfstools e2fsprogs \
    kmod bc flex libssl-dev libelf-dev libncurses-dev dwarves perl openssl dialog \
    ntfs-3g gdisk parted util-linux shellcheck qemu-system-x86 ovmf systemd udev procps && rm -rf /var/lib/apt/lists/*
RUN ln -sf bash /bin/sh
WORKDIR /work
