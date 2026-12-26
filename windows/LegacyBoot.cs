using System;
using System.Diagnostics;
using System.IO;
using System.Threading;

namespace LightyOS.Setup
{
    static class LegacyBoot
    {
        const string EntryId = "{5f1d7c3a-8e42-4b0b-9a56-2c7e90d41b68}";
        const string EntryName = "LightyOS Setup";
        const string BootFile = "lighty/setup.mbr";
        const string CoreFile = "lighty/setup.img";
        const int Sector = 512;
        const int PartitionTable = 446;
        const int FirstUsableSector = 63;

        public static byte[] ReadSector(Stream disk, int sectorSize)
        {
            var data = new byte[sectorSize];
            disk.Position = 0;
            if (disk.Read(data, 0, data.Length) != data.Length) throw new SetupException("The Windows disk could not be read.");
            return data;
        }

        public static string CheckDisk(byte[] mbr, long windowsOffset, int sectorSize)
        {
            const string useUsb = " Use the USB drive option instead.";
            if (sectorSize != Sector || mbr[510] != 0x55 || mbr[511] != 0xAA) return "The Windows disk uses a format that is not supported." + useUsb;
            int used = 0;
            bool active = false, windows = false;
            uint first = uint.MaxValue;
            for (int i = 0; i < 4; i++)
            {
                int entry = PartitionTable + 16 * i;
                byte type = mbr[entry + 4];
                if (type == 0) continue;
                used++;
                uint start = BitConverter.ToUInt32(mbr, entry + 8);
                first = Math.Min(first, start);
                active |= mbr[entry] == 0x80;
                windows |= type == 7 && start * (long)Sector == windowsOffset;
            }
            if (!windows) return "Windows is on a dynamic disk or a logical partition, which is not supported." + useUsb;
            if (!active) return "Windows starts from a different disk, which is not supported." + useUsb;
            if (first < FirstUsableSector) return "There is no room for a boot menu at the start of the Windows disk." + useUsb;
            if (used == 4)
                return "The Windows disk already has 4 partitions, which is the most its format allows. LightyOS needs one more.\n\n" +
                    "If one of them is a manufacturer tools or recovery partition that you don't need, delete it in Disk Management and try again. Back it up first.";
            return null;
        }

        public static void Patch(byte[] boot, byte[] core, long firstSector)
        {
            if (boot.Length != Sector || core.Length < 2 * Sector || BitConverter.ToUInt64(core, 500) != 2 || BitConverter.ToUInt64(boot, 92) != 1)
                throw new SetupException("The LightyOS image does not support this version of LightyOS Setup.");
            BitConverter.GetBytes(firstSector).CopyTo(boot, 92);
            boot[102] = 0x90;
            boot[103] = 0x90;
            BitConverter.GetBytes(firstSector + 1).CopyTo(core, 500);
        }

        public static void AddSetupEntry(IsoImage iso, Stream image, StagingPartition staging, long end)
        {
            byte[] boot = Load(iso, image, BootFile);
            byte[] core = Load(iso, image, CoreFile);
            long offset = staging.Offset + staging.Size;
            if (offset % Sector != 0 || offset + core.Length > end) throw new SetupException("There is no room for the installer's boot files.");
            Patch(boot, core, offset / Sector);
            using (FileStream disk = Native.OpenDisk(staging.Disk, true))
            {
                disk.Position = offset;
                disk.Write(core, 0, core.Length);
                disk.Flush(true);
                var check = new byte[core.Length];
                disk.Position = offset;
                for (int done = 0, n; done < check.Length; done += n)
                    if ((n = disk.Read(check, done, check.Length - done)) == 0) break;
                if (Convert.ToBase64String(check) != Convert.ToBase64String(core)) throw new SetupException("The installer's boot files could not be written.");
            }
            using (FileStream file = Native.CreateFile(staging.VolumePath.TrimEnd('\\') + "\\" + BootFile.Replace('/', '\\')))
            {
                file.Write(boot, 0, boot.Length);
                file.Flush(true);
            }
            RemoveSetupEntry();
            Run("/create " + EntryId + " /d \"" + EntryName + "\" /application bootsector");
            Run("/set " + EntryId + " device partition=" + Native.DevicePath(staging.VolumePath));
            Run("/set " + EntryId + " path \\" + BootFile.Replace('/', '\\'));
            Run("/bootsequence " + EntryId);
        }

        public static void RemoveSetupEntry()
        {
            if (BcdEdit("/enum " + EntryId, out string entries) != 0 || entries.IndexOf(EntryId, StringComparison.OrdinalIgnoreCase) < 0) return;
            BcdEdit("/bootsequence " + EntryId + " /remove", out _);
            Run("/delete " + EntryId);
        }

        public static void CreatePrimaryPartition(int disk, long offset, long size, byte type)
        {
            string script = Path.GetTempFileName();
            try
            {
                File.WriteAllText(script, "select disk " + disk + "\r\ncreate partition primary offset=" + offset / 1024 + " size=" + size / Storage.Mib + " id=" + type.ToString("X2") + "\r\n");
                for (int attempt = 1; RunTool("diskpart.exe", "/s \"" + script + "\"", out string output) != 0; attempt++)
                {
                    if (attempt == 4) throw new SetupException("Windows could not create the installation partition: " + output.Trim());
                    Thread.Sleep(5000);
                }
            }
            finally
            {
                File.Delete(script);
            }
        }

        public static void DeletePartition(int disk, long offset)
        {
            string script = Path.GetTempFileName();
            try
            {
                File.WriteAllText(script, "select disk " + disk + "\r\nlist partition\r\n");
                RunTool("diskpart.exe", "/s \"" + script + "\"", out string list);
                foreach (string line in list.Split('\n'))
                {
                    string[] words = line.Split(new[] { ' ', '\r' }, StringSplitOptions.RemoveEmptyEntries);
                    if (words.Length < 2 || !int.TryParse(words[1], out int number)) continue;
                    File.WriteAllText(script, "select disk " + disk + "\r\nselect partition " + number + "\r\ndetail partition\r\n");
                    RunTool("diskpart.exe", "/s \"" + script + "\"", out string detail);
                    if (!detail.Contains(": " + offset + "\r")) continue;
                    File.WriteAllText(script, "select disk " + disk + "\r\nselect partition " + number + "\r\ndelete partition override\r\n");
                    if (RunTool("diskpart.exe", "/s \"" + script + "\"", out string output) != 0)
                        throw new SetupException("Windows could not delete the LightyOS partition: " + output.Trim());
                    return;
                }
                throw new SetupException("Windows could not delete the LightyOS partition.");
            }
            finally
            {
                File.Delete(script);
            }
        }

        static byte[] Load(IsoImage iso, Stream image, string path)
        {
            IsoEntry entry = iso.Find(path);
            if (entry == null || entry.Size > Storage.Mib) throw new SetupException("The LightyOS image does not support this version of LightyOS Setup.");
            var data = new byte[(entry.Size + Sector - 1) / Sector * Sector];
            image.Position = entry.Offset;
            for (int done = 0, n; done < entry.Size; done += n)
                if ((n = image.Read(data, done, (int)entry.Size - done)) == 0) throw new SetupException("The LightyOS image is incomplete.");
            return data;
        }

        static void Run(string arguments)
        {
            if (BcdEdit(arguments, out string output) != 0) throw new SetupException("Windows could not prepare the restart: " + output.Trim());
        }

        static int BcdEdit(string arguments, out string output)
        {
            return RunTool("bcdedit.exe", arguments, out output);
        }

        internal static int RunTool(string name, string arguments, out string output)
        {
            var start = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, name), arguments)
            {
                UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true
            };
            using (Process process = Process.Start(start))
            {
                output = process.StandardOutput.ReadToEnd();
                process.WaitForExit();
                return process.ExitCode;
            }
        }
    }
}
