# LightyOS

A minimal Linux From Scratch based system for running Steam games.
It boots into a tty menu (bash + dialog) with no desktop and no session manager. Steam only runs inside gamescope while playing.

## Status

Work in progress. The build scripts, installer logic and tests are written; a full image has not been built or booted yet.

## Build

```
./build.sh
```

Needs Docker with `--privileged`, or run `./build.sh --inside` as root on a Linux host (see `tools/setup-host.sh`).
Options: `--only STAGE`, `--from STAGE`, `--force`.

## Tests

```
tests/run.sh
```

Runs shellcheck, unit tests and, as root on Linux, the loop-device partitioning test.

## Layout

- `scripts/` build stages
- `config/` build configuration and package lists
- `recipes/` packages not covered by the books
- `rootfs/overlay/` files shipped in the image (menu, installer, helpers)
- `kernel/`, `initramfs/` kernel config and boot image
- `tools/` generators and helpers
- `tests/` test suite
