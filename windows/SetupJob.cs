using System;
using System.ComponentModel;
using System.IO;
using System.Management;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32;

namespace LightyOS.Setup
{
    static class SetupJob
    {
        public const long StagingSize = 2 * Storage.Gib;
        public const int MinimumGb = 16;
        const string PowerKey = @"SYSTEM\CurrentControlSet\Control\Session Manager\Power";
        const string StateKey = @"SOFTWARE\LightyOS Setup";

        public static string CheckComputer(out bool secureBoot)
        {
            secureBoot = false;
            if (RuntimeInformation.OSArchitecture != Architecture.X64) return "LightyOS needs a 64-bit Intel or AMD processor.";
            if (!Native.SupportsSse42) return "This processor is too old for LightyOS.";
            if (Native.TotalMemory < 3 * (ulong)Storage.Gib) return "LightyOS needs at least 4 GB of memory to install from Windows.";
            if (!Native.IsUefi) return "This PC starts in legacy BIOS mode. Use the USB drive option instead.";
            Native.EnableFirmwareAccess();
            if (Firmware.SecureBootEnabled)
            {
                secureBoot = true;
                return "Secure Boot is turned on. LightyOS cannot start until you turn it off in the firmware settings of this PC.";
            }
            char letter = Environment.GetFolderPath(Environment.SpecialFolder.System)[0];
            if (Storage.IsEncrypted(letter))
                return "Drive " + letter + ": is encrypted with BitLocker or device encryption. Turn encryption off in Windows Settings, wait until it finishes and open LightyOS Setup again.";
            return null;
        }

        public static int MaximumGb(SystemDrive drive)
        {
            return (int)Math.Max(0, (drive.Size - drive.MinSize - StagingSize - 4 * Storage.Mib) / Storage.Gib);
        }

        public static void WriteUsb(UsbDrive drive, Answers answers, ProgressHandler progress, CancellationToken cancel, Action pointOfNoReturn)
        {
            string path = ReleaseImage.Obtain(progress, cancel);
            using (var image = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20))
            {
                IsoEntry entry = FindAnswers(new IsoImage(image));
                byte[] data = null;
                if (answers != null)
                {
                    answers.Offset = entry.Offset;
                    data = answers.ToBytes((int)entry.Size);
                }
                if (drive.Size < image.Length + Storage.Mib) throw new SetupException("The USB drive is too small.");
                cancel.ThrowIfCancellationRequested();
                pointOfNoReturn();
                progress("Preparing the USB drive", -1);
                if (!Storage.UsbDrives().Exists(d => d.Number == drive.Number && d.Name == drive.Name && d.Size == drive.Size))
                    throw new SetupException("The USB drive was removed.");
                try
                {
                    using (Native.LockVolumes(drive.Number))
                    using (FileStream disk = Native.OpenDisk(drive.Number, true))
                    {
                        Native.ClearLayout(disk);
                        UsbWriter.Write(image, disk, entry, data, progress);
                        UsbWriter.Verify(image, disk, entry, data, progress);
                        Native.RefreshDisk(disk);
                    }
                }
                catch (Exception e) when (e is IOException || e is Win32Exception || e is UnauthorizedAccessException)
                {
                    throw new SetupException("The USB drive could not be written: " + e.Message, e);
                }
            }
            ReleaseImage.DeleteCache();
        }

        static IsoEntry FindAnswers(IsoImage iso)
        {
            IsoEntry entry = iso.Find(Answers.PathInImage);
            if (entry == null || entry.Size < 2048 || entry.Size > 65536) throw new SetupException("The LightyOS image does not support this version of LightyOS Setup.");
            return entry;
        }

        public static void PrepareComputer(int sizeGb, Answers answers, ProgressHandler progress, CancellationToken cancel, Action pointOfNoReturn)
        {
            string path = ReleaseImage.Obtain(progress, cancel);
            using (var image = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20))
            {
                var iso = new IsoImage(image);
                FindAnswers(iso);
                if (image.Length > StagingSize - 64 * Storage.Mib) throw new SetupException("The LightyOS image is too big for this version of LightyOS Setup.");
                SystemDrive drive = Storage.FindSystemDrive();
                if (!drive.IsGpt) throw new SetupException("The Windows disk does not use GPT.");
                if (sizeGb < MinimumGb || sizeGb > MaximumGb(drive)) throw new SetupException("There is no longer enough free space on " + drive.Letter + ":.");
                cancel.ThrowIfCancellationRequested();
                pointOfNoReturn();
                SaveState(drive);
                try
                {
                    StagingPartition staging = MakeSpace(drive, sizeGb * Storage.Gib, answers, progress);
                    CopyFiles(iso, image, staging, answers, progress);
                    progress("Setting up the restart", -1);
                    DisableFastStartup();
                    Firmware.AddSetupEntry(staging, "\\lighty\\setup.efi");
                }
                catch (Exception e)
                {
                    progress("Undoing the changes", -1);
                    try
                    {
                        Undo();
                    }
                    catch (Exception undo) when (undo is SetupException || undo is ManagementException || undo is Win32Exception)
                    {
                        throw new SetupException(Text(e) + "\n\nThe changes could not be undone: " + undo.Message + " Open LightyOS Setup again to retry.", e);
                    }
                    throw new SetupException(Text(e) + "\n\nThe changes were undone.", e);
                }
            }
            ReleaseImage.DeleteCache();
        }

        static string Text(Exception e) => e.Message;

        internal static StagingPartition MakeSpace(SystemDrive drive, long size, Answers answers, ProgressHandler progress)
        {
            long end = drive.Offset + drive.Size;
            long stagingOffset = (end - StagingSize) / Storage.Mib * Storage.Mib;
            long start = (stagingOffset - size) / Storage.Mib * Storage.Mib;
            progress("Making room on drive " + drive.Letter + ":  This can take several minutes", -1);
            Storage.Resize(drive, start - drive.Offset);
            progress("Creating the installation partition", -1);
            StagingPartition staging = Storage.CreateStaging(drive, stagingOffset, StagingSize - Storage.Mib);
            answers.Start = start;
            answers.Size = staging.Offset - start;
            return staging;
        }

        internal static void CopyFiles(IsoImage iso, Stream image, StagingPartition staging, Answers answers, ProgressHandler progress)
        {
            long total = 0, done = 0;
            foreach (IsoEntry entry in iso.Entries)
                if (Wanted(entry.Path) && !entry.IsDirectory) total += entry.Size;
            string root = staging.VolumePath.TrimEnd('\\') + "\\";
            var buffer = new byte[1 << 20];
            foreach (IsoEntry entry in iso.Entries)
            {
                if (!Wanted(entry.Path)) continue;
                string target = root + entry.Path.Replace('/', '\\');
                if (entry.IsDirectory)
                {
                    Native.CreateDirectory(target);
                    continue;
                }
                using (FileStream file = Native.CreateFile(target))
                {
                    if (string.Equals(entry.Path, Answers.PathInImage, StringComparison.OrdinalIgnoreCase))
                    {
                        byte[] data = answers.ToBytes((int)entry.Size);
                        file.Write(data, 0, data.Length);
                    }
                    else
                    {
                        image.Position = entry.Offset;
                        long left = entry.Size;
                        while (left > 0)
                        {
                            int n = image.Read(buffer, 0, (int)Math.Min(left, buffer.Length));
                            if (n == 0) throw new SetupException("The LightyOS image is incomplete.");
                            file.Write(buffer, 0, n);
                            left -= n;
                            done += n;
                            progress("Copying the installer", (double)done / total);
                        }
                    }
                    file.Flush(true);
                }
            }
        }

        static bool Wanted(string path)
        {
            string top = path.Split('/')[0].ToLowerInvariant();
            return top == "lighty" || top == "nvidia.tar.zst" || path.ToLowerInvariant() == "boot" ||
                path.StartsWith("boot/vmlinuz", StringComparison.OrdinalIgnoreCase) || path.StartsWith("boot/initramfs", StringComparison.OrdinalIgnoreCase);
        }

        public static void Undo()
        {
            Native.EnableFirmwareAccess();
            Firmware.RemoveSetupEntry();
            RestoreState();
        }

        static void SaveState(SystemDrive drive)
        {
            using (RegistryKey state = Registry.LocalMachine.CreateSubKey(StateKey))
            using (RegistryKey power = Registry.LocalMachine.OpenSubKey(PowerKey))
            {
                state.SetValue("Size", drive.Size, RegistryValueKind.QWord);
                state.SetValue("FastStartup", power?.GetValue("HiberbootEnabled") ?? 0, RegistryValueKind.DWord);
            }
        }

        static void RestoreState()
        {
            SystemDrive drive = Storage.FindSystemDrive();
            Storage.DeleteStaging(drive.Disk);
            using (RegistryKey state = Registry.LocalMachine.OpenSubKey(StateKey))
            {
                if (state == null) return;
                long original = Convert.ToInt64(state.GetValue("Size", 0L));
                drive = Storage.FindSystemDrive();
                long size = Math.Min(original, drive.MaxSize);
                if (size > drive.Size) Storage.Resize(drive, size);
                SetFastStartup(Convert.ToInt32(state.GetValue("FastStartup", 0)));
            }
            Registry.LocalMachine.DeleteSubKeyTree(StateKey, false);
        }

        static void DisableFastStartup() => SetFastStartup(0);

        static void SetFastStartup(int value)
        {
            using (RegistryKey power = Registry.LocalMachine.OpenSubKey(PowerKey, true)) power?.SetValue("HiberbootEnabled", value, RegistryValueKind.DWord);
        }
    }
}
