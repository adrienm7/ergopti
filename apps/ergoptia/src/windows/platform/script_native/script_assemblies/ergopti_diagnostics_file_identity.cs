// windows/platform/script_native/script_assemblies/ergopti_diagnostics_file_identity.cs

// Compiled at build time into ergopti_diagnostics_file_identity.dll ({tools.build}/windows/build_windows_script_assemblies.ps1);
// ergopti_diagnostics.ps1 loads it instead of compiling C# at run time.

using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace ErgoptiDiagnosticPrivate {
    public static class FileIdentityV1 {
        // BY_HANDLE_FILE_INFORMATION consists of exactly thirteen DWORDs.
        // FILETIME pairs stay explicit DWORDs; there is no architecture-sized field.
        [StructLayout(LayoutKind.Sequential, Pack = 4, Size = 52)]
        private struct ByHandleFileInformation {
            public UInt32 FileAttributes;
            public UInt32 CreationTimeLow;
            public UInt32 CreationTimeHigh;
            public UInt32 LastAccessTimeLow;
            public UInt32 LastAccessTimeHigh;
            public UInt32 LastWriteTimeLow;
            public UInt32 LastWriteTimeHigh;
            public UInt32 VolumeSerialNumber;
            public UInt32 FileSizeHigh;
            public UInt32 FileSizeLow;
            public UInt32 NumberOfLinks;
            public UInt32 FileIndexHigh;
            public UInt32 FileIndexLow;
        }

        public sealed class Identity {
            public readonly UInt32 VolumeSerialNumber;
            public readonly UInt32 FileIndexHigh;
            public readonly UInt32 FileIndexLow;
            internal Identity(UInt32 volume, UInt32 high, UInt32 low) {
                VolumeSerialNumber = volume;
                FileIndexHigh = high;
                FileIndexLow = low;
            }
        }

        [DllImport("kernel32.dll", ExactSpelling = true, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(
            SafeFileHandle file, out ByHandleFileInformation information);

        public static Identity Capture(FileStream stream) {
            if (stream == null) {
                throw new ArgumentNullException("stream");
            }
            // SafeHandle marshalling retains the handle during the native call.
            // Reading this property may flush FileStream's own buffer, but the
            // helper never closes the stream, seeks it or reads/writes its bytes.
            SafeFileHandle handle = stream.SafeFileHandle;
            if (handle == null || handle.IsInvalid || handle.IsClosed) {
                throw new InvalidOperationException("Invalid diagnostic evidence handle.");
            }
            if (Marshal.SizeOf(typeof(ByHandleFileInformation)) != 52) {
                throw new InvalidOperationException("Diagnostic file identity ABI refused.");
            }
            ByHandleFileInformation information;
            if (!GetFileInformationByHandle(handle, out information)) {
                int error = Marshal.GetLastWin32Error();
                throw new Win32Exception(error, "Native diagnostic file identity query failed.");
            }
            if (information.NumberOfLinks != 1) {
                throw new InvalidOperationException("Multiple-link diagnostic evidence refused.");
            }
            return new Identity(information.VolumeSerialNumber,
                information.FileIndexHigh, information.FileIndexLow);
        }
    }
}
