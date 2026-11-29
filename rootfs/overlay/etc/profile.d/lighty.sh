if [ "$(tty 2>/dev/null)" = /dev/tty1 ] && [ "$(id -u)" -ne 0 ] && [ -z "${LIGHTY_NO_AUTO:-}" ] && [ -z "${SSH_TTY:-}" ]; then
    exec lighty
fi
