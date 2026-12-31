# tools/test/windows_scripts/test_managed_http_worker.ps1

# ==============================================================================
# MODULE: One Request of the Application
# DESCRIPTION:
# ergopti_managed_http_worker.ps1 run whole over scripted routes and answers: when
# it may read the secret part of a request, what follows a redirect and what does
# not, and the one receipt it prints, which never quotes what it was given.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
$Worker = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_managed_http_worker.ps1'
Write-Fixture "$($World.Root)/routes.ps1" '. $World.Rules'
Write-Fixture "$($World.Root)/transport.ps1" '. $World.Transport'
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_winhttp_transport.ps1') { return "$($World.Root)/transport.ps1" }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}
$World.Rules = {
	function Get-ErgoptiNetworkPolicy($Path) { $World.Told.Add("policy $Path"); return $World.Policy }
	function Get-ErgoptiDestination([string]$Url) { if ($Url -match '#') { throw 'refused' }; return [Uri]$Url }
	function Resolve-ErgoptiRelayEndpoint($Relay, $Policy) { "http://hop/$Relay" }
	function Resolve-ErgoptiNativeNetworkRoutes($Url, $Left, $Config, $Environment, $PolicyPath, $DefaultsPath) { $World.Told.Add("route $Url $Left [$(if ($Config) { 'given ' + (& $Config 9).name })] [$Environment] $PolicyPath $DefaultsPath"); return & $World.Select }
	function Test-ErgoptiEnvironmentBypass($Url, $Bypass, $Policy) { $World.Bypass = $Bypass; return $Url.Host -eq $Bypass }
}
$World.Transport = {
	function New-ErgoptiWinHttpAttemptEngine($Given, $Answer) {
		$World.Answer = $Answer
		$Made = [pscustomobject]@{ Given = $Given }
		$Made | Add-Member ScriptMethod GetRemainingBudget { $World.Looks++; if ($World.Looks -eq $World.ExpiresAt) { throw 'expired' }; return 55 }
		$Made | Add-Member ScriptMethod ObserveCapability { $World.Told.Add('capability'); return @{ sspi = $World.Sspi; tls_backend = 'schannel' } }
		$Made | Add-Member ScriptMethod ChildQuiesced { return $World.Quiet }
		$Made | Add-Member ScriptMethod TestFailover { param($Metrics, $Route) return [bool]$Metrics.failover }
		$Made | Add-Member ScriptMethod GetFailureReceipt { param($Metrics, $Url) return @{ backend = 'winhttp'; stage = "said of $($Metrics.stage)" } }
		$Made | Add-Member ScriptMethod InvokeRoute { param($Url, $Route, $Method, $SendBody, $SendHeaders)
			$World.Told.Add("$Method $($Url.AbsoluteUri) $($Route.Kind) $($Route.Endpoint)$(if ($SendBody) { " body:$($this.Given.body)" })$(if ($SendHeaders) { " headers:$(@($this.Given.headers | ForEach-Object { $_.name + '=' + $_.value }) -join ',')" })")
			$Next = $World.Replies[0]; $World.Replies.RemoveAt(0)
			return $Next
		}
		return $Made
	}
}
# The parent gives the secret part once the worker says it is ready.
function Start-Sleep([int]$Milliseconds) {
	$World.Naps++; $World.Nap = $Milliseconds
	if ($World.Naps -gt 50) { throw 'It waits for ever.' }
	if ($World.Naps -eq 3) { $World.Admission = [System.IO.File]::ReadAllText("$($World.Folder)/admission.json"); Write-Fixture "$($World.Folder)/transport.json" ($World.Secret | ConvertTo-Json -Depth 5) }
}
$Direct = @{ Kind = 'direct'; Endpoint = ''; Authentication = 'none' }
$Relay = @{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Authentication = 'current_user_proxy_only' }

<#
.SYNOPSIS
An answer of a server, with what a case changes of it.
#>
function New-Reply([int]$Status = 200, [string]$Location = '', [hashtable]$Change = @{}) {
	$Reply = @{ completed = $true; proxy_answered = $false; status = $Status; failover = $false; stage = 'x'; headers = @{ headers = @{} } }
	if ($Location) { $Reply.headers.headers.location = $Location }
	foreach ($Key in $Change.Keys) { $Reply[$Key] = $Change[$Key] }
	return $Reply
}

<#
.SYNOPSIS
Runs the worker for one request over these answers; gives its status and its receipt.
#>
function Send-Request([object[]]$Replies = @((New-Reply)), [hashtable]$Change = @{}, [hashtable]$Scene = @{}) {
	foreach ($Name in 'admission.json', 'admission.pending', 'transport.json', 'steps') { [System.IO.File]::Delete("$($World.Folder)/$Name") }
	$World.Told = [Collections.Generic.List[string]]::new(); $World.Replies = [Collections.Generic.List[object]]::new($Replies); $World.Looks = 0; $World.ExpiresAt = -1; $World.Naps = 0; $World.Sspi = $true; $World.Quiet = $true; $World.Bypass = $null; $World.Admission = $null
	$World.Policy = [pscustomobject]@{ selected_proxy_bypass = 'environment'; environment_bypass_precedence = @('no_proxy', 'NO_PROXY'); max_selections = 3; redirects = [pscustomobject]@{ max_hops = 2 } }
	$World.Select = { @{ Ok = $true; Routes = @($Direct); MaxRoutes = 3; MaxRedirects = 2; CleanupDebt = $false } }
	$World.Secret = @{ schema_version = 1; request_id = '12_3'; body = 'secret'; headers = @(@{ name = 'Authorization'; value = 'key' }) }
	foreach ($Key in $Scene.Keys) { $World[$Key] = $Scene[$Key] }
	$Given = [ordered]@{ schema_version = 1; budget_ms = 1; started_tick = 0; deadline_ms = 1; request_id = '12_3'; method = 'POST'; url = 'https://a.example/one'; body = ''; headers = @(); max_response_bytes = 1; max_header_bytes = 1; connect_timeout_ms = 1; revocation_best_effort = $true
		policy_path = '/policy'; defaults_path = '/defaults'; route_path = "$($World.Root)/routes.ps1"; response_path = '/response'; header_path = '/headers' }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	Write-Fixture "$($World.Folder)/input.json" ($Given | ConvertTo-Json -Depth 5)
	$Out = [System.IO.StringWriter]::new(); $Before = [System.Console]::Out; [System.Console]::SetOut($Out)
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	try { $Printed = & $Worker "$($World.Folder)/input.json" } finally { [System.Console]::SetOut($Before) }
	Assert-Equal $Printed $null 'what leaves by another way'
	$World.Text = $Out.ToString()
	return @{ code = $LASTEXITCODE; receipt = $World.Text | ConvertFrom-Json }
}
$Known = { param($Run) "$($Run.code) $($Run.receipt.ok) $($Run.receipt.status) $($Run.receipt.child_quiesced) $(if ($Run.receipt.receipt.PSObject.Properties['stage']) { $Run.receipt.receipt.stage })".TrimEnd() }
$Failed = '1 False 0 True'

Test-Case 'a request waits for its secret part, then is sent once' {
	$Run = Send-Request (New-Reply 201)
	Assert-Equal (& $Known $Run) '0 True 201 True'
	Assert-Equal @($Run.receipt.schema_version, $Run.receipt.receipt) @([long]1, [pscustomobject]@{})
	Assert-Equal @($World.Told) @('policy /policy', 'route https://a.example/one 55 [] [] /policy /defaults', 'capability', 'route https://a.example/one 55 [] [] /policy /defaults', 'route https://a.example/one 55 [] [] /policy /defaults', 'POST https://a.example/one direct  body:secret headers:Authorization=key') 'the route is chosen again after each wait'
	$Said = $World.Admission | ConvertFrom-Json
	Assert-Equal @($Said.schema_version, $Said.request_id, $Said.state, $Said.tls_backend, $Said.child_quiesced, $World.Admission[0]) @([long]1, '12_3', 'ready', 'schannel', $true, [char]'{')
	Assert-Equal ([System.IO.File]::Exists("$($World.Folder)/admission.pending")) $false
	Assert-Equal @([System.IO.File]::ReadAllBytes("$($World.Folder)/admission.json")[0], $World.Nap) @([byte]123, 10) 'its reader finds a plain text, and is asked for the rest at a short pace'
	Assert-Equal @($World.Bypass, @($Run.receipt.PSObject.Properties.Name -eq 'pac_fallback_stage')) @('', @()) 'nothing is told of a bypass or a PAC there is not'
	Assert-Equal $World.Text.Contains('secret') $false
}

Test-Case 'each step is written with its time when it is asked for' {
	[void](Send-Request @(New-Reply) @{ progress_path = "$($World.Folder)/steps" })
	$Lines = [System.IO.File]::ReadAllLines("$($World.Folder)/steps")
	Assert-Equal @($Lines | ForEach-Object { $_ -creplace ' \d\d:\d\d:\d\d\.\d{3}$', '' }) @('started', 'loaded', 'route_found', 'route_found', 'waits_for_request', 'request_read', 'route_found')
	Assert-Equal (& $Known (Send-Request @(New-Reply) @{ progress_path = '/absent/steps' })) '0 True 200 True' 'steps that cannot be written stop nothing'
	[void](Send-Request @(New-Reply) @{ progress_path = @("$($World.Folder)/steps") })
	Assert-Equal ([System.IO.File]::Exists("$($World.Folder)/steps")) $false 'a path that is no text is not followed'
	[void](Send-Request @(New-Reply) @{ progress_path = "$($World.Folder)/steps"; fixed_proxy = 'http://q:2' })
	Assert-Equal @([System.IO.File]::ReadAllLines("$($World.Folder)/steps") | ForEach-Object { ($_ -split ' ')[0] }) @('started', 'loaded', 'route_found', 'waits_for_request', 'request_read') 'a proxy that was chosen is not looked for again'
}

Test-Case 'an input that is not whole and exact is refused' {
	foreach ($Change in @{ schema_version = 2 }, @{ schema_version = '1' }, @{ budget_ms = 0 }, @{ budget_ms = 'x' }, @{ started_tick = -1 }, @{ started_tick = 'x' }, @{ deadline_ms = 0 }, @{ deadline_ms = 'x' }, @{ request_id = 'x' }, @{ request_id = 7 }, @{ method = 'PUT' }, @{ method = 'get' }, @{ body = 7 }, @{ headers = 'x' }, @{ max_response_bytes = 0 }, @{ max_response_bytes = 'x' }, @{ max_header_bytes = 0 }, @{ max_header_bytes = 'x' },
		@{ connect_timeout_ms = 0 }, @{ connect_timeout_ms = 'x' }, @{ revocation_best_effort = 1 }, @{ policy_path = '' }, @{ policy_path = 'policy' }, @{ policy_path = 7 }, @{ policy_path = @('/policy') }, @{ policy_path = '/a"b' }, @{ defaults_path = 'x' }, @{ route_path = 'x' }, @{ response_path = 'x' }, @{ header_path = "/a`n" }, @{ headers = @(@{ name = 'a b'; value = 'x' }) }, @{ headers = @(@{ name = 7; value = 'x' }) }, @{ headers = @(@{ name = 'a'; value = 7 }) }, @{ headers = @(@{ name = 'a'; value = "x`r" }) }, @{ headers = @(@{ name = 'a'; value = "$([char]0x85)" }) }) {
		$Run = Send-Request @(New-Reply) $Change
		Assert-Equal @((& $Known $Run), @($World.Told)) @("$Failed connect", @()) (Format-Value $Change)
		Assert-Equal @($Run.receipt.receipt.backend, $Run.receipt.receipt.failure_provenance) @('winhttp', 'unknown') 'nothing was seen of the network yet'
	}
	foreach ($Name in 'budget_ms', 'deadline_ms', 'max_response_bytes', 'max_header_bytes', 'connect_timeout_ms') { Assert-Equal (& $Known (Send-Request @(New-Reply) @{ $Name = [int]::MaxValue })) '0 True 200 True' "the largest $Name" }
	foreach ($Method in 'GET', 'DELETE') { Assert-Equal (& $Known (Send-Request @(New-Reply) @{ method = $Method; headers = @(@{ name = '!#$%&''*+.^_`|~9Az-'; value = 'ok' }) })) '0 True 200 True' $Method }
	Assert-Equal (& $Known (Send-Request @(New-Reply) @{ url = 'https://a.example/#x' })) "$Failed connect"
}

Test-Case 'a secret part that is not that of the request is refused' {
	$Base = @{ schema_version = 1; request_id = '12_3'; body = ''; headers = @() }
	foreach ($Change in @{ schema_version = 2 }, @{ request_id = '12_4' }, @{ body = 7 }, @{ headers = 'x' }, @{ headers = @(@{ name = 'a b'; value = 'x' }) }, @{ headers = @(@{ name = 7; value = 'x' }) }, @{ headers = @(@{ name = 'a'; value = 7 }) }, @{ headers = @(@{ name = 'a'; value = "x`n" }) }) {
		$Secret = $Base.Clone(); foreach ($Key in $Change.Keys) { $Secret[$Key] = $Change[$Key] }
		Assert-Equal @((& $Known (Send-Request @(New-Reply) @{} @{ Secret = $Secret })), @($World.Told | Where-Object { $_ -match '^POST' })) @("$Failed proxy_resolve", @()) (Format-Value $Change)
	}
}

Test-Case 'the relays are tried in order, while one cannot be reached' {
	$Two = { @{ Ok = $true; Routes = @($Relay, $Direct); MaxRoutes = 3; MaxRedirects = 2; PacFallbackStage = 'native_pac_download' } }
	$Run = Send-Request @((New-Reply 0 '' @{ completed = $false; failover = $true }), (New-Reply)) @{} @{ Select = $Two }
	Assert-Equal @((& $Known $Run), $Run.receipt.pac_fallback_stage, @($World.Told)[-2, -1]) @('0 True 200 True', 'native_pac_download', @('POST https://a.example/one proxy http://p:1/ body:secret headers:Authorization=key', 'POST https://a.example/one direct  body:secret headers:Authorization=key'))
	Assert-Equal @((& $Known (Send-Request @((New-Reply 201), (New-Reply 500)) @{} @{ Select = $Two })), $World.Replies.Count) @('0 True 201 True', 1) 'a request that was answered is not sent again by the next one'
	Assert-Equal @((& $Known (Send-Request @(New-Reply 0 '' @{ completed = $false; stage = 'tls' }) @{} @{ Select = $Two })), $World.Replies.Count) @("$Failed said of tls", 0)
	Assert-Equal (& $Known (Send-Request @((New-Reply 0 '' @{ completed = $false; failover = $true }), (New-Reply 0 '' @{ completed = $false; failover = $true; stage = 'last' })) @{} @{ Select = $Two })) "$Failed said of last"
	Assert-Equal (& $Known (Send-Request @((New-Reply 407 '' @{ proxy_answered = $true; failover = $true }), (New-Reply 407 '' @{ proxy_answered = $true; failover = $true; stage = 'proxy' })) @{} @{ Select = $Two })) "$Failed said of proxy" 'a page of the proxy is no answer'
	Assert-Equal @((& $Known (Send-Request @(New-Reply) @{} @{ Select = $Two; Sspi = $false })), $World.Admission) @("$Failed proxy_resolve", $null) 'no secret is asked for a relay it cannot sign in to'
	$Refused = (Send-Request @(New-Reply) @{} @{ Select = $Two; Sspi = $false }).receipt.receipt
	Assert-Equal @($Refused.backend, $Refused.failure_provenance) @('winhttp', 'unknown')
	Assert-Equal (& $Known (Send-Request @(New-Reply) @{} @{ Sspi = $false })) '0 True 200 True'
	foreach ($Route in @{ Kind = 'socks'; Endpoint = '' }, @{ Kind = 'proxy'; Endpoint = 'x'; Authentication = 'none' }) { Assert-Equal @((& $Known (Send-Request @(New-Reply) @{} @{ Select = { @{ Ok = $true; Routes = @($Route); MaxRoutes = 1; MaxRedirects = 0 } }.GetNewClosure() })), $World.Replies.Count) @("$Failed proxy_resolve", 1) }
}

Test-Case 'a route that is refused is told, and one that holds something never used' {
	Assert-Equal (& $Known (Send-Request @(New-Reply) @{} @{ Select = { @{ Ok = $false; Receipt = @{ stage = 'named' } } } })) "$Failed named"
	Assert-Equal (& $Known (Send-Request @(New-Reply) @{} @{ Select = { @{ Ok = $true; Routes = @($Direct); MaxRoutes = 3; CleanupDebt = $true } } })) "$Failed proxy_resolve"
	foreach ($Routes in @(), @($Direct, $Direct)) { $World.Many = $Routes; Assert-Equal (& $Known (Send-Request @(New-Reply) @{} @{ Select = { @{ Ok = $true; Routes = @($World.Many); MaxRoutes = 1; MaxRedirects = 0 } } })) "$Failed proxy_resolve" }
	Assert-Equal (& $Known (Send-Request @(New-Reply) @{} @{ Policy = [pscustomobject]@{ selected_proxy_bypass = 'none'; environment_bypass_precedence = @('no_proxy') } })) "$Failed proxy_resolve"
	Assert-Equal (& $Known (Send-Request @(New-Reply 0 '' @{ completed = $false }) @{} @{ Quiet = $false })) '1 False 0 False said of x' 'and says when its transport still runs'
}

Test-Case 'a proxy the driver chose is used, less what the user keeps from it' {
	[void](Send-Request @(New-Reply) @{ fixed_proxy = 'http://q:2' })
	Assert-Equal @($World.Told) @('policy /policy', 'capability', 'POST https://a.example/one proxy http://hop/http://q:2 body:secret headers:Authorization=key') 'and Windows is not asked'
	[void](Send-Request @(New-Reply) @{ fixed_proxy = '' })
	Assert-Equal @($World.Told)[-1] 'POST https://a.example/one direct  body:secret headers:Authorization=key'
	$env:ERGOPTI_PROXY_OVERRIDE = 'http://me:x@q:2'
	try { [void](Send-Request @(New-Reply) @{ fixed_proxy = 'override' }) } finally { $env:ERGOPTI_PROXY_OVERRIDE = $null }
	Assert-Equal (@($World.Told)[-1] -match 'http://hop/http://me:x@q:2') $true
	foreach ($Pair in @('no_proxy', 'a.example'), @('NO_PROXY', 'a.example')) {
		[System.Environment]::SetEnvironmentVariable($Pair[0], $Pair[1])
		try { [void](Send-Request @(New-Reply) @{ fixed_proxy = 'http://q:2' }) } finally { [System.Environment]::SetEnvironmentVariable($Pair[0], $null) }
		Assert-Equal @(@($World.Told)[-1], $World.Bypass) @('POST https://a.example/one direct  body:secret headers:Authorization=key', 'a.example') $Pair[0]
	}
	$env:no_proxy = 'mutated'
	try { [void](Send-Request) } finally { $env:no_proxy = $null }
	Assert-Equal $World.Bypass 'mutated' 'any name is a name'
	$env:no_proxy = 'b'; $env:NO_PROXY = 'a.example'
	try { [void](Send-Request) } finally { $env:no_proxy = $null; $env:NO_PROXY = $null }
	Assert-Equal $World.Bypass 'b' 'the first list that is written'
	[void](Send-Request @(New-Reply) @{ settings_override = @{ name = 'planned' } })
	Assert-Equal @($World.Told)[1] 'route https://a.example/one 55 [given planned] [] /policy /defaults'
}

Test-Case 'a redirect keeps the secret at home' {
	$Sent = { param($Replies, $Change = @{}) $World.Known = & $Known (Send-Request $Replies $Change); ,@($World.Told | Where-Object { $_ -cmatch '^(?:GET|POST|DELETE)' } | Select-Object -Skip 1) }
	$Same = 'https://a.example/two direct '
	foreach ($Status in 307, 308) { Assert-Equal (& $Sent @((New-Reply $Status '/two'), (New-Reply))) @("POST $Same body:secret headers:Authorization=key") "$Status" }
	foreach ($Status in 301, 302, 303) { Assert-Equal (& $Sent @((New-Reply $Status '/two'), (New-Reply))) @("GET $Same headers:Authorization=key") "$Status" }
	Assert-Equal (& $Sent @((New-Reply 301 '/two'), (New-Reply)) @{ method = 'DELETE' }) @("DELETE $Same body:secret headers:Authorization=key")
	Assert-Equal (& $Sent @((New-Reply 303 'https://b.example/'), (New-Reply))) @('GET https://b.example/ direct ') 'another server gets neither'
	Assert-Equal (& $Sent @((New-Reply 303 'https://b.example/'), (New-Reply 302 'https://a.example/two'), (New-Reply))) @('GET https://b.example/ direct ', "GET $Same") 'nor the first one once left'
	foreach ($Status in 301, 307) { Assert-Equal @((& $Sent @((New-Reply $Status 'https://b.example/'), (New-Reply))), $World.Known) @(@(), "$Failed connect") "a body for another server, $Status" }
	Assert-Equal (& $Sent @((New-Reply 307 'https://a.example:444/'), (New-Reply))) @() 'another port is another server'
	$World.Quiet = $true
	$Empty = @{ schema_version = 1; request_id = '12_3'; body = ''; headers = @(@{ name = 'Authorization'; value = 'key' }) }
	Assert-Equal @((& $Known (Send-Request @((New-Reply 302 'https://b.example/'), (New-Reply)) @{ method = 'GET' } @{ Secret = $Empty })), @($World.Told)[-1]) @('0 True 200 True', 'GET https://b.example/ direct  body:')
	Assert-Equal (& $Known (Send-Request @((New-Reply 302 'https://b.example/'), (New-Reply)) @{ method = 'GET' })) "$Failed connect" 'a body, even with GET'
}

Test-Case 'a redirect that leads nowhere good ends the request' {
	foreach ($Reply in (New-Reply 302), (New-Reply 302 'http://a.example/two'), (New-Reply 302 '/#x')) { Assert-Equal (& $Known (Send-Request @($Reply, (New-Reply)))) "$Failed connect" }
	$Bare = @{ schema_version = 1; request_id = '12_3'; body = ''; headers = @() }
	Assert-Equal @((& $Known (Send-Request @((New-Reply 302 'http://a.example/two'), (New-Reply)) @{ method = 'GET' } @{ Secret = $Bare })), $World.Replies.Count) @("$Failed connect", 1) 'a page that was protected never leads to one that is not, even with nothing to hide'
	$Short = $Bare.Clone(); $Short.body = 'x'
	Assert-Equal @((& $Known (Send-Request @((New-Reply 302 'https://b.example/'), (New-Reply)) @{ method = 'GET' } @{ Secret = $Short })), $World.Replies.Count) @("$Failed connect", 1) 'a body of one letter is a body'
	$Ended = (Send-Request @((New-Reply 302), (New-Reply))).receipt.receipt
	Assert-Equal @($Ended.backend, $Ended.failure_provenance, $Ended.tls_verification) @('winhttp', 'verified', 'enforced')
	Assert-Equal (& $Known (Send-Request @((New-Reply 307 '/2'), (New-Reply 307 '/3'), (New-Reply)))) '0 True 200 True'
	Assert-Equal (& $Known (Send-Request @((New-Reply 307 '/2'), (New-Reply 307 '/3'), (New-Reply 307 '/4'), (New-Reply)))) "$Failed connect" 'one more than allowed'
	Assert-Equal (& $Known (Send-Request @((New-Reply 307 'http://a.example/'), (New-Reply)) @{ url = 'http://a.example/one' })) '0 True 200 True' 'a page never protected may lead to another'
	foreach ($Status in 300, 304, 404, 500) { Assert-Equal (& $Known (Send-Request @(New-Reply $Status '/two'))) "0 True $Status True" }
}

Test-Case 'time that runs out ends the request at each step' {
	[void](Send-Request)
	$Looks = $World.Looks
	Assert-Equal $Looks 11 'how often the time is looked at'
	foreach ($At in 1..$Looks) { Assert-Equal (Send-Request @(New-Reply) @{} @{ ExpiresAt = $At }).receipt.ok $false "look $At" }
}

Complete-Test
