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

<#
.SYNOPSIS
Finds a route while time runs out at one of its looks; says it is found, or why not.
#>
function Find-Late([int]$Late, [string]$Url = 'https://a.example/', [hashtable]$Environment = @{}) {
	[Hands]::Set($Late)
	$World.Given = $Environment
	$Found = Resolve-ErgoptiNativeNetworkRoutes $Url 1000 { [pscustomobject]@{ Ok = $true; Absent = $false; AutoDetect = $false; PacUrl = ''; Proxy = ''; Bypass = '' } } { param($Name) $World.Given[$Name] } $PolicyFile $DefaultsFile
	if ($Found.Ok) { return "$($Found.Routes[0].Source)" }
	return "$($Found.Receipt.backend) $($Found.Receipt.stage)"
}

Test-Case 'a route found too late is refused' {
	foreach ($Row in @('http://127.0.0.1/', @{}, 'loopback', 2), @('https://a.example/', @{ https_proxy = 'http://p:1' }, 'environment', 3), @('https://a.example/', @{ https_proxy = 'http://p:1'; no_proxy = 'a.example' }, 'environment_bypass', 3), @('https://a.example/', @{}, 'system_direct', 3)) {
		Assert-Equal @((Find-Late 1000 $Row[0] $Row[1]), [Hands]::Looks) @($Row[2], $Row[3]) $Row[2]
		foreach ($At in 1..$Row[3]) { Assert-Equal (Find-Late $At $Row[0] $Row[1]) 'winhttp proxy_resolve' "$($Row[2]), look $At" }
	}
}

Complete-Test
