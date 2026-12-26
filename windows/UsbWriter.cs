using System;
using System.IO;

namespace LightyOS.Setup
{
    public static class UsbWriter
    {
        const int Block = 1 << 20;

        public static void Write(Stream image, Stream disk, IsoEntry answersEntry, byte[] answers, ProgressHandler progress)
        {
            long blocks = (image.Length + Block - 1) / Block;
            var empty = new byte[Block];
            disk.Position = 0;
            disk.Write(empty, 0, Block);
            var buffer = new byte[Block];
            for (long i = 1; i <= blocks; i++)
            {
                long block = i == blocks ? 0 : i;
                ReadBlock(image, block, buffer, answersEntry, answers);
                disk.Position = block * Block;
                disk.Write(buffer, 0, Block);
                progress("Writing LightyOS to the USB drive", (double)i / blocks);
            }
            disk.Flush();
        }

        public static void Verify(Stream image, Stream disk, IsoEntry answersEntry, byte[] answers, ProgressHandler progress)
        {
            long blocks = (image.Length + Block - 1) / Block;
            var expected = new byte[Block];
            var actual = new byte[Block];
            for (long block = 0; block < blocks; block++)
            {
                ReadBlock(image, block, expected, answersEntry, answers);
                disk.Position = block * Block;
                Fill(disk, actual);
                for (int i = 0; i < Block; i++)
                    if (expected[i] != actual[i]) throw new SetupException("The USB drive did not store the data correctly. Try again or use another drive.");
                progress("Checking the USB drive", (double)(block + 1) / blocks);
            }
        }

        static void ReadBlock(Stream image, long block, byte[] buffer, IsoEntry answersEntry, byte[] answers)
        {
            long start = block * Block;
            image.Position = start;
            Fill(image, buffer);
            if (answers == null) return;
            long from = Math.Max(start, answersEntry.Offset);
            long to = Math.Min(start + Block, answersEntry.Offset + answers.Length);
            for (long at = from; at < to; at++) buffer[at - start] = answers[at - answersEntry.Offset];
        }

        static void Fill(Stream source, byte[] buffer)
        {
            int done = 0;
            while (done < buffer.Length)
            {
                int n = source.Read(buffer, done, buffer.Length - done);
                if (n == 0) break;
                done += n;
            }
            Array.Clear(buffer, done, buffer.Length - done);
        }
    }
}
