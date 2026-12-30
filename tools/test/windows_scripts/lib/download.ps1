# tools/test/windows_scripts/lib/download.ps1

# ==============================================================================
# MODULE: The Native Side of a Download
# DESCRIPTION:
# The clock, the file identities and the waits of ergopti_updater_download.ps1,
# steered through [Native], and the loading of that script with the shipped
# route rules. Dot-sourced after world.ps1.
# ==============================================================================

Add-Doubles @'
using System;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;
public static class Native {
	public static ulong Now = 1000;
	/// Added to the clock each time it is read.
	public static ulong Step;
	public static string Identity = "0000002a:0000000000000007";
	public static bool Creates = true;
	public static List<int> Slept = new List<int>();
	/// What a test looks at while the script waits.
	public static Action Waiting;
	public static List<string> Asked = new List<string>();
	public static void Clear() { Now = 1000; Step = 0; Identity = "0000002a:0000000000000007"; Creates = true; Waiting = null; Slept.Clear(); Asked.Clear(); }
}
public static class ErgoptiUpdaterMonotonicClock {
	public static ulong GetTickCount64() { Native.Now += Native.Step; return Native.Now; }
	public static bool CreateDirectoryW(string path, IntPtr security) {
		// Windows makes one folder, never those above it.
		if (!System.IO.Directory.Exists(System.IO.Path.GetDirectoryName(path))) return false;
		if (Native.Creates) System.IO.Directory.CreateDirectory(path);
		return Native.Creates && security == IntPtr.Zero;
	}
	public static string StagingIdentity(SafeFileHandle handle, bool directory) {
		if (handle.IsClosed) throw new ObjectDisposedException("handle");
		Native.Asked.Add(directory ? "directory" : "file");
		return Native.Identity;
	}
}
public class ErgoptiWindowsProxyConfig { }
public class ErgoptiNativeProxyEx { }
public class ErgoptiNetworkPac { }
/// Something held that says how it was let go.
public class Held : IDisposable {
	public string Refusal;
	public int Times;
	public void Dispose() { Times++; if (!string.IsNullOrEmpty(Refusal)) throw new System.IO.IOException(Refusal); }
}
// Obsolete as the constructor it calls is: the compiler lets one use the other.
[Obsolete] public class Answered : System.Net.HttpWebResponse {
	int status;
	public Answered(int code) { status = code; }
	public override System.Net.HttpStatusCode StatusCode { get { return (System.Net.HttpStatusCode)status; } }
}
namespace Threading { public static class Thread { public static void Sleep(int time) { Native.Slept.Add(time); if (Native.Waiting != null) Native.Waiting(); } } }
namespace Runtime.InteropServices { public static class Marshal { public static int GetLastWin32Error() { return 5; } } }
'@

$Vendor = Get-RepoPath 'ergoptia.windows' 'vendor'
$Policy = Get-RepoPath 'ergoptia.shared' 'core', 'network', 'data', 'proxy_policy.json'
$Defaults = Get-RepoPath 'updater' 'data', 'defaults.json'
Set-StrictMode -Off
. (Join-Path $Vendor 'ergopti_updater_download.ps1')
. (Join-Path $Vendor 'ergopti_network_routes.ps1')
