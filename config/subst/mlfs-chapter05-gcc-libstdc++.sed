s#^mkdir -v build$#tar -xf "$(ls "$LIGHTY_SRC"/gcc-[0-9]*.tar.xz | head -n1)" --strip-components=1\nmkdir -v build#
