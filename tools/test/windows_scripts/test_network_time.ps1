# tools/test/windows_scripts/test_network_time.ps1

# ==============================================================================
# MODULE: The Time a Route May Take
# DESCRIPTION:
# Resolve-ErgoptiNativeNetworkRoutes with a clock a case moves: a route found
# after the time of its request is refused, wherever the time ran out.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles 'namespace Diagnostics { public class Stopwatch { public static int Looks, Late; public static Stopwatch StartNew() { return new Stopwatch(); } public long ElapsedMilliseconds { get { Looks++; return Looks >= Late ? 1000 : 0; } } } } public static class Hands { public static void Set(int late) { Diagnostics.Stopwatch.Looks = 0; Diagnostics.Stopwatch.Late = late; } public static int Looks { get { return Diagnostics.Stopwatch.Looks; } } }'
. (Join-Path $PSScriptRoot 'lib/network.ps1')

# The identity of the PAC program is built with it: the test writes its own.
$World.Manifest = "$($World.Root)/pac.json"
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_network_pac.json') { return $World.Manifest }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}

<#
.SYNOPSIS
Finds a route while time runs out at one of its looks; says it is found, or why not.
#>
function Find-Late([int]$Late, [string]$Url = 'https://a.example/', [hashtable]$Environment = @{}, [hashtable]$Settings = @{}, [int]$Budget = 1000) {
	[Hands]::Set($Late)
	$World.Given = $Environment
	$World.Settings = [ordered]@{ Ok = $true; Absent = $false; AutoDetect = $false; PacUrl = ''; Proxy = ''; Bypass = ''; NativeError = 0; FailureOrigin = '' }
	foreach ($Key in $Settings.Keys) { $World.Settings[$Key] = $Settings[$Key] }
	$Found = Resolve-ErgoptiNativeNetworkRoutes $Url $Budget { [pscustomobject]$World.Settings } { param($Name) $World.Given[$Name] } $PolicyFile $DefaultsFile
	if ($Found.Ok) { return "$($Found.Routes[0].Source)" }
	return "$($Found.Receipt.backend) $($Found.Receipt.stage)"
}

Test-Case 'a route found too late is refused' {
	foreach ($Row in @('http://127.0.0.1/', @{}, 'loopback', 2), @('https://a.example/', @{ https_proxy = 'http://p:1' }, 'environment', 3), @('https://a.example/', @{ https_proxy = 'http://p:1'; no_proxy = 'a.example' }, 'environment_bypass', 3), @('https://a.example/', @{}, 'system_direct', 3)) {
		Assert-Equal @((Find-Late 1000 $Row[0] $Row[1]), [Hands]::Looks) @($Row[2], $Row[3]) $Row[2]
		foreach ($At in 1..$Row[3]) { Assert-Equal (Find-Late $At $Row[0] $Row[1]) 'winhttp proxy_resolve' "$($Row[2]), look $At" }
	}
}

Test-Case 'the time is looked at before what it leads to' {
	Assert-Equal (Find-Late 1000 'http://127.0.0.1/' @{} @{} 1) 'loopback' 'one thousandth of a second is a time'
	Assert-Equal @((Find-Late 1000 'https://a.example/' @{ ERGOPTI_PROXY_OVERRIDE = 'direct' }), (Find-Late 1 'https://a.example/' @{ ERGOPTI_PROXY_OVERRIDE = 'direct' })) @('override', 'winhttp proxy_resolve') 'even for what the user chose'
	Assert-Equal (Find-Late 2 'https://a.example/' @{ https_proxy = 'http://p:1'; no_proxy = '*.x' }) 'winhttp proxy_resolve' 'a list is not judged once it is too late'
	Assert-Equal (Find-Late 2 'https://a.example/' @{} @{ Ok = $false }) 'winhttp proxy_resolve' 'nor is Windows asked'
}

Test-Case 'a PAC is asked when there is just the time for it' {
	foreach ($Pair in @(1500, 'native_direct'), @(1499, 'pac_unavailable_direct')) {
		[Net1]::Clear(); Write-Fixture $World.Manifest ('{"schema_version":1,"exe_sha256":"' + ('a' * 64) + '","source_fingerprint":"' + ('b' * 64) + '"}')
		Assert-Equal (Find-Late 1000 'https://a.example/' @{} @{ PacUrl = 'http://pac.example/' } $Pair[0]) $Pair[1] "$($Pair[0]) ms"
	}
}

Complete-Test
