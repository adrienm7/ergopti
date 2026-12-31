# tools/test/windows_scripts/test_network_route_plan.ps1

# ==============================================================================
# MODULE: One Relay for a Whole Download
# DESCRIPTION:
# What ergopti_route_plan.ps1 decides for a program that can only be given one
# relay: the plan of some addresses, where a redirect goes, and the environment of
# the Ollama server, whose lookups and probes a case plans.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
$Module = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_route_plan.ps1'
. $Module
$Empty = @{ Ok = $false; Reason = 'route-plan-empty' }
$Invalid = @{ Ok = $false; Reason = 'route-plan-invalid' }
$Conflict = @{ Ok = $false; Reason = 'route-plan-conflict' }
$Text = { param($Value) [System.Text.StringBuilder]::new([string]$Value) }

<#
.SYNOPSIS
Plans « address route » lines, each address a host name.
#>
function New-Plan([string[]]$Lines) {
	return New-ErgoptiRoutePlan @($Lines | ForEach-Object { $Name, $Route = $_.Split(' ', 2); @{ origin = "https://$Name"; route = $Route } })
}
$Settled = { param($Proxy, $NoProxy, $Hosts) $Table = [Collections.Generic.Dictionary[string, string]]::new(); foreach ($Key in $Hosts.Keys) { $Table[$Key] = $Hosts[$Key] }; @{ Ok = $true; Proxy = $Proxy; NoProxy = $NoProxy; Hosts = $Table } }

Test-Case 'one relay serves all, less the addresses that need none' {
	Assert-Equal (New-Plan 'a.example direct', 'b.example direct') (& $Settled 'direct' '' ([ordered]@{ 'a.example' = 'direct'; 'b.example' = 'direct' }))
	Assert-Equal (New-Plan 'a.example direct', 'A.Example. direct', 'b.example http://p:1', 'c.example direct', 'd.example http://p:1') (
		& $Settled 'http://p:1' 'a.example,c.example' ([ordered]@{ 'a.example' = 'direct'; 'b.example' = 'http://p:1'; 'c.example' = 'direct'; 'd.example' = 'http://p:1' }))
	Assert-Equal (New-Plan 'a.example http://p:1', 'b.example http://q:1') $Conflict 'two relays'
	Assert-Equal (New-Plan 'a.example http://p:1', 'a.example direct') $Conflict 'two ways to one address'
	foreach ($None in $null, @()) { Assert-Equal (New-ErgoptiRoutePlan $None) $Empty }
}

Test-Case 'an entry is an address and its route, as a table or as an object' {
	Assert-Equal (New-ErgoptiRoutePlan ([pscustomobject]@{ origin = 'https://a.example'; route = 'direct' })).Hosts['a.example'] 'direct'
	foreach ($Entry in $null, 7, @{ origin = 'https://a.example' }, @{ route = 'direct' }, [pscustomobject]@{ origin = 'https://a.example' }, [pscustomobject]@{ route = 'direct' }) {
		Assert-Equal (New-ErgoptiRoutePlan @($Entry, @{ origin = 'https://b.example'; route = 'direct' })) $Invalid (Format-Value $Entry)
	}
}

Test-Case 'only a plain https address can be planned' {
	$Label = 'a' * 63
	$Longest = "$Label.$Label.$Label.$('a' * 61)"
	Assert-Equal @($Longest.Length, (New-Plan "$Longest direct").Hosts.ContainsKey($Longest)) @(253, $true)
	foreach ($Origin in '.', "a$Longest", 'a..b', 'a_b', 'a/b', 'a:1', 'u@a') { Assert-Equal (New-Plan "$Origin direct") $Invalid $Origin }
	foreach ($Origin in 'http://a.example', 7, (& $Text 'https://a.example')) { Assert-Equal (New-ErgoptiRoutePlan @(@{ origin = $Origin; route = 'direct' })) $Invalid "$Origin" }
}

Test-Case 'only a relay an environment can name is planned' {
	foreach ($Route in 'direct', 'http://p:1', 'https://p:65535', 'socks5://10.0.0.2:1080', 'socks5h://p_q.corp-x:80', 'http://[fd00::1]:3128', 'http://me:p%40s@p:1') { Assert-Equal (Test-ErgoptiRoutePlanRoute $Route) $true $Route }
	foreach ($Route in 'p:1', 'Http://p:1', 'socks4://p:1', 'http://p', 'http://p/x:1', 'http://p:0', 'http://p:65536', 'http://p:000080', 'http://p:99999999999', 'http://[p]:1', 'http://p$q:1', 'http://@p:1', "http://it's@p:1", 'http://a@b@p:1', 'Direct', '') { Assert-Equal (Test-ErgoptiRoutePlanRoute $Route) $false $Route }
	foreach ($Route in $null, 7, (& $Text 'direct'), (& $Text 'http://p:1')) { Assert-Equal (Test-ErgoptiRoutePlanRoute $Route) $false "$Route" }
}

Test-Case 'a redirect goes the way its own address was planned' {
	$Plan = New-Plan 'a.example http://p:1', 'b.example direct'
	foreach ($Url in 'https://a.example/x?y#z', 'https://me:x@A.example:8443/', 'https://a.example.') { Assert-Equal (Resolve-ErgoptiRoutePlanRedirect $Plan $Url) @{ Ok = $true; Route = 'proxy' } $Url }
	Assert-Equal (Resolve-ErgoptiRoutePlanRedirect $Plan 'https://b.example') @{ Ok = $true; Route = 'direct' }
	Assert-Equal (Resolve-ErgoptiRoutePlanRedirect $Plan 'https://c.example/') @{ Ok = $false; Reason = 'route-plan-unplanned-host' }
	foreach ($Url in 'http://a.example/', 'https:///x', 'https://me@/x', 'https://a..b/', 'https://a.example/ x', "https://a.example/`n", 'https://a.example\x', $null, (& $Text 'https://a.example/')) { Assert-Equal (Resolve-ErgoptiRoutePlanRedirect $Plan $Url) $Invalid "$Url" }
}

$Pac = { param($Endpoint) @{ Kind = $(if ($Endpoint -eq 'direct') { 'direct' } else { 'proxy' }); Endpoint = $(if ($Endpoint -eq 'direct') { '' } else { $Endpoint }); Source = 'pac' } }

<#
.SYNOPSIS
The environment of the server for these routes of each address; the relays that were tried are in $World.Tried.
#>
function Get-Owned([hashtable]$Routes, [string[]]$Alive = @(), $NoProxy = $null) {
	$World.Ways = $Routes; $World.Alive = $Alive; $World.NoProxy = $NoProxy; $World.Tried = [Collections.Generic.List[string]]::new()
	return Get-ErgoptiOwnedProxyEnvironment -Origins @($Routes.Keys | Sort-Object | ForEach-Object { "https://$_" }) `
		-Resolve { param($Origin) $Way = $World.Ways[$Origin.Substring(8)]; if ($Way -is [array]) { @{ Ok = $true; Routes = $Way } } else { $Way } } `
		-ReadEnvironment { param($Name) if ($Name -cne 'NO_PROXY') { throw "It read $Name." }; $World.NoProxy } `
		-Probe { param($Relay) $World.Tried.Add($Relay); $World.Alive -ccontains $Relay }
}
$Given = { param($Mode, $Proxy, $Environment) @{ Ok = $true; Mode = $Mode; Proxy = $Proxy; Environment = $Environment } }

Test-Case 'the server is given one relay, and what it reaches without' {
	Assert-Equal (Get-Owned @{ a = @(& $Pac 'direct') }) (& $Given 'direct' '' ([ordered]@{}))
	Assert-Equal (Get-Owned @{ a = @(& $Pac 'http://p:1/') }) (& $Given 'relay' 'http://p:1' ([ordered]@{ HTTPS_PROXY = 'http://p:1' }))
	foreach ($Pair in @($null, 'b'), @('', 'b'), @(7, 'b'), @('mine', 'mine,b')) {
		Assert-Equal (Get-Owned @{ a = @(& $Pac 'http://p:1/'); b = @(& $Pac 'direct') } @() $Pair[0]) (& $Given 'relay' 'http://p:1' ([ordered]@{ HTTPS_PROXY = 'http://p:1'; NO_PROXY = $Pair[1] })) "with $($Pair[0])"
	}
	Assert-Equal @($World.Tried) @() 'the only route is not tried first'
	Assert-Equal (Get-Owned @{ a = @(& $Pac 'http://p:1/'); b = @(& $Pac 'http://q:1/') }) $Conflict
	Assert-Equal (Get-Owned @{ a = @(@{ Kind = 'proxy'; Endpoint = 'http://127.0.0.1:4/'; Relay = 'socks5://me:x@p:1'; Source = 'override' }) }).Proxy 'socks5://me:x@p:1' 'the relay itself, not the door of this process'
	Assert-Equal (Get-Owned @{ a = @([pscustomobject]@{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Source = 'pac' }) }).Proxy 'http://p:1'
}

Test-Case 'the choice of the user stands, whatever the server would inherit' {
	Assert-Equal (Get-Owned @{ a = @(@{ Kind = 'direct'; Endpoint = ''; Source = 'override' }) }) (& $Given 'direct' '' ([ordered]@{ NO_PROXY = '*' }))
	foreach ($Source in 'environment', 'environment_bypass') {
		Assert-Equal (Get-Owned @{ a = @(@{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Source = $Source }, (& $Pac 'direct')) }) (& $Given 'inherit' '' ([ordered]@{})) $Source
		Assert-Equal @($World.Tried) @() 'a relay the user exported is not tried'
	}
	Assert-Equal (Get-Owned @{ a = @(@{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Source = 'override' }, (& $Pac 'direct')) }).Proxy 'http://p:1'
	Assert-Equal @($World.Tried) @()
}

Test-Case 'the list of a PAC is walked until one relay answers' {
	$Walk = { param([string[]]$List, [string[]]$Alive) $Answer = Get-Owned @{ a = @($List | ForEach-Object { & $Pac $_ }) } $Alive; "$($Answer.Mode) $($Answer.Proxy) after $($World.Tried -join ' ')" }
	Assert-Equal (& $Walk 'http://p:1/', 'http://q:1/' 'http://p:1/') 'relay http://p:1 after http://p:1/'
	Assert-Equal (& $Walk 'http://p:1/', 'http://q:1/', 'http://r:1/' 'http://p:1/', 'http://q:1/') 'relay http://p:1 after http://p:1/' 'the first one that answers'
	Assert-Equal (& $Walk 'http://p:1/', 'http://q:1/', 'direct' 'http://q:1/') 'relay http://q:1 after http://p:1/ http://q:1/'
	Assert-Equal (& $Walk 'http://p:1/', 'http://q:1/') 'relay http://q:1 after http://p:1/' 'nothing follows the last one, which is not tried'
	Assert-Equal (& $Walk 'http://p:1/', 'direct') 'direct  after http://p:1/'
	Assert-Equal (& $Walk 'direct', 'http://p:1/', 'http://q:1/' 'http://p:1/') 'direct  after '
}

Test-Case 'without a sure route the server is given none' {
	$Lookup = @{ Ok = $false; Reason = 'route-lookup-refused' }
	foreach ($Way in $null, @{ Ok = $false; Routes = @(& $Pac 'direct') }, @{ Ok = $true; Routes = @() }) { Assert-Equal (Get-Owned @{ a = $Way }) $Lookup (Format-Value $Way) }
	foreach ($Route in @{ Kind = 'socks'; Endpoint = 'http://p:1/'; Source = 'pac' }, @{ Kind = 'proxy'; Endpoint = 7; Source = 'pac' }) { Assert-Equal (Get-Owned @{ a = @($Route) }) $Invalid (Format-Value $Route) }
	Assert-Equal @((Get-Owned @{ a = @(@{ Kind = 'proxy'; Endpoint = 7; Source = 'pac' }, (& $Pac 'direct')) }), @($World.Tried)) @($Invalid, @()) 'a relay that is no address is not skipped'
	Assert-Refused { Get-ErgoptiOwnedProxyEnvironment -Origins @() -Resolve { } -ReadEnvironment { } -Probe { } } "Cannot bind argument to parameter 'Origins' because it is an empty array."
}

Test-Case 'a lookup without its fields stops, and is not read as empty' {
	$Said = & { Set-StrictMode -Off; . $Module; try { [void](Get-Owned @{ a = [pscustomobject]@{ Routes = @() } }) } catch { $_.Exception.Message } }
	Assert-Equal $Said "The property 'Ok' cannot be found on this object. Verify that the property exists."
	Assert-Equal (& { . $Module; @('one')[3] }) $null 'what is loaded beside it may look past the end of a list'
}

Complete-Test
