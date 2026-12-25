# LightyOS

A minimal Linux From Scratch based system for running Steam games.
It boots into a tty menu (bash + dialog) with no desktop and no session manager. Steam only runs inside gamescope while playing.

## Status

Work in progress. GitHub Actions builds the ISO and publishes it as a pre-release; it has been installed and booted in a virtual machine, but not tested on real hardware.

## Controls

The menu and the installer work with a keyboard or a gamepad.

| Gamepad | Action |
| --- | --- |
| D-pad or left stick | Move |
| A or Start | Select |
| B | Back |
| X | Delete |
| Y | Space |
| Select | Next field |
| LB / RB | Page up / down |

Text fields open an on-screen keyboard. Wi-Fi and Bluetooth controllers are set up from lists in the menu.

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
