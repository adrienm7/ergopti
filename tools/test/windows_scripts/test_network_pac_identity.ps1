# tools/test/windows_scripts/test_network_pac_identity.ps1

# ==============================================================================
# MODULE: The PAC Program Is the One That Was Built
# DESCRIPTION:
# The file that names the PAC program is held while that program runs, read as it
# was written, and let go; the shared rules it goes by hold plain words only.
# ergopti_network_pac.ps1 over a program that looks at that file.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/held_readers.ps1')
Add-Doubles @'
using System.IO;
public class NativeAnswer { public bool Ok = true, OwnersRetired = true; public string Kind = "pac_routes", Proxy = "DIRECT"; }
public static class ErgoptiWindowsProxyConfig { }
public static class ErgoptiNativeProxyEx { public static int CleanupReserveMilliseconds = 250; }
public static class ErgoptiNetworkPac {
	public static string Named, Seen;
	/// Whether another program could replace what the file says at this moment.
	public static string Look() { try { using (new FileStream(Named, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) return "free"; } catch (IOException) { return "held"; } }
	public static NativeAnswer Execute(string program, string digest, string url, string host, string pac, long deadline, int reserve, int script, int proxy, int heap, int queries, int hops) { Seen = Look(); return new NativeAnswer(); }
}
'@
$Vendor = Get-RepoPath 'ergoptia.windows' 'vendor'
$PolicyFile = Get-RepoPath 'ergoptia.shared' 'core', 'network', 'data', 'proxy_policy.json'
Set-StrictMode -Off
$World.Loaded = [Collections.Generic.List[string]]::new()
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_network_pac.json') { return [ErgoptiNetworkPac]::Named }
	if ($ChildPath -match '^ergopti_.*\.ps1$') { $World.Loaded.Add($ChildPath) }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}
. (Microsoft.PowerShell.Management\Join-Path $Vendor 'ergopti_network_routes.ps1')
$Good = '{"schema_version":1,"exe_sha256":"' + ('a' * 64) + '","source_fingerprint":"' + ('b' * 64) + '","note":"' + "$([char]0xe9)" + '"}'
$Utf8 = [System.Text.UTF8Encoding]::new($false)

<#
.SYNOPSIS
Asks the PAC program for a route, over the file that names it as these bytes, and the rules as a case changes them.
#>
function Find-Pac([byte[]]$Bytes, [scriptblock]$Change = { }) {
	[ErgoptiNetworkPac]::Named = "$($World.Folder)/pac.json"; [ErgoptiNetworkPac]::Seen = $null
	[System.IO.File]::WriteAllBytes([ErgoptiNetworkPac]::Named, $Bytes)
	$Rules = [System.IO.File]::ReadAllText($PolicyFile) | ConvertFrom-Json
	& $Change $Rules
	return (Resolve-ErgoptiFullUrlPac 'https://a.example/' 'http://pac.example/' $false 5 $Rules).Proxy
}

Test-Case 'the three native parts are loaded with the routes' {
	Assert-Equal @($World.Loaded) @('ergopti_windows_proxy_config.ps1', 'ergopti_native_proxy_ex.ps1', 'ergopti_network_pac.ps1')
}

Test-Case 'the file that names the program is held while it runs, then let go' {
	Assert-Equal (Find-Pac $Utf8.GetBytes($Good)) 'DIRECT'
	Assert-Equal @([ErgoptiNetworkPac]::Seen, [ErgoptiNetworkPac]::Look()) @('held', 'free')
	Assert-Unheld
	Assert-Refused { Find-Pac $Utf8.GetBytes($Good.Replace('"schema_version":1', '"schema_version":2')) } 'Native PAC source identity was refused.'
	Assert-Refused { Find-Pac $Utf8.GetBytes($Good.PadRight(65537)) } 'Native PAC identity bound was refused.'
	Assert-Equal @([ErgoptiNetworkPac]::Seen, [ErgoptiNetworkPac]::Look()) @('', 'free') 'a refused one too'
}

Test-Case 'the file that names the program is read as it was written' {
	$Latin = [System.Text.Encoding]::Latin1.GetBytes($Good)
	$Marked = [byte[]](0xef, 0xbb, 0xbf) + $Utf8.GetBytes($Good)
	foreach ($Bytes in $Latin, $Marked) {
		$Said = $null
		try { [void](Find-Pac $Bytes) } catch { $Said = $_.Exception.GetType().Name }
		Assert-Equal @(($null -ne $Said), [ErgoptiNetworkPac]::Seen) @($true, '') "bytes $($Bytes[0]) $($Bytes.Length)"
	}
}

Test-Case 'the shared rules hold words, not things that read the same' {
	foreach ($Change in { $args[0].native_pac.source_acquisition.allowed_schemes = @([System.Text.StringBuilder]::new('http'), 'https') }, { $args[0].native_pac.source_acquisition.encodings = @([System.Text.StringBuilder]::new('utf-8'), 'utf-8-bom', 'utf-16le-bom', 'utf-16be-bom') }) {
		Assert-Refused { Find-Pac $Utf8.GetBytes($Good) $Change } 'Canonical PAC source acquisition was refused.'
	}
}

Test-Case 'a refusal without a number names none' {
	Assert-Equal (New-ErgoptiRouteRefusal -ObservedNative $true).Receipt @{ backend = 'winhttp'; stage = 'proxy_resolve'; failure_provenance = 'verified'; proxy_resolution_status = 'unavailable' }
}

Complete-Test
