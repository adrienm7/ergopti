# tools/test/windows_scripts/lib/network.ps1

# ==============================================================================
# MODULE: The Network Settings of a Windows
# DESCRIPTION:
# What Windows says of its proxy, its PAC and its WPAD, and the loopback hop, for
# the scripts that choose a route. Each answer is planned by a case; what was
# asked is in [Net1]::Asked. Dot-sourced after world.ps1.
# ==============================================================================

Add-Doubles @'
using System;
using System.Collections.Generic;
public class NativeAnswer {
	public bool Ok = true, OwnersRetired = true;
	public string Kind = "pac_routes", Proxy = "DIRECT", Backend = "native_socket", FailureOrigin = "", NativeErrorDomain = "", Location = "";
	public int NativeError;
}
public static class Net1 {
	public static List<string> Asked = new List<string>();
	public static NativeAnswer Pac, Wpad;
	public static Func<int, object> Settings;
	public static Action During;
	public static void Clear() { Asked.Clear(); Pac = new NativeAnswer(); Wpad = new NativeAnswer { Location = "http://wpad.example/wpad.dat" }; Settings = null; During = null; }
}
public static class ErgoptiWindowsProxyConfig { public static object Read(int bytes) { Net1.Asked.Add("settings " + bytes); return Net1.Settings(bytes); } }
public static class ErgoptiNativeProxyEx { public static int CleanupReserveMilliseconds = 250; }
public static class ErgoptiNetworkPac {
	public static long CurrentTick() { return 100000; }
	public static NativeAnswer Discover(int bytes, long deadline, int reserve) { Net1.Asked.Add("discover " + bytes + " " + deadline + " " + reserve); return Net1.Wpad; }
	public static NativeAnswer Execute(string program, string digest, string url, string host, string pac, long deadline, int reserve, int script, int proxy, int heap, int queries, int hops) {
		Net1.Asked.Add(string.Join(" ", System.IO.Path.GetFileName(program), digest, url, host, pac, deadline, reserve, script, proxy, heap, queries, hops));
		if (Net1.During != null) Net1.During();
		return Net1.Pac;
	}
}
public class ErgoptiRelayHop {
	public static List<string> Made = new List<string>();
	string made;
	public int Port;
	public ErgoptiRelayHop(string scheme, string host, int port, string user, string password, int limit) { made = string.Join(" ", scheme, host, port, "[" + user + "]", "[" + password + "]", limit); }
	public void Start() { Made.Add(made); Port = 40000 + Made.Count; }
}
'@
[Net1]::Clear()
$Vendor = Get-RepoPath 'ergoptia.windows' 'vendor'
$PolicyFile = Get-RepoPath 'ergoptia.shared' 'core', 'network', 'data', 'proxy_policy.json'
$DefaultsFile = Get-RepoPath 'updater' 'data', 'defaults.json'
Set-StrictMode -Off
. (Join-Path $Vendor 'ergopti_network_routes.ps1')
$Rules = Get-ErgoptiNetworkPolicy $PolicyFile

<#
.SYNOPSIS
The shared rules with one of them changed by a body, as an object.
#>
function New-Rules([scriptblock]$Change) {
	$Copy = [System.IO.File]::ReadAllText($PolicyFile) | ConvertFrom-Json
	& $Change $Copy
	return $Copy
}
