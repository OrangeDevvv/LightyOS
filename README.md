# LightyOS

A small Linux system that only runs Steam games. It starts in a text menu, with no desktop, and opens Steam in gamescope when you play. Built from source following Linux From Scratch.

> LightyOS is in testing. It has only been tried in virtual machines so far, so back up your files before installing it.

## Install

You need a 64-bit PC with 4 GB of memory and Secure Boot turned off.

**From Windows:** download `LightyOS-Setup.exe` from the [releases](https://github.com/OrangeDevvv/LightyOS/releases) and open it. There is nothing to install. It can:

- install LightyOS on this PC next to Windows (UEFI only, without BitLocker)
- create a USB drive that installs LightyOS on another PC

You can choose the settings in Windows or when LightyOS starts. The program is not signed, so Windows may show a SmartScreen warning.

**From any system:** write the ISO to a USB drive and start the PC from it.

```
sudo dd if=lightyos-DATE-x86_64.iso of=/dev/sdX bs=4M conv=fsync status=progress
```

When another system is installed, a menu lets you choose which one to start.

## Controls

Everything works with a keyboard or a gamepad.

| Gamepad | Action |
| --- | --- |
| D-pad or left stick | Move |
| A or Start | Select |
| B | Back |
| X | Delete |
| Y | Space |
| Select | Next field |
| LB / RB | Page up / down |

The start menu that chooses the system needs a keyboard.

## Build

```
./build.sh
```

This needs Docker with `--privileged`. To build without it, run `tools/setup-host.sh` and then `./build.sh --inside` as root on Debian or Ubuntu. Use `--only STAGE`, `--from STAGE` or `--force` to repeat parts of the build. The ISO is written to `out/`.

The Windows installer needs the .NET 8 SDK:

```
dotnet build windows/LightyOS-Setup.csproj -c Release
```

## Source

| Folder | Contents |
| --- | --- |
| `scripts/` | Build stages |
| `config/`, `recipes/` | Package lists and build steps |
| `kernel/`, `initramfs/` | Kernel configuration and early boot |
| `rootfs/overlay/` | Menu, installer and system files |
| `windows/` | Windows installer |
| `tools/` | Build helpers |
