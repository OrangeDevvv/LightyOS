using System;
using System.IO;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading;

namespace LightyOS.Setup
{
    static class ReleaseImage
    {
        const string Downloads = "https://github.com/OrangeDevvv/LightyOS/releases/download/";

        public static readonly string Tag = Metadata("ReleaseTag");
        public static readonly string FileName = Metadata("IsoName");
        public static readonly string Sha256 = Metadata("IsoSha256");
        public static readonly long Size = long.Parse(Metadata("IsoSize"));

        public static string Version => Tag.TrimStart('v');

        static string Metadata(string key)
        {
            return Assembly.GetExecutingAssembly().GetCustomAttributes<AssemblyMetadataAttribute>().FirstOrDefault(a => a.Key == key)?.Value ?? "";
        }

        static string CacheDirectory => Path.Combine(Path.GetTempPath(), "LightyOS-Setup");

        public static string Obtain(ProgressHandler progress, CancellationToken cancel)
        {
            if (FileName.Length == 0) throw new SetupException("This copy of LightyOS Setup was not built from a release. Download it from the releases page.");
            string beside = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, FileName);
            if (IsValid(beside, progress, cancel)) return beside;
            Directory.CreateDirectory(CacheDirectory);
            string cached = Path.Combine(CacheDirectory, FileName);
            if (IsValid(cached, progress, cancel)) return cached;
            var drive = new DriveInfo(Path.GetPathRoot(cached));
            if (drive.AvailableFreeSpace < Size + 512 * Storage.Mib) throw new SetupException("There is not enough free space on " + drive.Name + " to download LightyOS (" + Storage.Human(Size) + ").");
            for (int attempt = 1; ; attempt++)
            {
                try
                {
                    Download(cached, progress, cancel);
                    break;
                }
                catch (Exception e) when ((e is WebException || e is IOException) && !cancel.IsCancellationRequested)
                {
                    if (attempt == 5) throw new SetupException("LightyOS could not be downloaded. Check the internet connection and try again.", e);
                    progress("Connection lost. Trying again...", -1);
                    if (cancel.WaitHandle.WaitOne(3000)) cancel.ThrowIfCancellationRequested();
                }
            }
            if (IsValid(cached, progress, cancel)) return cached;
            File.Delete(cached);
            throw new SetupException("The download is damaged. Try again.");
        }

        public static void DeleteCache()
        {
            try
            {
                if (Directory.Exists(CacheDirectory)) Directory.Delete(CacheDirectory, true);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
            }
        }

        static void Download(string path, ProgressHandler progress, CancellationToken cancel)
        {
            using (var file = new FileStream(path, FileMode.OpenOrCreate, FileAccess.Write, FileShare.Read))
            {
                if (file.Length >= Size) file.SetLength(0);
                var request = (HttpWebRequest)WebRequest.Create(Downloads + Tag + "/" + FileName);
                request.UserAgent = "LightyOS-Setup";
                request.ReadWriteTimeout = 30000;
                if (file.Length > 0) request.AddRange(file.Length);
                using (cancel.Register(request.Abort))
                using (var response = (HttpWebResponse)request.GetResponse())
                using (Stream body = response.GetResponseStream())
                {
                    if (response.StatusCode != HttpStatusCode.PartialContent) file.SetLength(0);
                    file.Position = file.Length;
                    var buffer = new byte[1 << 17];
                    int n;
                    while ((n = body.Read(buffer, 0, buffer.Length)) > 0)
                    {
                        cancel.ThrowIfCancellationRequested();
                        file.Write(buffer, 0, n);
                        progress("Downloading LightyOS (" + Storage.Human(file.Length) + " of " + Storage.Human(Size) + ")", (double)file.Length / Size);
                    }
                }
                if (file.Length < Size) throw new IOException("Incomplete download");
            }
        }

        static bool IsValid(string path, ProgressHandler progress, CancellationToken cancel)
        {
            if (!File.Exists(path) || new FileInfo(path).Length != Size) return false;
            using (var sha = SHA256.Create())
            using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16, FileOptions.SequentialScan))
            {
                var buffer = new byte[1 << 20];
                long done = 0;
                int n;
                while ((n = file.Read(buffer, 0, buffer.Length)) > 0)
                {
                    cancel.ThrowIfCancellationRequested();
                    sha.TransformBlock(buffer, 0, n, null, 0);
                    done += n;
                    progress("Checking the download", (double)done / Size);
                }
                sha.TransformFinalBlock(buffer, 0, 0);
                return string.Concat(sha.Hash.Select(b => b.ToString("x2"))) == Sha256;
            }
        }
    }
}
