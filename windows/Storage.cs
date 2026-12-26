using System;
using System.Collections.Generic;
using System.Linq;
using System.Management;
using System.Threading;
using Microsoft.Win32;

namespace LightyOS.Setup
{
    class UsbDrive
    {
        public int Number;
        public string Name;
        public long Size;
        public override string ToString() => Name + "  (" + Storage.Human(Size) + ")";
    }

    class StagingPartition
    {
        public int Disk;
        public uint Number;
        public long Offset;
        public long Size;
        public int SectorSize;
        public Guid Guid;
        public string VolumePath;
    }

    class SystemDrive
    {
        public int Disk;
        public uint Partition;
        public char Letter;
        public long Offset;
        public long Size;
        public long MinSize;
        public long MaxSize;
        public int SectorSize;
        public long Free;
        public bool IsGpt;
        public bool IsRaid;
    }

    static class Storage
    {
        public const string StagingLabel = "LIGHTYSETUP";
        public const long Mib = 1024 * 1024;
        public const long Gib = 1024 * Mib;
        const byte Fat32 = 12;
        const string BasicData = "{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}";
        const string EfiSystem = "{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}";

        static ManagementScope Scope(string path)
        {
            var scope = new ManagementScope(path);
            scope.Connect();
            return scope;
        }

        static List<ManagementObject> Query(string query, string path = @"\\.\ROOT\Microsoft\Windows\Storage")
        {
            using (var searcher = new ManagementObjectSearcher(Scope(path), new ObjectQuery(query)))
                return searcher.Get().Cast<ManagementObject>().ToList();
        }

        static ManagementBaseObject Invoke(ManagementObject target, string method, string failure, params object[] arguments)
        {
            using (ManagementBaseObject input = target.GetMethodParameters(method))
            {
                for (int i = 0; i < arguments.Length; i += 2) input[(string)arguments[i]] = arguments[i + 1];
                ManagementBaseObject output = target.InvokeMethod(method, input, null);
                uint code = Convert.ToUInt32(output["ReturnValue"]);
                if (code != 0) throw new SetupException(failure + " (error " + code + ")");
                return output;
            }
        }

        public static string Human(long bytes)
        {
            return bytes >= 1000L * 1000 * 1000 ? (bytes / 1e9).ToString("0.#") + " GB" : (bytes / 1e6).ToString("0") + " MB";
        }

        public static List<UsbDrive> UsbDrives()
        {
            return Query("SELECT * FROM MSFT_Disk")
                .Where(d => new[] { 7, 12, 13 }.Contains(Convert.ToInt32(d["BusType"])) && !(bool)d["IsBoot"] && !(bool)d["IsSystem"])
                .Select(d => new UsbDrive { Number = Convert.ToInt32(d["Number"]), Name = ((string)d["FriendlyName"] ?? "USB drive").Trim(), Size = Convert.ToInt64(d["Size"]) })
                .Where(d => d.Size > 0)
                .OrderBy(d => d.Number)
                .ToList();
        }

        public static SystemDrive FindSystemDrive()
        {
            return FindDrive(Environment.GetFolderPath(Environment.SpecialFolder.System)[0]);
        }

        public static SystemDrive FindDrive(char letter)
        {
            ManagementObject partition = Query("SELECT * FROM MSFT_Partition WHERE DriveLetter = '" + letter + "'").FirstOrDefault();
            if (partition == null) throw new SetupException("The Windows partition was not found.");
            ManagementObject disk = Query("SELECT * FROM MSFT_Disk WHERE Number = " + partition["DiskNumber"]).First();
            ManagementObject volume = Query("SELECT * FROM MSFT_Volume WHERE DriveLetter = '" + letter + "'").FirstOrDefault();
            ManagementBaseObject supported;
            try
            {
                supported = Invoke(partition, "GetSupportedSize", "Windows could not tell how much space can be freed.");
            }
            catch (SetupException) when (IsDirty(letter))
            {
                ScheduleCheck(letter);
                throw new SetupException("Drive " + letter + ": has to be checked by Windows first. The check is ready: restart the PC and choose Windows. When the check ends, start Windows again and open LightyOS Setup.");
            }
            return new SystemDrive
            {
                Disk = Convert.ToInt32(partition["DiskNumber"]),
                Partition = Convert.ToUInt32(partition["PartitionNumber"]),
                Letter = letter,
                Offset = Convert.ToInt64(partition["Offset"]),
                Size = Convert.ToInt64(partition["Size"]),
                MinSize = Convert.ToInt64(supported["SizeMin"]),
                MaxSize = Convert.ToInt64(supported["SizeMax"]),
                Free = volume == null ? 0 : Convert.ToInt64(volume["SizeRemaining"]),
                SectorSize = Convert.ToInt32(disk["LogicalSectorSize"]),
                IsGpt = Convert.ToInt32(disk["PartitionStyle"]) == 2,
                IsRaid = Convert.ToInt32(disk["BusType"]) == 8
            };
        }

        static bool IsDirty(char letter)
        {
            ManagementObject volume = Query("SELECT DirtyBitSet FROM Win32_Volume WHERE DriveLetter = '" + letter + ":'", @"\\.\ROOT\cimv2").FirstOrDefault();
            return volume != null && volume["DirtyBitSet"] is bool dirty && dirty;
        }

        static void ScheduleCheck(char letter)
        {
            string check = @"autocheck autochk /p \??\" + letter + ":";
            using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Session Manager", true))
            {
                string[] commands = key.GetValue("BootExecute") as string[] ?? new[] { "autocheck autochk *" };
                if (!commands.Contains(check, StringComparer.OrdinalIgnoreCase))
                    key.SetValue("BootExecute", new[] { check }.Concat(commands).ToArray(), RegistryValueKind.MultiString);
            }
        }

        public static void Resize(SystemDrive drive, long size)
        {
            ManagementObject partition = Query("SELECT * FROM MSFT_Partition WHERE DiskNumber = " + drive.Disk + " AND PartitionNumber = " + drive.Partition).First();
            Invoke(partition, "Resize", "Windows could not resize the partition " + drive.Letter + ":.", "Size", (ulong)size);
        }

        public static StagingPartition FindSystemPartition(SystemDrive drive)
        {
            ManagementObject partition = Query("SELECT * FROM MSFT_Partition WHERE DiskNumber = " + drive.Disk)
                .Where(p => string.Equals(p["GptType"] as string, EfiSystem, StringComparison.OrdinalIgnoreCase))
                .OrderByDescending(p => p["IsSystem"] is bool system && system)
                .FirstOrDefault();
            if (partition == null) throw new SetupException("The EFI system partition was not found on the Windows disk.");
            return new StagingPartition
            {
                Disk = drive.Disk,
                Number = Convert.ToUInt32(partition["PartitionNumber"]),
                Offset = Convert.ToInt64(partition["Offset"]),
                Size = Convert.ToInt64(partition["Size"]),
                SectorSize = drive.SectorSize,
                Guid = Guid.Parse((string)partition["Guid"])
            };
        }

        public static StagingPartition CreateStaging(SystemDrive drive, long offset, long size)
        {
            ManagementObject disk = Query("SELECT * FROM MSFT_Disk WHERE Number = " + drive.Disk).First();
            uint number;
            if (drive.IsGpt)
            {
                ManagementBaseObject output = Invoke(disk, "CreatePartition", "Windows could not create the installation partition.",
                    "Offset", (ulong)offset, "Size", (ulong)size, "GptType", BasicData, "AssignDriveLetter", false);
                number = Convert.ToUInt32(((ManagementBaseObject)output["CreatedPartition"])["PartitionNumber"]);
            }
            else
            {
                LegacyBoot.CreatePrimaryPartition(drive.Disk, offset, size, Fat32);
                Invoke(disk, "Refresh", "Windows could not read the disk again.");
                ManagementObject created = Query("SELECT * FROM MSFT_Partition WHERE DiskNumber = " + drive.Disk).FirstOrDefault(p => Convert.ToInt64(p["Offset"]) == offset);
                if (created == null) throw new SetupException("Windows did not create the installation partition in the expected place.");
                number = Convert.ToUInt32(created["PartitionNumber"]);
            }
            try
            {
                return Format(drive, number);
            }
            catch
            {
                Delete(drive.Disk, number);
                throw;
            }
        }

        static StagingPartition Format(SystemDrive drive, uint number)
        {
            ManagementObject partition = Query("SELECT * FROM MSFT_Partition WHERE DiskNumber = " + drive.Disk + " AND PartitionNumber = " + number).First();
            ManagementObject volume = null;
            for (int attempt = 0; attempt < 40 && volume == null; attempt++)
            {
                using (ManagementObjectCollection related = partition.GetRelated("MSFT_Volume")) volume = related.Cast<ManagementObject>().FirstOrDefault();
                if (volume == null) Thread.Sleep(250);
            }
            if (volume == null) throw new SetupException("Windows did not mount the installation partition.");
            Invoke(volume, "Format", "Windows could not format the installation partition.", "FileSystem", "FAT32", "FileSystemLabel", StagingLabel, "Full", false, "Force", true);
            return new StagingPartition
            {
                Disk = drive.Disk,
                Number = number,
                Offset = Convert.ToInt64(partition["Offset"]),
                Size = Convert.ToInt64(partition["Size"]),
                SectorSize = drive.SectorSize,
                Guid = drive.IsGpt ? Guid.Parse((string)partition["Guid"]) : Guid.Empty,
                VolumePath = (string)volume["Path"]
            };
        }

        public static List<LightyPartition> Partitions()
        {
            return Query("SELECT * FROM MSFT_Partition")
                .Where(p => Convert.ToInt64(p["Size"]) >= 4 * Gib)
                .Select(p => new LightyPartition { Disk = Convert.ToInt32(p["DiskNumber"]), Number = Convert.ToUInt32(p["PartitionNumber"]), Offset = Convert.ToInt64(p["Offset"]) })
                .ToList();
        }

        public static void DeletePartition(LightyPartition target)
        {
            ManagementObject partition = Query("SELECT * FROM MSFT_Partition WHERE DiskNumber = " + target.Disk).FirstOrDefault(p => Convert.ToInt64(p["Offset"]) == target.Offset);
            if (partition == null) return;
            try
            {
                Invoke(partition, "DeleteObject", "Windows could not delete the LightyOS partition.");
            }
            catch (Exception e) when (e is SetupException || e is ManagementException)
            {
                LegacyBoot.DeletePartition(target.Disk, target.Offset);
                Query("SELECT * FROM MSFT_Disk WHERE Number = " + target.Disk).First().InvokeMethod("Refresh", null);
            }
        }

        public static bool HasStaging => Query("SELECT * FROM MSFT_Volume WHERE FileSystemLabel = '" + StagingLabel + "'").Count > 0;

        public static void DeleteStaging(int disk)
        {
            foreach (ManagementObject volume in Query("SELECT * FROM MSFT_Volume WHERE FileSystemLabel = '" + StagingLabel + "'"))
                foreach (ManagementObject partition in volume.GetRelated("MSFT_Partition"))
                    if (Convert.ToInt32(partition["DiskNumber"]) == disk) Delete(disk, Convert.ToUInt32(partition["PartitionNumber"]));
        }

        static void Delete(int disk, uint number)
        {
            ManagementObject partition = Query("SELECT * FROM MSFT_Partition WHERE DiskNumber = " + disk + " AND PartitionNumber = " + number).FirstOrDefault();
            if (partition != null) Invoke(partition, "DeleteObject", "Windows could not delete the installation partition.");
        }

        public static bool IsEncrypted(char letter)
        {
            try
            {
                return Query("SELECT * FROM Win32_EncryptableVolume WHERE DriveLetter = '" + letter + ":'", @"\\.\ROOT\CIMV2\Security\MicrosoftVolumeEncryption")
                    .Any(v => Convert.ToUInt32(Invoke(v, "GetConversionStatus", "The BitLocker status could not be read.")["ConversionStatus"]) != 0);
            }
            catch (ManagementException e) when (e.ErrorCode == ManagementStatus.InvalidNamespace || e.ErrorCode == ManagementStatus.InvalidClass)
            {
                return false;
            }
        }
    }
}
