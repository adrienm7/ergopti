# tools/test/windows_scripts/test_system_proxy_worker.ps1

# ==============================================================================
# MODULE: The Automatic Proxy of Some Addresses
# DESCRIPTION:
# ergopti_system_proxy_worker.ps1 run whole over a scripted PAC: one answer for
# each address in its order, or one refusal that quotes nothing.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/network.ps1')
$Worker = Join-Path $Vendor 'ergopti_system_proxy_worker.ps1'
$World.Manifest = "$($World.Root)/pac.json"
Write-Fixture $World.Manifest ('{"schema_version":1,"exe_sha256":"' + ('a' * 64) + '","source_fingerprint":"' + ('b' * 64) + '"}')
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_network_pac.json') { return $World.Manifest }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}

<#
.SYNOPSIS
Asks the worker about these addresses; gives its status and its receipt.
#>
function Find-Proxy([hashtable]$Change = @{}) {
	[Net1]::Asked.Clear()
	$Given = [ordered]@{ version = 1; auto_detect = $false; pac_url = 'http://pac.example/'; urls = @('https://a.example/'); policy_path = $PolicyFile; updater_defaults_path = $DefaultsFile; deadline_tick = 100001 }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	Write-Fixture "$($World.Folder)/input.json" ($Given | ConvertTo-Json -Depth 5)
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	$Text = & $Worker "$($World.Folder)/input.json"
	return @{ code = $LASTEXITCODE; receipt = $Text | ConvertFrom-Json; text = $Text }
}
$Item = { param($Ok, $Kind, $Access, $Proxy, $Error1) [pscustomobject]@{ ok = $Ok; kind = $Kind; access_type = [long]$Access; proxy = $Proxy; bypass = ''; native_error = [long]$Error1; stage = 'lookup' } }

<#
.SYNOPSIS
Requires the results of a run, whatever the order of their names.
#>
function Assert-Results($Run, [object[]]$Expected) {
	Assert-Equal @($Run.code, $Run.receipt.version, $Run.receipt.status, @($Run.receipt.results).Count) @(0, [long]1, 'completed', $Expected.Count)
	for ($At = 0; $At -lt $Expected.Count; $At++) { foreach ($Property in $Expected[$At].PSObject.Properties) { Assert-Equal @($Run.receipt.results)[$At].($Property.Name) $Property.Value "$($Property.Name) of answer $At" } }
}

Test-Case 'each address has its answer, in the order it was asked' {
	[Net1]::Clear(); [Net1]::Pac.Proxy = 'PROXY Relay.example:8080'; [Net1]::Pac.NativeError = 9
	$Relay = & $Item $true 'named_proxy' 3 'relay.example:8080' 0
	Assert-Results (Find-Proxy @{ urls = @('https://a.example/', 'http://b.example/') }) @($Relay, $Relay)
	Assert-Equal @([Net1]::Asked | ForEach-Object { ($_ -split ' ')[2, 4, 5] -join ' ' }) @('https://a.example/ http://pac.example/ 100001', 'http://b.example/ http://pac.example/ 100001')
	[Net1]::Pac.Proxy = 'DIRECT'
	Assert-Results (Find-Proxy) @(& $Item $true 'no_proxy' 1 '' 0)
	[Net1]::Pac.Ok = $false
	Assert-Results (Find-Proxy) @(& $Item $false 'refused' 0 '' 9)
	[Net1]::Pac.Ok = $true; [Net1]::Pac.Kind = 'other'
	Assert-Results (Find-Proxy) @(& $Item $false 'refused' 0 '' 9)
	Assert-Results (Find-Proxy @{ urls = @(1..16 | ForEach-Object { "http://a$_/" }) }) @(1..16 | ForEach-Object { & $Item $false 'refused' 0 '' 9 })
}

Test-Case 'a network without WPAD is told apart from one that failed' {
	$Missing = { [Net1]::Clear(); [Net1]::Wpad.Ok = $false; [Net1]::Wpad.Kind = 'no_auto_proxy'; [Net1]::Wpad.NativeError = 12180 }
	& $Missing
	Assert-Results (Find-Proxy @{ pac_url = ''; auto_detect = $true }) @(& $Item $false 'no_auto_proxy' 0 '' 12180)
	[Net1]::Wpad.NativeError = 12181
	Assert-Results (Find-Proxy @{ pac_url = ''; auto_detect = $true }) @(& $Item $false 'refused' 0 '' 12181)
	& $Missing; [Net1]::Wpad.Kind = 'x'
	Assert-Results (Find-Proxy @{ pac_url = ''; auto_detect = $true }) @(& $Item $false 'refused' 0 '' 12180)
	[Net1]::Clear(); [Net1]::Pac.Ok = $false; [Net1]::Pac.Kind = 'no_auto_proxy'; [Net1]::Pac.NativeError = 12180
	Assert-Results (Find-Proxy @{ auto_detect = $true }) @(& $Item $false 'refused' 0 '' 12180)
}

<#
.SYNOPSIS
Requires a run to be refused whole, with no answer and no word of what was asked.
#>
function Assert-Whole($Run, [string]$What) {
	Assert-Equal @($Run.code, $Run.receipt.version, $Run.receipt.status, @($Run.receipt.results).Count, $Run.text.Contains('example')) @(1, [long]1, 'refused', 0, $false) $What
}

Test-Case 'an input that is not whole and exact is refused' {
	[Net1]::Clear()
	foreach ($Change in @{ version = 2 }, @{ auto_detect = 1 }, @{ pac_url = 7 }, @{ urls = 'http://a/' }, @{ urls = @() }, @{ urls = @(1..17 | ForEach-Object { 'http://a/' }) }, @{ policy_path = 7 }, @{ updater_defaults_path = 7 }, @{ deadline_tick = '100001' }, @{ pac_url = '' }, @{ urls = @('ftp://a/') }, @{ urls = @('a') }, @{ urls = @('http://u@a/') }, @{ urls = @("http://a/`n") }, @{ urls = @(7) }, @{ urls = @('http://a/', 'x') },
		@{ urls = @('http://a/', "http://a/`n") }, @{ urls = @('http://a/', 'http://u@a/') }, @{ urls = @('http://a/', 'ftp://a/') }, @{ urls = @('http://a/', 7) },
		@{ pac_url = 'file:///a' }, @{ pac_url = 'http://u@a/' }, @{ pac_url = 'a' }, @{ pac_url = "http://a/`r" }) { Assert-Whole (Find-Proxy $Change) (Format-Value $Change); Assert-Equal @([Net1]::Asked) @() }
}

Test-Case 'an answer it cannot give whole is not given' {
	[Net1]::Clear(); [Net1]::Pac.Proxy = 'PROXY relay.example:1; DIRECT'
	Assert-Whole (Find-Proxy) 'a list of two relays'
	[Net1]::Clear(); [Net1]::Pac.OwnersRetired = $false
	Assert-Whole (Find-Proxy) 'a lookup that still holds something'
	[Net1]::Clear(); [Net1]::During = [Action] { [Net1]::Pac.OwnersRetired = [Net1]::Asked.Count -lt 2 }
	Assert-Whole (Find-Proxy @{ urls = @('http://a.example/', 'http://b.example/') }) 'nor what it had found before'
}

Test-Case 'the time of a lookup is the one that is shared' {
	[Net1]::Clear()
	$Limit = (Get-Content $DefaultsFile -Raw | ConvertFrom-Json).release_sources.proxy_resolve_timeout_sec * 1000
	foreach ($Tick in 100000, 99999, (100001 + $Limit)) { Assert-Whole (Find-Proxy @{ deadline_tick = $Tick }) "a deadline at $Tick" }
	Assert-Equal (Find-Proxy @{ deadline_tick = 100000 + $Limit }).code 0
	foreach ($Value in '0', '"5"', '5.5', '2147484') { Write-Fixture "$($World.Folder)/d.json" ('{"release_sources":{"proxy_resolve_timeout_sec":' + $Value + '}}'); Assert-Whole (Find-Proxy @{ updater_defaults_path = "$($World.Folder)/d.json" }) "a lookup of $Value" }
	foreach ($Value in 1, 2147483) { Write-Fixture "$($World.Folder)/d.json" ('{"release_sources":{"proxy_resolve_timeout_sec":' + $Value + '}}'); Assert-Equal (Find-Proxy @{ updater_defaults_path = "$($World.Folder)/d.json" }).code 0 "a lookup of $Value" }
}

Test-Case 'the worker brings its own rules' {
	[Net1]::Clear()
	foreach ($Name in 'Get-ErgoptiNetworkPolicy', 'Resolve-ErgoptiFullUrlPac', 'ConvertFrom-ErgoptiPacRoutes') { Remove-Item "Function:$Name" }
	Assert-Equal (Find-Proxy).code 0
}

Complete-Test
