# tools/test/windows_scripts/test_managed_http_refusals.ps1

# ==============================================================================
# MODULE: Why One Request of the Application Is Refused
# DESCRIPTION:
# ergopti_managed_http_worker.ps1 run whole, for what its answer alone does not
# show: the rule that refused a request, the whole receipt at each step, the exact
# route its transport is handed, and the redirects between three servers. The rule
# is read from the errors of PowerShell: the worker itself never prints it.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
# A variable can be written with nothing in it, which this system cannot set by itself.
Add-Doubles 'public static class Environment { public static System.Collections.Generic.Dictionary<string, string> Table = new(); public static string GetEnvironmentVariable(string name) { return Table.TryGetValue(name, out var found) ? found : null; } }'
$Variables = ('Environment' -as [type])::Table
$Worker = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_managed_http_worker.ps1'
Write-Fixture "$($World.Root)/routes.ps1" '. $World.Rules'
Write-Fixture "$($World.Root)/transport.ps1" '. $World.Transport'
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_winhttp_transport.ps1') { return "$($World.Root)/transport.ps1" }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}
$World.Rules = {
	function Get-ErgoptiNetworkPolicy { return $World.Policy }
	function Get-ErgoptiDestination([string]$Url) { return [Uri]$Url }
	function Resolve-ErgoptiNativeNetworkRoutes($Url, $Left, $Reader) { $World.Reader = $Reader; return $World.Selection.Clone() }
	function Test-ErgoptiEnvironmentBypass($Url, $Bypass) { $World.Bypass = $Bypass; return $Url.Host -eq $Bypass }
}
$World.Transport = {
	function New-ErgoptiWinHttpAttemptEngine($Given, $Answer) {
		$World.Answer = $Answer
		$World.Whole = @([int]::MinValue, ([long][int]::MinValue - 1) | ForEach-Object { Test-ErgoptiManagedInt32 $_ })
		$Made = [pscustomobject]@{ Given = $Given }
		$Made | Add-Member ScriptMethod GetRemainingBudget { return 55 }
		$Made | Add-Member ScriptMethod ObserveCapability { return @{ sspi = $World.Sspi; tls_backend = 'schannel' } }
		$Made | Add-Member ScriptMethod ChildQuiesced { return $true }
		$Made | Add-Member ScriptMethod TestFailover { return $World.Failover }
		$Made | Add-Member ScriptMethod GetFailureReceipt { return @{ stage = 'told' } }
		$Made | Add-Member ScriptMethod InvokeRoute { param($Url, $Route, $Method, $SendBody, $SendHeaders)
			$World.Sent.Add("$Method $($Url.AbsoluteUri)$(if ($SendBody) { " body:$($this.Given.body)" })$(if ($SendHeaders) { ' headers' })")
			$World.Route = $Route; $World.Before = $World.Answer.receipt
			$Next = $World.Replies[0]; $World.Replies.RemoveAt(0)
			return $Next
		}
		return $Made
	}
}
function Start-Sleep([int]$Milliseconds) { $World.Slept = $Milliseconds; Write-Fixture "$($World.Folder)/transport.json" ($World.Secret | ConvertTo-Json -Depth 5) }
$Direct = @{ Kind = 'direct'; Endpoint = ''; Authentication = 'none' }
$Relay = @{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Authentication = 'current_user_proxy_only' }
$Good = @{ completed = $true; proxy_answered = $false; status = 200 }
$Lost = @{ completed = $false; proxy_answered = $false; status = 0 }
$To = { param([int]$Status, [string]$Url) @{ completed = $true; proxy_answered = $false; status = $Status; headers = @{ headers = @{ location = $Url } } } }

<#
.SYNOPSIS
Runs the worker for one request; gives the rule that refused it, or its status. Its answer is in $World.Said.
#>
function Send-Request([hashtable]$Change = @{}, [hashtable]$Scene = @{}) {
	foreach ($Name in 'admission.json', 'transport.json') { [System.IO.File]::Delete("$($World.Folder)/$Name") }
	$World.Sent = [Collections.Generic.List[string]]::new(); $World.Route = $null; $World.Reader = 'not asked'; $World.Sspi = $true; $World.Failover = $false; $World.Slept = $null
	$World.Policy = @{ selected_proxy_bypass = 'environment'; environment_bypass_precedence = @('no_proxy'); max_selections = 3; redirects = @{ max_hops = 2 } }
	$World.Selection = @{ Ok = $true; Routes = @($Direct); MaxRoutes = 3; MaxRedirects = 2; CleanupDebt = $false }
	$World.Secret = @{ schema_version = 1; request_id = '12_3'; body = 'secret'; headers = @(@{ name = 'Authorization'; value = 'key' }) }
	$World.Replies = @($Good)
	foreach ($Key in $Scene.Keys) { $World[$Key] = $Scene[$Key] }
	$World.Replies = [Collections.Generic.List[object]]::new([object[]]$World.Replies)
	$Given = [ordered]@{ schema_version = 1; budget_ms = 1; started_tick = 0; deadline_ms = 1; request_id = '12_3'; method = 'POST'; url = 'https://a.example/one'; body = ''; headers = @(); max_response_bytes = 1; max_header_bytes = 1; connect_timeout_ms = 1; revocation_best_effort = $true
		policy_path = '/policy'; defaults_path = '/defaults'; route_path = "$($World.Root)/routes.ps1"; response_path = '/response'; header_path = '/headers' }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	Write-Fixture "$($World.Folder)/input.json" ($Given | ConvertTo-Json -Depth 5)
	$Out = [System.IO.StringWriter]::new(); $Before = [System.Console]::Out; [System.Console]::SetOut($Out)
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	$global:Error.Clear()
	try { & $Worker "$($World.Folder)/input.json" } finally { [System.Console]::SetOut($Before) }
	$World.Said = $Out.ToString() | ConvertFrom-Json -AsHashtable
	if ($global:Error.Count -eq 0) { return "$LASTEXITCODE $($World.Said.status)" }
	return $global:Error[0].Exception.Message
}

Test-Case 'the input is refused by the rule it breaks' {
	$Input0 = 'The private managed HTTP input was refused.'
	Assert-Equal (Send-Request @{ method = 'PUT' }) $Input0
	Assert-Equal $World.Said @{ schema_version = [long]1; ok = $false; status = [long]0; child_quiesced = $true; receipt = @{ backend = 'winhttp'; stage = 'connect'; failure_provenance = 'unknown' } } 'the whole answer'
	foreach ($Path in '', 'policy', @(, '/policy')) { Assert-Equal (Send-Request @{ policy_path = $Path }) 'A required explicit private path was refused.' "$Path" }
	Assert-Equal (Send-Request @{ headers = @(@{ name = 'a b'; value = 'x' }) }) 'A private request header was refused.'
	foreach ($Name in 'budget_ms', 'deadline_ms', 'max_response_bytes', 'max_header_bytes', 'connect_timeout_ms') {
		Assert-Equal (Send-Request @{ $Name = [int]::MaxValue }) '0 200' "$Name at the most Windows can hold"
		Assert-Equal (Send-Request @{ $Name = [int]::MaxValue + 1 }) $Input0 "$Name past it"
	}
}

Test-Case 'a whole number is one Windows can hold, the least one too' {
	Assert-Equal @((Send-Request), $World.Whole) @('0 200', @($true, $false))
}

Test-Case 'the steps go to a file that is named, never elsewhere' {
	$Before = [System.Environment]::CurrentDirectory
	[void][System.IO.Directory]::CreateDirectory("$($World.Folder)/here"); [System.Environment]::CurrentDirectory = "$($World.Folder)/here"
	try { foreach ($Path in 7, $null) { Assert-Equal (Send-Request @{ progress_path = $Path }) '0 200' } } finally { [System.Environment]::CurrentDirectory = $Before }
	Assert-Equal @([System.IO.Directory]::GetFileSystemEntries("$($World.Folder)/here")) @()
}

Test-Case 'a proxy the driver chose is not looked for again' {
	Assert-Equal (Send-Request @{ fixed_proxy = ''; progress_path = "$($World.Folder)/steps" }) '0 200'
	Assert-Equal @([System.IO.File]::ReadAllLines("$($World.Folder)/steps") | ForEach-Object { $_.Split(' ')[0] }) @('started', 'loaded', 'route_found', 'waits_for_request', 'request_read')
}

Test-Case 'the route is refused by the rule it breaks' {
	foreach ($Case in @(@{ CleanupDebt = $true }, 'Native route callbacks have unacknowledged retirement.'), @(@{ Ok = $false; Receipt = @{ stage = 'named' } }, 'Native full-URL routing was refused.'), @(@{ Routes = @() }, 'Native route count was refused.'), @(@{ MaxRoutes = 0 }, 'Native route count was refused.'),
		@(@{ Routes = @(@{ Kind = 'socks' }) }, 'A native route kind was refused.'), @(@{ Routes = @(@{ Kind = 'proxy'; Authentication = 'none' }) }, 'Integrated native proxy admission was refused.')) {
		$Selection = @{ Ok = $true; Routes = @($Direct); MaxRoutes = 3; MaxRedirects = 2; CleanupDebt = $false }
		foreach ($Key in $Case[0].Keys) { $Selection[$Key] = $Case[0][$Key] }
		Assert-Equal @((Send-Request @{} @{ Selection = $Selection }), @($World.Sent)) @($Case[1], @())
	}
	Assert-Equal $World.Said.receipt @{ backend = 'winhttp'; stage = 'proxy_resolve'; failure_provenance = 'unknown' }
	Assert-Equal (Send-Request @{} @{ Policy = @{ selected_proxy_bypass = 'none'; environment_bypass_precedence = @() } }) 'Canonical selected-proxy bypass policy was refused.'
	Assert-Equal (Send-Request @{} @{ Selection = @{ Ok = $true; Routes = @($Relay); MaxRoutes = 3; MaxRedirects = 2 }; Sspi = $false }) 'Missing integrated proxy authentication refuses before secret staging.'
	Assert-Equal $World.Slept $null 'and the secret part is not waited for'
}

Test-Case 'the transport is handed the exact route' {
	Assert-Equal (Send-Request @{ fixed_proxy = '' }) '0 200'
	Assert-Equal $World.Route $Direct
	Assert-Equal $World.Before @{ backend = 'winhttp'; stage = 'connect'; failure_provenance = 'verified'; tls_verification = 'enforced' } 'what an end there would tell'
	Assert-Equal $World.Said @{ schema_version = [long]1; ok = $true; status = [long]200; child_quiesced = $true; receipt = @{} } 'no word of a fallback that did not happen'
	Assert-Equal $World.Slept 10
	$Variables['no_proxy'] = 'a.example'
	[void](Send-Request @{} @{ Selection = @{ Ok = $true; Routes = @($Relay, $Relay); MaxRoutes = 3; MaxRedirects = 2 } })
	$Variables.Clear()
	Assert-Equal $World.Route @{ Kind = 'direct'; Endpoint = ''; Authentication = 'none'; Source = 'environment_bypass' }
	[void](Send-Request)
	Assert-Equal $World.Bypass '' 'nothing is kept from the proxy unless it is written'
	Assert-Equal $World.Reader $null 'Windows reads its own settings when no others are given'
	Assert-Equal ([System.IO.File]::ReadAllBytes("$($World.Folder)/admission.json")[0]) ([byte][char]'{') 'no mark before the word the driver waits for'
	$Variables['no_proxy'] = ''; $Variables['NO_PROXY'] = 'b.example'
	[void](Send-Request @{} @{ Policy = @{ selected_proxy_bypass = 'environment'; environment_bypass_precedence = @('no_proxy', 'NO_PROXY') } })
	$Variables.Clear()
	Assert-Equal $World.Bypass 'b.example' 'a list with nothing in it is no list'
}

Test-Case 'the secret part is refused by the rule it breaks' {
	foreach ($Case in @(@{ schema_version = 2 }, 'The exact admitted transport input was refused.'), @(@{ headers = @(@{ name = 'a b'; value = 'x' }) }, 'An admitted private request header was refused.')) {
		$Secret = @{ schema_version = 1; request_id = '12_3'; body = ''; headers = @() }
		foreach ($Key in $Case[0].Keys) { $Secret[$Key] = $Case[0][$Key] }
		Assert-Equal @((Send-Request @{} @{ Secret = $Secret }), @($World.Sent)) @($Case[1], @())
	}
}

Test-Case 'an attempt is refused by the rule it breaks' {
	Assert-Equal (Send-Request @{} @{ Replies = @($Lost) }) 'Native transport refused this request.'
	Assert-Equal (Send-Request @{} @{ Replies = @($Lost); Failover = $true }) 'Every admitted route was refused.'
	Assert-Equal @((Send-Request @{} @{ Selection = @{ Ok = $true; Routes = @($Relay, $Direct); MaxRoutes = 3; MaxRedirects = 2 } }), $World.Sent.Count) @('0 200', 1) 'a request that was answered is not sent again by the next route'
	foreach ($Case in @(@{ completed = $true; proxy_answered = $false; status = 302; headers = @{ headers = @{} } }, 'Native redirect admission was refused.'), @((& $To 302 'http://a.example/'), 'A TLS downgrade redirect was refused.'), @((& $To 302 'https://b.example/'), 'A cross-origin payload redirect was refused.')) {
		Assert-Equal @((Send-Request @{} @{ Replies = @($Case[0], $Good) }), $World.Sent.Count) @($Case[1], 1)
	}
}

Test-Case 'a payload stays with the server it was written for' {
	$One = @{ schema_version = 1; request_id = '12_3'; body = 'x'; headers = @() }
	Assert-Equal @((Send-Request @{ method = 'GET' } @{ Secret = $One; Replies = @((& $To 302 'https://b.example/'), $Good) }), $World.Sent.Count) @('A cross-origin payload redirect was refused.', 1) 'one character is a payload'
	Assert-Equal (Send-Request @{} @{ Replies = @((& $To 303 'https://b.example/'), (& $To 302 'https://c.example/'), $Good) }) '0 200'
	Assert-Equal @($World.Sent) @('POST https://a.example/one body:secret headers', 'GET https://b.example/', 'GET https://c.example/') 'once it is left behind, a redirect is free'
	$None = @{ schema_version = 1; request_id = '12_3'; body = ''; headers = @() }
	Assert-Equal @((Send-Request @{ method = 'GET'; url = 'http://a.example/' } @{ Secret = $None; Replies = @((& $To 301 'https://a.example/'), $Good) }), @($World.Sent)[1]) @('0 200', 'GET https://a.example/ body:') 'to a protected page of the same name'
}

Complete-Test
