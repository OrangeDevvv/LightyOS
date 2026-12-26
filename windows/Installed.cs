using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using Microsoft.Win32;

namespace LightyOS.Setup
{
    class LightyPartition
    {
        public int Disk;
        public uint Number;
        public long Offset;
    }

    static class Installed
    {
        const string Label = "lighty-root";
        const string EntryName = "LightyOS";
        const string UpdateFolder = "LightyOS Update";
        const string UpdateMagic = "LIGHTYOS-UPDATE-V1";

        public static List<LightyPartition> Find()
        {
            var found = new List<LightyPartition>();
            foreach (LightyPartition partition in Storage.Partitions())
            {
                try
                {
                    using (FileStream disk = Native.OpenDisk(partition.Disk, false))
                    {
                        var data = new byte[4096];
                        disk.Position = partition.Offset;
                        if (disk.Read(data, 0, data.Length) == data.Length && IsRoot(data)) found.Add(partition);
                    }
                }
                catch (Exception e) when (e is IOException || e is Win32Exception || e is UnauthorizedAccessException)
                {
                }
            }
            return found;
        }

        public static bool IsRoot(byte[] start)
        {
            const int superblock = 1024;
            return start.Length >= superblock + 136 && start[superblock + 56] == 0x53 && start[superblock + 57] == 0xEF &&
                Encoding.ASCII.GetString(start, superblock + 120, 16).TrimEnd('\0') == Label;
        }

        static string SystemRoot => Path.GetPathRoot(Environment.SystemDirectory);

        static string Folder => Path.Combine(SystemRoot, UpdateFolder);

        public static void PrepareUpdate(ProgressHandler progress, CancellationToken cancel, Action pointOfNoReturn)
        {
            string path = ReleaseImage.Obtain(progress, cancel);
            if (new DriveInfo(SystemRoot).AvailableFreeSpace < ReleaseImage.Size + 512 * Storage.Mib)
                throw new SetupException("There is not enough free space on " + SystemRoot + " for the update (" + Storage.Human(ReleaseImage.Size) + ").");
            cancel.ThrowIfCancellationRequested();
            pointOfNoReturn();
            progress("Copying the update", -1);
            Directory.CreateDirectory(Folder);
            string request = Path.Combine(Folder, "update.cfg");
            File.Delete(request);
            Unlock();
            foreach (string old in Directory.GetFiles(Folder, "*.iso")) File.Delete(old);
            File.Copy(path, Path.Combine(Folder, ReleaseImage.FileName));
            Unlock();
            File.WriteAllText(request, UpdateMagic + "\n" + ReleaseImage.Version + " " + ReleaseImage.FileName + " " + ReleaseImage.Size + " " + ReleaseImage.Sha256 + "\n", new UTF8Encoding(false));
            SetupJob.SetFastStartup(0);
            if (Native.IsUefi)
            {
                Native.EnableFirmwareAccess();
                Firmware.BootOnce(EntryName);
            }
            ReleaseImage.DeleteCache();
        }

        public static void Uninstall(ProgressHandler progress)
        {
            SystemDrive drive = Storage.FindSystemDrive();
            List<LightyPartition> partitions = Find();
            if (partitions.Count == 0) throw new SetupException("LightyOS was not found on this PC.");
            if (Storage.IsEncrypted(drive.Letter))
                throw new SetupException("Drive " + drive.Letter + ": is encrypted with BitLocker or device encryption. Turn encryption off in Windows Settings, wait until it finishes and try again.");
            if (!Native.IsUefi && partitions.Any(p => p.Disk != drive.Disk))
                throw new SetupException("LightyOS is on a different disk than Windows. Choose the Windows disk first in the firmware settings of this PC, then delete the LightyOS partition in Disk Management.");

            progress("Repairing the Windows start files", -1);
            if (Native.IsUefi) RestoreUefi();
            else RestoreBios(drive);

            progress("Deleting LightyOS", -1);
            foreach (LightyPartition partition in partitions) Storage.DeletePartition(partition);

            progress("Giving the space back to Windows", -1);
            drive = Storage.FindSystemDrive();
            if (drive.MaxSize - drive.Size >= Storage.Mib) Storage.Resize(drive, drive.MaxSize);
            Forget();
        }

        static void RestoreUefi()
        {
            Native.EnableFirmwareAccess();
            Tool("bcdboot.exe", "\"" + Environment.GetFolderPath(Environment.SpecialFolder.Windows) + "\"");
            string letter = FreeLetter();
            Tool("mountvol.exe", letter + " /S");
            try
            {
                string efi = letter + "\\EFI\\";
                string ours = efi + "LightyOS\\grubx64.efi";
                string fallback = efi + "BOOT\\BOOTX64.EFI";
                string windows = efi + "Microsoft\\Boot\\bootmgfw.efi";
                if (!File.Exists(windows)) throw new SetupException("The Windows start files could not be restored. LightyOS was not removed.");
                if (File.Exists(ours) && File.Exists(fallback) && File.ReadAllBytes(ours).SequenceEqual(File.ReadAllBytes(fallback)))
                    File.Copy(windows, fallback, true);
                Firmware.RemoveEntries(EntryName);
                Firmware.RemoveSetupEntry();
                if (Directory.Exists(efi + SystemPartition.SetupFolder)) Directory.Delete(efi + SystemPartition.SetupFolder, true);
                if (Directory.Exists(efi + "LightyOS")) Directory.Delete(efi + "LightyOS", true);
            }
            finally
            {
                Tool("mountvol.exe", letter + " /D");
            }
        }

        static void RestoreBios(SystemDrive drive)
        {
            LegacyBoot.RemoveSetupEntry();
            Tool("bcdboot.exe", "\"" + Environment.GetFolderPath(Environment.SpecialFolder.Windows) + "\"");
            Tool("bootsect.exe", "/nt60 SYS /mbr /force");
            using (FileStream disk = Native.OpenDisk(drive.Disk, false))
            {
                if (Encoding.ASCII.GetString(LegacyBoot.ReadSector(disk, drive.SectorSize), 0, 440).Contains("GRUB"))
                    throw new SetupException("The Windows boot sector could not be restored. LightyOS was not removed.");
            }
        }

        internal static string FreeLetter()
        {
            var used = new HashSet<char>(DriveInfo.GetDrives().Select(d => char.ToUpperInvariant(d.Name[0])));
            for (char letter = 'Z'; letter > 'C'; letter--)
                if (!used.Contains(letter)) return letter + ":";
            throw new SetupException("There is no free drive letter.");
        }

        internal static void Tool(string name, string arguments)
        {
            if (LegacyBoot.RunTool(name, arguments, out string output) != 0)
                throw new SetupException(name + " failed: " + output.Trim());
        }

        static void Unlock()
        {
            foreach (string file in Directory.GetFiles(Folder)) File.SetAttributes(file, FileAttributes.Normal);
        }

        static void Forget()
        {
            SetupJob.ForgetState();
            try
            {
                if (!Directory.Exists(Folder)) return;
                Unlock();
                Directory.Delete(Folder, true);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
            }
        }
    }
}
