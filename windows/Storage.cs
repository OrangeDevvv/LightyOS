using System;
using System.Collections.Generic;
using System.Linq;
using System.Management;
using System.Threading;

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
        public bool IsGpt;
        public bool IsRaid;
    }

    static class Storage
    {
        public const string StagingLabel = "LIGHTYSETUP";
        public const long Mib = 1024 * 1024;
        public const long Gib = 1024 * Mib;
        const string BasicData = "{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}";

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
            ManagementBaseObject supported = Invoke(partition, "GetSupportedSize", "Windows could not tell how much space can be freed.");
            return new SystemDrive
            {
                Disk = Convert.ToInt32(partition["DiskNumber"]),
                Partition = Convert.ToUInt32(partition["PartitionNumber"]),
                Letter = letter,
                Offset = Convert.ToInt64(partition["Offset"]),
                Size = Convert.ToInt64(partition["Size"]),
                MinSize = Convert.ToInt64(supported["SizeMin"]),
                MaxSize = Convert.ToInt64(supported["SizeMax"]),
                SectorSize = Convert.ToInt32(disk["LogicalSectorSize"]),
                IsGpt = Convert.ToInt32(disk["PartitionStyle"]) == 2,
                IsRaid = Convert.ToInt32(disk["BusType"]) == 8
            };
        }

        public static void Resize(SystemDrive drive, long size)
        {
            ManagementObject partition = Query("SELECT * FROM MSFT_Partition WHERE DiskNumber = " + drive.Disk + " AND PartitionNumber = " + drive.Partition).First();
            Invoke(partition, "Resize", "Windows could not resize the partition " + drive.Letter + ":.", "Size", (ulong)size);
        }

        public static StagingPartition CreateStaging(SystemDrive drive, long offset, long size)
        {
            ManagementObject disk = Query("SELECT * FROM MSFT_Disk WHERE Number = " + drive.Disk).First();
            ManagementBaseObject output = Invoke(disk, "CreatePartition", "Windows could not create the installation partition.",
                "Offset", (ulong)offset, "Size", (ulong)size, "GptType", BasicData, "AssignDriveLetter", false);
            var created = (ManagementBaseObject)output["CreatedPartition"];
            uint number = Convert.ToUInt32(created["PartitionNumber"]);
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
                Guid = Guid.Parse((string)partition["Guid"]),
                VolumePath = (string)volume["Path"]
            };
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
