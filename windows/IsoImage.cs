using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace LightyOS.Setup
{
    public class IsoEntry
    {
        public string Path;
        public long Offset;
        public long Size;
        public bool IsDirectory;
    }

    public class IsoImage
    {
        const int Sector = 2048;
        readonly Stream stream;

        public List<IsoEntry> Entries { get; } = new List<IsoEntry>();

        public IsoImage(Stream source)
        {
            stream = source;
            byte[] pvd = Read(16L * Sector, Sector);
            if (pvd[0] != 1 || Encoding.ASCII.GetString(pvd, 1, 5) != "CD001")
                throw new SetupException("The LightyOS image is not a valid ISO file.");
            Walk("", BitConverter.ToUInt32(pvd, 156 + 2) * (long)Sector, BitConverter.ToUInt32(pvd, 156 + 10), 0);
        }

        public IsoEntry Find(string path)
        {
            return Entries.Find(e => string.Equals(e.Path, path, StringComparison.OrdinalIgnoreCase));
        }

        void Walk(string prefix, long offset, long size, int depth)
        {
            if (depth > 16 || size > 64 * 1024 * 1024)
                throw new SetupException("The LightyOS image is damaged.");
            byte[] dir = Read(offset, (int)size);
            int pos = 0;
            while (pos < dir.Length)
            {
                int length = dir[pos];
                if (length == 0)
                {
                    pos = (pos / Sector + 1) * Sector;
                    continue;
                }
                if (length < 34 || pos + length > dir.Length)
                    throw new SetupException("The LightyOS image is damaged.");
                int nameLength = dir[pos + 32];
                bool special = nameLength == 1 && dir[pos + 33] <= 1;
                if (!special)
                {
                    int systemUse = 33 + nameLength + (nameLength % 2 == 0 ? 1 : 0);
                    string name = RockRidgeName(dir, pos + systemUse, pos + length);
                    if (name == null)
                    {
                        name = Encoding.ASCII.GetString(dir, pos + 33, nameLength);
                        int version = name.IndexOf(';');
                        if (version >= 0) name = name.Substring(0, version);
                        name = name.TrimEnd('.').ToLowerInvariant();
                    }
                    if (name.Length == 0 || name == "." || name == ".." || name.IndexOfAny(new[] { '/', '\\', ':' }) >= 0)
                        throw new SetupException("The LightyOS image is damaged.");
                    var entry = new IsoEntry
                    {
                        Path = prefix + name,
                        Offset = BitConverter.ToUInt32(dir, pos + 2) * (long)Sector,
                        Size = BitConverter.ToUInt32(dir, pos + 10),
                        IsDirectory = (dir[pos + 25] & 2) != 0
                    };
                    Entries.Add(entry);
                    if (entry.IsDirectory) Walk(entry.Path + "/", entry.Offset, entry.Size, depth + 1);
                }
                pos += length;
            }
        }

        string RockRidgeName(byte[] data, int pos, int end)
        {
            var name = new StringBuilder();
            bool found = false;
            for (int hops = 0; hops < 8; hops++)
            {
                long nextOffset = -1;
                int nextStart = 0, nextLength = 0;
                while (pos + 4 <= end)
                {
                    int length = data[pos + 2];
                    if (length < 4 || pos + length > end) break;
                    if (data[pos] == 'N' && data[pos + 1] == 'M' && length >= 5)
                    {
                        name.Append(Encoding.UTF8.GetString(data, pos + 5, length - 5));
                        found = true;
                    }
                    else if (data[pos] == 'C' && data[pos + 1] == 'E' && length >= 28)
                    {
                        nextOffset = BitConverter.ToUInt32(data, pos + 4) * (long)Sector;
                        nextStart = BitConverter.ToInt32(data, pos + 12);
                        nextLength = BitConverter.ToInt32(data, pos + 20);
                    }
                    else if (data[pos] == 'S' && data[pos + 1] == 'T') break;
                    pos += length;
                }
                if (nextOffset < 0 || nextStart < 0 || nextLength <= 0 || nextLength > 65536) break;
                data = Read(nextOffset + nextStart, nextLength);
                pos = 0;
                end = data.Length;
            }
            return found ? name.ToString() : null;
        }

        byte[] Read(long offset, int count)
        {
            var buffer = new byte[count];
            stream.Position = offset;
            int done = 0;
            while (done < count)
            {
                int n = stream.Read(buffer, done, count - done);
                if (n == 0) throw new SetupException("The LightyOS image is incomplete.");
                done += n;
            }
            return buffer;
        }
    }
}
