using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace LightyOS.Setup
{
    static class Native
    {
        const uint GenericRead = 0x80000000;
        const uint GenericWrite = 0x40000000;
        const uint ShareReadWrite = 3;
        const uint CreateAlways = 2;
        const uint OpenExisting = 3;
        const uint LockVolume = 0x00090018;
        const uint DismountVolume = 0x00090020;
        const uint GetDeviceNumber = 0x002D1080;
        const uint DeleteDriveLayout = 0x0007C100;
        const uint UpdateProperties = 0x00070140;
        const uint TokenAdjustPrivileges = 0x20;
        const uint TokenQuery = 0x8;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool CreateDirectoryW(string name, IntPtr security);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool DeviceIoControl(SafeFileHandle device, uint code, IntPtr input, int inputSize, [Out] byte[] output, int outputSize, out int returned, IntPtr overlapped);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr FindFirstVolumeW(StringBuilder name, int length);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool FindNextVolumeW(IntPtr find, StringBuilder name, int length);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool FindVolumeClose(IntPtr find);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern uint GetFirmwareEnvironmentVariableExW(string name, string guid, [Out] byte[] buffer, uint size, out uint attributes);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool SetFirmwareEnvironmentVariableExW(string name, string guid, byte[] value, uint size, uint attributes);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetFirmwareType(out uint type);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern uint QueryDosDeviceW(string name, StringBuilder target, int length);

        [DllImport("kernel32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool IsProcessorFeaturePresent(uint feature);

        [DllImport("kernel32.dll")]
        static extern IntPtr GetCurrentProcess();

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool CloseHandle(IntPtr handle);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);

        [DllImport("advapi32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool LookupPrivilegeValueW(string system, string name, out long luid);

        [DllImport("advapi32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool AdjustTokenPrivileges(IntPtr token, [MarshalAs(UnmanagedType.Bool)] bool disableAll, ref TokenPrivilege state, uint length, IntPtr previous, IntPtr returned);

        [StructLayout(LayoutKind.Sequential, Pack = 4)]
        struct TokenPrivilege
        {
            public uint Count;
            public long Luid;
            public uint Attributes;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct MemoryStatus
        {
            public uint Length;
            public uint Load;
            public ulong TotalPhysical;
            public ulong AvailablePhysical;
            public ulong TotalPageFile;
            public ulong AvailablePageFile;
            public ulong TotalVirtual;
            public ulong AvailableVirtual;
            public ulong AvailableExtendedVirtual;
        }

        public static bool IsUefi => GetFirmwareType(out uint type) && type == 2;

        public static bool SupportsSse42 => IsProcessorFeaturePresent(38);

        public static ulong TotalMemory
        {
            get
            {
                var status = new MemoryStatus { Length = (uint)Marshal.SizeOf(typeof(MemoryStatus)) };
                return GlobalMemoryStatusEx(ref status) ? status.TotalPhysical : 0;
            }
        }

        static SafeFileHandle Open(string path, bool write, uint disposition)
        {
            SafeFileHandle handle = CreateFileW(path, write ? GenericRead | GenericWrite : GenericRead, ShareReadWrite, IntPtr.Zero, disposition, 0, IntPtr.Zero);
            if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            return handle;
        }

        static void Control(SafeFileHandle device, uint code)
        {
            if (!DeviceIoControl(device, code, IntPtr.Zero, 0, null, 0, out _, IntPtr.Zero)) throw new Win32Exception(Marshal.GetLastWin32Error());
        }

        public static FileStream OpenDisk(int number, bool write)
        {
            return new FileStream(Open("\\\\.\\PhysicalDrive" + number, write, OpenExisting), write ? FileAccess.ReadWrite : FileAccess.Read, 1);
        }

        public static FileStream CreateFile(string path)
        {
            return new FileStream(Open(path, true, CreateAlways), FileAccess.ReadWrite, 1 << 16);
        }

        public static FileStream OpenFile(string path)
        {
            return new FileStream(Open(path, false, OpenExisting), FileAccess.Read, 1 << 16);
        }

        public static string DevicePath(string volume)
        {
            var target = new StringBuilder(1024);
            if (QueryDosDeviceW(volume.Substring(4).TrimEnd('\\'), target, target.Capacity) == 0) throw new Win32Exception(Marshal.GetLastWin32Error());
            return target.ToString();
        }

        public static void CreateDirectory(string path)
        {
            if (CreateDirectoryW(path, IntPtr.Zero)) return;
            int error = Marshal.GetLastWin32Error();
            if (error != 183) throw new Win32Exception(error);
        }

        public static void ClearLayout(FileStream disk)
        {
            DeviceIoControl(disk.SafeFileHandle, DeleteDriveLayout, IntPtr.Zero, 0, null, 0, out _, IntPtr.Zero);
            RefreshDisk(disk);
        }

        public static void RefreshDisk(FileStream disk)
        {
            DeviceIoControl(disk.SafeFileHandle, UpdateProperties, IntPtr.Zero, 0, null, 0, out _, IntPtr.Zero);
        }

        public static DisposableList LockVolumes(int disk)
        {
            var locked = new DisposableList();
            var name = new StringBuilder(260);
            IntPtr find = FindFirstVolumeW(name, name.Capacity);
            if (find == new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
            try
            {
                do
                {
                    if (DiskOfVolume(name.ToString().TrimEnd('\\')) != disk) continue;
                    SafeFileHandle volume = Open(name.ToString().TrimEnd('\\'), true, OpenExisting);
                    locked.Add(volume);
                    for (int attempt = 0; ; attempt++)
                    {
                        try
                        {
                            Control(volume, LockVolume);
                            break;
                        }
                        catch (Win32Exception) when (attempt < 20)
                        {
                            System.Threading.Thread.Sleep(250);
                        }
                    }
                    Control(volume, DismountVolume);
                }
                while (FindNextVolumeW(find, name, name.Capacity));
            }
            catch (Win32Exception e)
            {
                locked.Dispose();
                throw new SetupException("The USB drive is being used by another program. Close any open files or windows on it and try again.", e);
            }
            finally
            {
                FindVolumeClose(find);
            }
            return locked;
        }

        static int DiskOfVolume(string path)
        {
            using (SafeFileHandle volume = CreateFileW(path, 0, ShareReadWrite, IntPtr.Zero, OpenExisting, 0, IntPtr.Zero))
            {
                var data = new byte[12];
                if (volume.IsInvalid || !DeviceIoControl(volume, GetDeviceNumber, IntPtr.Zero, 0, data, data.Length, out _, IntPtr.Zero)) return -1;
                return BitConverter.ToInt32(data, 0) == 7 ? BitConverter.ToInt32(data, 4) : -1;
            }
        }

        public static void EnableFirmwareAccess()
        {
            if (!OpenProcessToken(GetCurrentProcess(), TokenAdjustPrivileges | TokenQuery, out IntPtr token)) throw new Win32Exception(Marshal.GetLastWin32Error());
            try
            {
                var privilege = new TokenPrivilege { Count = 1, Attributes = 2 };
                if (!LookupPrivilegeValueW(null, "SeSystemEnvironmentPrivilege", out privilege.Luid)) throw new Win32Exception(Marshal.GetLastWin32Error());
                bool adjusted = AdjustTokenPrivileges(token, false, ref privilege, 0, IntPtr.Zero, IntPtr.Zero);
                int error = Marshal.GetLastWin32Error();
                if (!adjusted || error != 0) throw new Win32Exception(error);
            }
            finally
            {
                CloseHandle(token);
            }
        }

        public static byte[] ReadVariable(string name, string guid)
        {
            var buffer = new byte[4096];
            uint size = GetFirmwareEnvironmentVariableExW(name, guid, buffer, (uint)buffer.Length, out _);
            if (size == 0)
            {
                int error = Marshal.GetLastWin32Error();
                if (error == 0 || error == 203) return null;
                throw new Win32Exception(error);
            }
            Array.Resize(ref buffer, (int)size);
            return buffer;
        }

        public static void WriteVariable(string name, string guid, byte[] value)
        {
            if (!SetFirmwareEnvironmentVariableExW(name, guid, value, (uint)value.Length, 7))
            {
                int error = Marshal.GetLastWin32Error();
                if (value.Length == 0 && error == 203) return;
                throw new Win32Exception(error);
            }
        }
    }

    sealed class DisposableList : System.Collections.Generic.List<IDisposable>, IDisposable
    {
        public void Dispose()
        {
            foreach (IDisposable item in this) item.Dispose();
            Clear();
        }
    }
}
