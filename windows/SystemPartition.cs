using System;
using System.ComponentModel;
using System.IO;

namespace LightyOS.Setup
{
    static class SystemPartition
    {
        public const string SetupFolder = "LightyOSSetup";
        public const string SetupFile = "\\EFI\\" + SetupFolder + "\\setup.efi";

        public static void CopySetup(Stream image, IsoEntry entry)
        {
            var data = new byte[entry.Size];
            image.Position = entry.Offset;
            int done = 0;
            while (done < data.Length)
            {
                int n = image.Read(data, done, data.Length - done);
                if (n == 0) throw new SetupException("The LightyOS image is incomplete.");
                done += n;
            }
            Mounted(root =>
            {
                Directory.CreateDirectory(root + "\\EFI\\" + SetupFolder);
                File.WriteAllBytes(root + SetupFile, data);
            });
        }

        public static void RemoveSetup()
        {
            Mounted(root =>
            {
                string folder = root + "\\EFI\\" + SetupFolder;
                if (Directory.Exists(folder)) Directory.Delete(folder, true);
            });
        }

        static void Mounted(Action<string> work)
        {
            string letter = Installed.FreeLetter();
            Installed.Tool("mountvol.exe", letter + " /S");
            try
            {
                work(letter);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is Win32Exception)
            {
                throw new SetupException("The EFI system partition could not be written: " + e.Message, e);
            }
            finally
            {
                Installed.Tool("mountvol.exe", letter + " /D");
            }
        }
    }
}
