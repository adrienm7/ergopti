// windows/platform/script_native/script_assemblies/ergopti_ollama_runtime_observation.cs

// Compiled at build time into ergopti_ollama_runtime_observation.dll ({tools.build}/windows/build_windows_script_assemblies.ps1);
// ollama-runtime-launch.ps1 loads it instead of compiling C# at run time.

using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace Ergopti.Ollama {
 public static class RuntimeObservation {
  [DllImport("kernel32")] public static extern ulong GetTickCount64();
  [DllImport("kernel32",SetLastError=true)] static extern bool GetProcessTimes(IntPtr process, out long created, out long ended, out long kernel, out long user);
  public static long CreationTime(IntPtr retainedProcess) {
   long created,ended,kernel,user;
   if(!GetProcessTimes(retainedProcess,out created,out ended,out kernel,out user)) throw new Win32Exception(Marshal.GetLastWin32Error());
   if(created<=0) throw new InvalidOperationException("Retained child has no creation identity.");
   return created;
  }
  [DllImport("kernel32",SetLastError=true)] static extern bool IsProcessInJob(IntPtr p, IntPtr job, out bool inside);
  [DllImport("kernel32",SetLastError=true)] static extern bool QueryInformationJobObject(IntPtr job, int kind, byte[] data, uint size, IntPtr length);
  [DllImport("ntdll")] static extern int NtQueryInformationProcess(IntPtr process, int kind, long[] data, int size, IntPtr length);
  // A console process started without a window still has a conhost.exe, created as
  // its child and inside its job: it serves the leader and ends with it, so it is no
  // descendant to wait for. Only this process's own host is excluded, by exact parent.
  // A member that cannot be read stays counted, so the start refuses rather than guesses.
  static bool IsOwnConsoleHost(uint pid, uint self) {
   try {
    using(var process=System.Diagnostics.Process.GetProcessById((int)pid)) {
     var basic=new long[6];
     if(NtQueryInformationProcess(process.Handle,0,basic,48,IntPtr.Zero)!=0 || basic[5]!=self) return false;
     var system=Environment.GetFolderPath(Environment.SpecialFolder.System);
     return string.Equals(process.MainModule.FileName,System.IO.Path.Combine(system,"conhost.exe"),StringComparison.OrdinalIgnoreCase);
    }
   }
   catch(ArgumentException) { return false; }
   catch(InvalidOperationException) { return false; }
   catch(Win32Exception) { return false; }
  }
  public static uint ActiveProcesses() {
   bool inside;
   if(!IsProcessInJob(System.Diagnostics.Process.GetCurrentProcess().Handle,IntPtr.Zero,out inside)) throw new Win32Exception(Marshal.GetLastWin32Error());
   if(!inside) throw new InvalidOperationException("Managed runtime has no canonical tree owner.");
   var data=new byte[8+8*1024];
   if(!QueryInformationJobObject(IntPtr.Zero,3,data,(uint)data.Length,IntPtr.Zero)) throw new Win32Exception(Marshal.GetLastWin32Error());
   uint listed=BitConverter.ToUInt32(data,4), self=(uint)System.Diagnostics.Process.GetCurrentProcess().Id, count=0;
   for(uint index=0;index<listed;index++) {
    uint member=(uint)BitConverter.ToUInt64(data,(int)(8+index*8));
    if(member==self || !IsOwnConsoleHost(member,self)) count++;
   }
   return count;
  }
 }
}
