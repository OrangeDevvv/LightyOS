# LightyOS

A small Linux system that only runs Steam games. It starts in a text menu, with no desktop, and opens Steam in gamescope when you play. Built from source following Linux From Scratch.

> LightyOS is in testing. It has only been tried in virtual machines so far, so back up your files before installing it.

## Install

You need a 64-bit PC with 4 GB of memory, a processor with SSE4.2 (most made since 2009) and a graphics card with Vulkan. Both UEFI and older BIOS PCs work. If the PC has Secure Boot, turn it off.

**From Windows:** download `LightyOS-Setup.exe` from the [releases](https://github.com/OrangeDevvv/LightyOS/releases) and open it. It needs Windows 10 or 11. There is nothing to install. It can:

- install LightyOS on this PC next to Windows (without BitLocker)
- create a USB drive that installs LightyOS on another PC

You can choose the settings in Windows or when LightyOS starts. The program is not signed, so Windows may show a SmartScreen warning.

**From any system:** write the ISO to a USB drive and start the PC from it.

```
sudo dd if=lightyos-DATE-x86_64.iso of=/dev/sdX bs=4M conv=fsync status=progress
```

When another system is installed, a menu lets you choose which one to start.

## Update

Choose **Update** in the LightyOS menu to look for a new version and install it, or open `LightyOS-Setup.exe` in Windows and choose **Update LightyOS**. Games, accounts and settings are kept. LightyOS never looks for updates in the background.

## Uninstall

Open `LightyOS-Setup.exe` in Windows and choose **Uninstall LightyOS**. It deletes LightyOS and its games, repairs the Windows startup files and gives the space back to Windows.

## Windows games

Windows games run with Proton. It is on by default for every game that has no Linux version, and Steam downloads it with the first one you install. To use another Proton version for one game, open its **Properties > Compatibility** in Steam.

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
