# tools/test/windows_scripts/test_network_system_exceptions.ps1

# ==============================================================================
# MODULE: The Exceptions Windows Keeps for Its Proxy
# DESCRIPTION:
# A list in Internet Options with « [::1] », « a:80 » or « 10.0.0.0/8 » refused
# the route, so every download failed. ergopti_network_routes.ps1 replays here the
# cases the driver replays too (tests/corpus/network/
# system_proxy_exception_vectors.json).
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/network.ps1')
$Vectors = [System.IO.File]::ReadAllText((Get-RepoPath 'ergoptia.shared' 'tests', 'corpus', 'network', 'system_proxy_exception_vectors.json')) | ConvertFrom-Json

<#
.SYNOPSIS
The one route of an address when Windows names a relay, or no relay, less these exceptions.
#>
function Find-Way([string]$Url, [string]$Exceptions, [string]$Proxy = 'p:1') {
	$Found = @(Get-ErgoptiStaticRoutes $Url ([pscustomobject]@{ Proxy = $Proxy; Bypass = $Exceptions }) $Rules 'system')
	Assert-Equal $Found.Count 1
	return $Found[0]
}

Test-Case 'every exception that can be read is applied, and none stops a request' {
	Assert-Equal ($Vectors.cases.Count -gt 50) $true
	foreach ($Case in $Vectors.cases) {
		$Named = "$($Case.url) less « $($Case.exceptions) »"
		$Way = Find-Way $Case.url $Case.exceptions
		Assert-Equal $Way.Kind $(if ($Case.direct) { 'direct' } else { 'proxy' }) $Named
		Assert-Equal $(if ($Way.ContainsKey('ExceptionsLeftOut')) { $Way.ExceptionsLeftOut } else { 0 }) $Case.left_out "left out: $Named"
	}
}

Test-Case 'what is left out is told whatever the route' {
	Assert-Equal (Find-Way 'https://a.example/' '<x>' '') @{ Kind = 'direct'; Endpoint = ''; Authentication = 'none'; Source = 'system_direct'; ExceptionsLeftOut = 1 } 'no relay'
	Assert-Equal (Find-Way 'https://a.example/' '<x>;a.example;<y>') @{ Kind = 'direct'; Endpoint = ''; Authentication = 'none'; Source = 'system_bypass'; ExceptionsLeftOut = 2 } 'an exception'
	Assert-Equal (Find-Way 'https://a.example/' '<x>' 'http=p:1') @{ Kind = 'direct'; Endpoint = ''; Authentication = 'none'; Source = 'system_direct'; ExceptionsLeftOut = 1 } 'a relay for the other scheme'
	Assert-Equal (Find-Way 'https://a.example/' '<x>') @{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Authentication = 'current_user_proxy_only'; Source = 'system_proxy'; ExceptionsLeftOut = 1 } 'the relay'
}

Complete-Test
