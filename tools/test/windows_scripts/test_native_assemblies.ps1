# tools/test/windows_scripts/test_native_assemblies.ps1

# ==============================================================================
# MODULE: The Native Half of Each Script
# DESCRIPTION:
# A script loads the assembly built beside it, by its own name, when its type is
# not there yet, and nothing once it is: a second load would be refused or give
# another type of the same name.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles 'namespace Reflection { public static class Assembly { public static string Told = ""; public static object LoadFrom(string path) { Told += path + ";"; return null; } } } public static class Loads { public static string Take() { var told = Reflection.Assembly.Told; Reflection.Assembly.Told = ""; return told; } }'
$Vendor = Get-RepoPath 'ergoptia.windows' 'vendor'
$Scripts = @{ ergopti_windows_proxy_config = 'ErgoptiWindowsProxyConfig'; ergopti_native_proxy_ex = 'ErgoptiNativeProxyEx'; ergopti_network_pac = 'ErgoptiNetworkPac'; ergopti_winhttp_transport = 'ErgoptiWinHttpTransport'; ergopti_updater_clock = 'ErgoptiUpdaterMonotonicClock' }
$File = { param($Name) "$Vendor/$($Name.Replace('updater_clock', 'updater_download')).ps1" }

Test-Case 'the assembly beside the script is loaded once' {
	foreach ($Name in $Scripts.Keys) {
		$Said = . (& $File $Name)
		Assert-Equal @($Said, [Loads]::Take()) @($null, "$Vendor/$Name.dll;") $Name
	}
	Add-Doubles (@($Scripts.Values | Sort-Object | ForEach-Object { "public class $_ { }" }) -join "`n")
	foreach ($Name in $Scripts.Keys) {
		$Said = . (& $File $Name)
		Assert-Equal @($Said, [Loads]::Take()) @($null, '') "$Name again"
	}
}

Complete-Test
