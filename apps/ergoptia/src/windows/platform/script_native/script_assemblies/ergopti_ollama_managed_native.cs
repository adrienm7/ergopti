// windows/platform/script_native/script_assemblies/ergopti_ollama_managed_native.cs

// Compiled at build time into ergopti_ollama_managed_native.dll ({tools.build}/windows/build_windows_script_assemblies.ps1);
// ollama_managed_files.ps1 loads it instead of compiling C# at run time.

using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace Ergopti.Ollama {
 public static class ManagedNative {
  [StructLayout(LayoutKind.Sequential)] struct SecurityAttributes {
   public int Length; public IntPtr Descriptor;
   [MarshalAs(UnmanagedType.Bool)] public bool Inherit;
  }
  [StructLayout(LayoutKind.Sequential)] struct FileInfo {
   public uint Attributes, CreationLow, CreationHigh, AccessLow, AccessHigh,
    WriteLow, WriteHigh, Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
  }
  [StructLayout(LayoutKind.Sequential)] struct IoStatus { public IntPtr Status, Information; }
  [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern bool CreateDirectory(string path, ref SecurityAttributes security);
  [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern IntPtr CreateFile(string path, uint access, uint share, IntPtr security,
   uint disposition, uint flags, IntPtr template);
  [DllImport("kernel32", SetLastError=true)] static extern bool GetFileInformationByHandle(IntPtr handle, out FileInfo info);
  [DllImport("kernel32", SetLastError=true)] public static extern bool CloseHandle(IntPtr handle);
  [DllImport("ntdll")] static extern int NtSetInformationFile(IntPtr handle, out IoStatus status,
   IntPtr info, uint bytes, int informationClass);
  [DllImport("ntdll")] static extern uint RtlNtStatusToDosError(int status);
  [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetFileAttributes(string path);
  public static bool PathIsAbsent(string path) {
   if(GetFileAttributes(path)!=0xffffffffu) return false;
   int error=Marshal.GetLastWin32Error();
   if(error==2 || error==3) return true;
   throw new Win32Exception(error);
  }
  public static void DeleteExactDirectory(IntPtr handle) {
   var memory=Marshal.AllocHGlobal(1);
   try {
    Marshal.WriteByte(memory,1);
    IoStatus status;
    int result=NtSetInformationFile(handle,out status,memory,1,13);
    if(result<0) throw new Win32Exception((int)RtlNtStatusToDosError(result));
   } finally { Marshal.FreeHGlobal(memory); }
  }
  public static System.IO.FileStream OpenRegularFile(string path, bool retire) {
   var handle=CreateFile(path, 0x80000000u | (retire ? 0x10000u : 0u), 1,
    IntPtr.Zero, 3, 0x00200000u, IntPtr.Zero);
   if(handle==new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
   FileInfo info;
   if(!GetFileInformationByHandle(handle,out info) || (info.Attributes & 0x410)!=0) {
    int error=Marshal.GetLastWin32Error(); CloseHandle(handle);
    throw new Win32Exception(error==0 ? 4390 : error,"Source is not a regular non-reparse file.");
   }
   var owned=new SafeFileHandle(handle,true);
   try { return new System.IO.FileStream(owned,System.IO.FileAccess.Read); }
   catch { owned.Dispose(); throw; }
  }
  // A second reader beside the lease a running launcher holds: that lease has DELETE
  // access and shares no DELETE, so a reader asks for no DELETE and shares it.
  public static System.IO.FileStream OpenObservedFile(string path) {
   var handle=CreateFile(path,0x80000000u,5,IntPtr.Zero,3,0x00200000u,IntPtr.Zero);
   if(handle==new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
   FileInfo info;
   if(!GetFileInformationByHandle(handle,out info) || (info.Attributes & 0x410)!=0) {
    int error=Marshal.GetLastWin32Error(); CloseHandle(handle);
    throw new Win32Exception(error==0 ? 4390 : error,"Source is not a regular non-reparse file.");
   }
   var owned=new SafeFileHandle(handle,true);
   try { return new System.IO.FileStream(owned,System.IO.FileAccess.Read); }
   catch { owned.Dispose(); throw; }
  }
  public static IntPtr OpenObservedDirectory(string path) {
   var handle=CreateFile(path,0x80u,7,IntPtr.Zero,3,0x02200000u,IntPtr.Zero);
   if(handle==new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
   FileInfo info;
   if(!GetFileInformationByHandle(handle,out info) || (info.Attributes & 0x10)==0 || (info.Attributes & 0x400)!=0) {
    int error=Marshal.GetLastWin32Error(); CloseHandle(handle);
    throw new Win32Exception(error==0 ? 4390 : error,"Untrusted managed directory shape.");
   }
   return handle;
  }
  public static System.IO.FileStream CreateOwnedFile(string path) {

   var handle=CreateFile(path,0xc0010000u,1,IntPtr.Zero,1,0x00200000u,IntPtr.Zero);
   if(handle==new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
   var owned=new SafeFileHandle(handle,true);
   try { return new System.IO.FileStream(owned,System.IO.FileAccess.ReadWrite); }
   catch { owned.Dispose(); throw; }
  }
  public static void CreateProtectedDirectory(string path, byte[] descriptor) {
   var pinned=GCHandle.Alloc(descriptor, GCHandleType.Pinned);
   try {
    var security=new SecurityAttributes { Length=Marshal.SizeOf(typeof(SecurityAttributes)),
     Descriptor=pinned.AddrOfPinnedObject(), Inherit=false };
    if (!CreateDirectory(path, ref security)) throw new Win32Exception(Marshal.GetLastWin32Error());
   } finally { pinned.Free(); }
  }
  public static IntPtr OpenDirectory(string path, bool rename) {
   uint access=0x80u | (rename ? 0x10000u : 0u);
   var handle=CreateFile(path, access, 3, IntPtr.Zero, 3, 0x02200000u, IntPtr.Zero);
   if (handle==new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
   FileInfo info;
   if (!GetFileInformationByHandle(handle, out info) || (info.Attributes & 0x10)==0 || (info.Attributes & 0x400)!=0) {
    int error=Marshal.GetLastWin32Error(); CloseHandle(handle);
    throw new Win32Exception(error==0 ? 4390 : error, "Untrusted managed directory shape.");
   }
   return handle;
  }
  public static string Identity(IntPtr handle) {
   FileInfo info;
   if (!GetFileInformationByHandle(handle, out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
   return info.Volume.ToString("x8")+":"+info.IndexHigh.ToString("x8")+info.IndexLow.ToString("x8");
  }
  public static void RenameCreate(IntPtr source, string destination) {
   // Rename through the exact DELETE-capable source handle, which never shares
   // DELETE. A path-based MoveFileEx would require releasing that identity fence.
   string absolute=System.IO.Path.GetFullPath(destination);
   string native=absolute.StartsWith(@"\\?\") ? @"\??\"+absolute.Substring(4) : @"\??\"+absolute;
   byte[] name=System.Text.Encoding.Unicode.GetBytes(native);
   int rootOffset=IntPtr.Size==8 ? 8 : 4;
   int lengthOffset=rootOffset+IntPtr.Size, nameOffset=lengthOffset+4;
   var memory=Marshal.AllocHGlobal(nameOffset+name.Length);
   try {
    for(int n=0;n<nameOffset+name.Length;n++) Marshal.WriteByte(memory,n,0);
    Marshal.WriteIntPtr(memory,rootOffset,IntPtr.Zero);
    Marshal.WriteInt32(memory,lengthOffset,name.Length);
    Marshal.Copy(name,0,IntPtr.Add(memory,nameOffset),name.Length);
    IoStatus status;
    int result=NtSetInformationFile(source,out status,memory,(uint)(nameOffset+name.Length),10);
    if(result<0) throw new Win32Exception((int)RtlNtStatusToDosError(result));
   } finally { Marshal.FreeHGlobal(memory); }
  }
 }
}
