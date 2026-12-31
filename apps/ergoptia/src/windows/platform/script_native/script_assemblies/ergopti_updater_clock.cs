// windows/platform/script_native/script_assemblies/ergopti_updater_clock.cs

// Compiled at build time into ergopti_updater_clock.dll ({tools.build}/windows/build_windows_script_assemblies.ps1);
// ergopti_updater_download.ps1 loads it instead of compiling C# at run time.

using System;
using System.Runtime.InteropServices;
public static class ErgoptiUpdaterMonotonicClock
{
    [DllImport("kernel32.dll", ExactSpelling = true)]
    public static extern UInt64 GetTickCount64();
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CreateDirectoryW(string path, IntPtr security);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string path, uint access,
        uint sharing, IntPtr security, uint disposition, uint attributes, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle handle, IntPtr info);
    public static Microsoft.Win32.SafeHandles.SafeFileHandle OpenStagingDirectory(string path)
    {
        var handle = CreateFileW(path, 0, 3, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
        if (handle.IsInvalid) { int error = Marshal.GetLastWin32Error(); handle.Dispose(); throw new System.ComponentModel.Win32Exception(error); }
        return handle;
    }
    public static string StagingIdentity(Microsoft.Win32.SafeHandles.SafeFileHandle handle, bool directory)
    {
        IntPtr info = Marshal.AllocHGlobal(52);
        try {
            if (!GetFileInformationByHandle(handle, info)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            uint attributes = unchecked((uint)Marshal.ReadInt32(info, 0));
            if ((attributes & 0x400) != 0 || ((attributes & 0x10) != 0) != directory)
                throw new InvalidOperationException("Staged file kind was refused.");
            return unchecked((uint)Marshal.ReadInt32(info, 28)).ToString("x8") + ":" +
                unchecked((uint)Marshal.ReadInt32(info, 44)).ToString("x8") + unchecked((uint)Marshal.ReadInt32(info, 48)).ToString("x8");
        } finally { Marshal.FreeHGlobal(info); }
    }
}
