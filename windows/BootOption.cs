using System;
using System.IO;
using System.Text;

namespace LightyOS.Setup
{
    public static class BootOption
    {
        public static byte[] Build(string description, uint partition, ulong startSector, ulong sectors, Guid partitionGuid, string file)
        {
            byte[] path = DevicePath(partition, startSector, sectors, partitionGuid, file);
            using (var stream = new MemoryStream())
            using (var writer = new BinaryWriter(stream))
            {
                writer.Write(1u);
                writer.Write((ushort)path.Length);
                writer.Write(Encoding.Unicode.GetBytes(description + "\0"));
                writer.Write(path);
                return stream.ToArray();
            }
        }

        public static string Description(byte[] option)
        {
            if (option == null || option.Length < 8) return "";
            int end = 6;
            while (end + 1 < option.Length && (option[end] != 0 || option[end + 1] != 0)) end += 2;
            return Encoding.Unicode.GetString(option, 6, end - 6);
        }

        static byte[] DevicePath(uint partition, ulong startSector, ulong sectors, Guid partitionGuid, string file)
        {
            byte[] name = Encoding.Unicode.GetBytes(file + "\0");
            using (var stream = new MemoryStream())
            using (var writer = new BinaryWriter(stream))
            {
                writer.Write(new byte[] { 4, 1 });
                writer.Write((ushort)42);
                writer.Write(partition);
                writer.Write(startSector);
                writer.Write(sectors);
                writer.Write(partitionGuid.ToByteArray());
                writer.Write(new byte[] { 2, 2 });
                writer.Write(new byte[] { 4, 4 });
                writer.Write((ushort)(4 + name.Length));
                writer.Write(name);
                writer.Write(new byte[] { 0x7f, 0xff, 4, 0 });
                return stream.ToArray();
            }
        }
    }
}
