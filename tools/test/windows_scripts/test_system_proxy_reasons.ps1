# tools/test/windows_scripts/test_system_proxy_reasons.ps1

# ==============================================================================
# MODULE: Why an Automatic Proxy Is Not Given
# DESCRIPTION:
# ergopti_system_proxy_worker.ps1 for the rule that refuses a lookup, read from the
# errors of PowerShell since the worker itself only says « refused »: a wrong input
# is stopped before Windows is asked anything.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/network.ps1')
$Worker = Join-Path $Vendor 'ergopti_system_proxy_worker.ps1'
$World.Manifest = "$($World.Root)/pac.json"
Write-Fixture $World.Manifest ('{"schema_version":1,"exe_sha256":"' + ('a' * 64) + '","source_fingerprint":"' + ('b' * 64) + '"}')
function Join-Path([string]$Path, [string]$ChildPath) {
	$World.Progress = $ProgressPreference
	if ($ChildPath -eq 'ergopti_network_routes.ps1') { $World.Loads++ }
	if ($ChildPath -eq 'ergopti_network_pac.json') { & $World.Before; return $World.Manifest }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}

# What a case does just before a PAC is asked.
$World.Before = { }

<#
.SYNOPSIS
Asks the worker with these changes of a good input; gives why it refused, or « completed ».
#>
function Find-Proxy([hashtable]$Change = @{}, [string]$File = 'input.json') {
	[Net1]::Asked.Clear(); $World.Loads = 0
	$Given = [ordered]@{ version = 1; auto_detect = $false; pac_url = 'http://pac.example/'; urls = @('https://a.example/'); policy_path = $PolicyFile; updater_defaults_path = $DefaultsFile; deadline_tick = 100001 }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	Write-Fixture "$($World.Folder)/input.json" ($Given | ConvertTo-Json -Depth 5)
	$ErrorActionPreference = 'Continue'; $ProgressPreference = 'Continue'; Set-StrictMode -Off
	$global:Error.Clear()
	$Receipt = & $Worker "$($World.Folder)/$File" | ConvertFrom-Json
	$Status = $Receipt.status; $World.Given = @($Receipt.results).Count
	if ($Status -ceq 'completed') { Assert-Equal $global:Error.Count 0 'errors of a run that is complete'; return $Status }
	Assert-Equal @($Status, $global:Error.Count) @('refused', 1) "the one error of a refusal: $($global:Error -join ' / ')"
	return $global:Error[0].Exception.Message
}

Test-Case 'a wrong input is refused by the rule it breaks, before anything is asked' {
	[Net1]::Clear()
	Assert-Equal @((Find-Proxy), $World.Progress) @('completed', 'SilentlyContinue') 'no progress is drawn in what the driver reads'
	Assert-Equal @($World.Loads, $World.Given) @(1, 1) 'it loads the rules of a route itself'
	$Address = 'Invalid private proxy destination.'; $Pac = 'Invalid automatic proxy configuration URL.'
	foreach ($Pair in @(@{ version = 2 }, 'Invalid private proxy input.'), @(@{ pac_url = '' }, 'No automatic proxy lookup was requested.'), @(@{ urls = @(, @(, 'http://a/')) }, $Address), @(@{ urls = @('a') }, $Address), @(@{ urls = @("http://a/`n") }, $Address), @(@{ urls = @('ftp://a/') }, $Address), @(@{ urls = @('http://u@a/') }, $Address),
		@(@{ pac_url = 'a' }, $Pac), @(@{ pac_url = "http://a/`r" }, $Pac), @(@{ pac_url = 'ftp://a/' }, $Pac), @(@{ pac_url = 'http://u@a/' }, $Pac)) {
		Assert-Equal @((Find-Proxy $Pair[0]), @([Net1]::Asked)) @($Pair[1], @()) (Format-Value $Pair[0])
	}
	foreach ($Url in 'http://pac.example/', 'https://pac.example/') { Assert-Equal (Find-Proxy @{ pac_url = $Url }) 'completed' $Url }
	Assert-Equal (Find-Proxy -File 'absent.json') "Cannot find path '$($World.Folder)/absent.json' because it does not exist." 'an input that is not there is not read as an empty one'
}

Test-Case 'a lookup without its own time is refused by that rule' {
	[Net1]::Clear()
	$File = "$($World.Folder)/d.json"
	foreach ($Value in '0', '"5"', '2147484') { Write-Fixture $File ('{"release_sources":{"proxy_resolve_timeout_sec":' + $Value + '}}'); Assert-Equal (Find-Proxy @{ updater_defaults_path = $File }) 'Canonical automatic lookup budget was refused.' $Value }
	Assert-Equal @((Find-Proxy @{ deadline_tick = 100000 }), @([Net1]::Asked)) @('Original private proxy deadline was refused.', @())
}

Test-Case 'an answer that cannot be given is refused by the rule it breaks' {
	[Net1]::Clear(); [Net1]::Pac.OwnersRetired = $false
	Assert-Equal (Find-Proxy) 'Native PAC owners have unacknowledged retirement.'
	[Net1]::Clear(); [Net1]::Pac.Proxy = 'PROXY p:1; DIRECT'
	Assert-Equal (Find-Proxy) 'Legacy automatic route representation was refused.'
	[Net1]::Clear(); $World.Turn = 0
	$World.Before = { $World.Turn++; if ($World.Turn -eq 2) { [Net1]::Pac.OwnersRetired = $false } }
	Assert-Equal @((Find-Proxy @{ urls = @('http://a/', 'http://b/') }), $World.Given) @('Native PAC owners have unacknowledged retirement.', 0) 'the answer of the first address is not given alone'
}

Complete-Test
