# tools/test/windows_scripts/test_native_assemblies.ps1

# ==============================================================================
# MODULE: The Native Half of Each Script
# DESCRIPTION:
# A script loads the assembly built beside it, by its own name, when its type is
# not there yet, and nothing once it is: a second load would be refused or give
# another type of the same name.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles 'namespace Reflection { public static class Assembly { public static string Told = ""; public static object LoadFrom(string path) { Told += path + ";"; return Loads.Hop != null && path.EndsWith("ergopti_relay_hop.dll") ? System.Reflection.Assembly.LoadFrom(Loads.Hop) : null; } } } public static class Loads { public static string Hop; public static string Take() { var told = Reflection.Assembly.Told; Reflection.Assembly.Told = ""; return told; } }'
$Vendor = Get-RepoPath 'ergoptia.windows' 'vendor'
$Scripts = @{ ergopti_windows_proxy_config = 'ErgoptiWindowsProxyConfig'; ergopti_native_proxy_ex = 'ErgoptiNativeProxyEx'; ergopti_network_pac = 'ErgoptiNetworkPac'; ergopti_winhttp_transport = 'ErgoptiWinHttpTransport'; ergopti_updater_clock = 'ErgoptiUpdaterMonotonicClock' }
$File = { param($Name) "$Vendor/$($Name.Replace('updater_clock', 'updater_download')).ps1" }

Test-Case 'the assembly beside the script is loaded once' {
	foreach ($Name in $Scripts.Keys) {
		$Said = . (& $File $Name)
		Assert-Equal @($Said, [Loads]::Take()) @($null, "$Vendor/$Name.dll;") $Name
	}
	[void](. "$Vendor/ergopti_network_routes.ps1")
	Assert-Equal ([Loads]::Take()) "$Vendor/ergopti_windows_proxy_config.dll;$Vendor/ergopti_native_proxy_ex.dll;$Vendor/ergopti_network_pac.dll;" 'the rules bring what they ask Windows with'
	Add-Doubles (@($Scripts.Values | Sort-Object | ForEach-Object { "public class $_ { }" }) -join "`n")
	foreach ($Name in $Scripts.Keys) {
		$Said = . (& $File $Name)
		Assert-Equal @($Said, [Loads]::Take()) @($null, '') "$Name again"
	}
}

Test-Case 'the loopback hop is loaded for the first relay that needs one' {
	. (Microsoft.PowerShell.Management\Join-Path $Vendor 'ergopti_network_routes.ps1')
	[void][Loads]::Take()
	[Loads]::Hop = "$($World.Folder)/hop.dll"
	Add-Type -OutputAssembly ([Loads]::Hop) -TypeDefinition 'public class ErgoptiRelayHop { public int Port = 7; public ErgoptiRelayHop(string scheme, string host, int port, string user, string password, int limit) { } public void Start() { } }'
	foreach ($Relay in 'http://me:x@one.example:1', 'http://me:x@two.example:1') { Assert-Equal (Resolve-ErgoptiRelayEndpoint $Relay $null) 'http://127.0.0.1:7/' }
	Assert-Equal ([Loads]::Take()) "$Vendor/ergopti_relay_hop.dll;"
}

Complete-Test
