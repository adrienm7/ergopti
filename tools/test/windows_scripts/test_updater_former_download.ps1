# tools/test/windows_scripts/test_updater_former_download.ps1

# ==============================================================================
# MODULE: A Download the .NET Way
# DESCRIPTION:
# Invoke-ErgoptiUpdaterDownload, which the staging worker takes when it is given
# no size. The driver always gives one; the end-to-end test of the proxy choice
# (test-windows-proxy-override-e2e.cjs) and the fixtures of the driver do not.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/former_download.ps1')
. (Join-Path $PSScriptRoot 'lib/sharing.ps1')
. (Join-Path $PSScriptRoot 'lib/download.ps1')
$Direct = @{ Kind = 'direct'; Endpoint = '' }
$Relay = @{ Kind = 'proxy'; Endpoint = 'http://relay.example:8080/'; Authentication = 'current_user_proxy_only' }
$First = 'https://release.example/app'

<#
.SYNOPSIS
A whole answer of the choice of a route, with what a case changes of it.
#>
function New-Selection([hashtable]$Change = @{}) {
	$Selection = @{ Ok = $true; Routes = @($Direct); MaxRoutes = 3; MaxRedirects = 2 }
	foreach ($Key in $Change.Keys) { $Selection[$Key] = $Change[$Key] }
	return $Selection
}

<#
.SYNOPSIS
An answer of the web that sends elsewhere, or that only has this status.
#>
function New-Reply([int]$Status, [string]$Location = '') {
	$Reply = [WebReply]::new(); $Reply.StatusCode = $Status
	if ($Location) { $Reply.Headers['Location'] = $Location }
	return $Reply
}

<#
.SYNOPSIS
Downloads over these answers; gives what is returned or refused, the state and the file.
#>
function Get-File([object[]]$Replies = @([WebReply]::new()), $Selection = (New-Selection), [int]$Timeout = 5000, [int]$Deadline = 60000, [string]$Fault = '', [string]$From = $First, [long]$Started = 1000, [scriptblock]$Before = { }) {
	[Web]::Clear(); [Shared]::Clear(); [Native]::Clear(); [Native]::Step = 1; [Web]::Fault = $Fault
	foreach ($Reply in $Replies) { [Web]::Replies.Enqueue($Reply) }
	$World.Selections = $Selection; $World.Routed = @(); $World.File = "$($World.Folder)/new/app.exe"
	if ([System.IO.Directory]::Exists("$($World.Folder)/new")) { [System.IO.Directory]::Delete("$($World.Folder)/new", $true) }
	& $Before
	$State = @{ Stage = 'start'; Reason = 'download'; Receipt = @{}; CleanupDebt = @() }
	$Request = [WebAsked]::Create($From); $Request.Given = $true
	$Said = ''; $Size = $null
	$Resolver = { param($Url, $Left) $World.Routed += "$Url $Left"; if ($World.Selections -is [scriptblock]) { & $World.Selections } else { $World.Selections } }
	try { $Size = Invoke-ErgoptiUpdaterDownload $Request $World.File $Timeout $State $Resolver $Deadline $Started } catch { $Said = (Get-ErgoptiUpdaterNativeException $_.Exception).Message }
	Assert-Equal ([Shared]::Open.Count) 0 'the file stays open'
	return @{ size = $Size; said = $Said; state = $State; stage = $State.Stage; receipt = $State.Receipt; told = @([Web]::Told); text = $(if ([System.IO.File]::Exists($World.File)) { [System.IO.File]::ReadAllText($World.File) }) }
}
$Debts = { param($Run) , @($Run.state.CleanupDebt | ForEach-Object { "$($_.resource) $($_.receipt.stage)" }) }
$Failing = { param($Status, $Response = $null) [System.Net.WebException]::new('no way', $null, $Status, $Response) }

Test-Case 'a file is written whole to the disk, in the place of an earlier one' {
	$Run = Get-File -Before { Write-Fixture $World.File 'an older and longer one' }
	Assert-Equal @($Run.said, $Run.size, $Run.text, $Run.receipt) @('', 7, 'new app', @{})
	Assert-Equal $Run.told @("ask $First", 'read 0 65536 5000', 'read 0 65536 5000', 'read 0 65536 5000', 'body closed', 'answer closed') 'each is let go once'
	Assert-Equal @([Shared]::Told) @('on disk app.exe 7')
	Assert-Equal @($World.Routed) @("$First 59998")
	Assert-Equal @((Get-File).said, (Get-File).text) @('', 'new app') 'its folder is made'
	$Reply = [WebReply]::new(); $Reply.ContentLength = -1
	Assert-Equal (Get-File @($Reply)).size ([long]-1) 'a length that was not given'
}

Test-Case 'the request is a plain one, that shares nothing' {
	$env:ERGOPTI_USER_AGENT = 'Some-Updater/2.1'
	try { [void](Get-File) } finally { $env:ERGOPTI_USER_AGENT = $null }
	$Asked = [Web]::Asked[0]
	Assert-Equal @($Asked.Given, $Asked.Method, $Asked.UserAgent, $Asked.AllowAutoRedirect, $Asked.UseDefaultCredentials, $Asked.Credentials, $Asked.PreAuthenticate, $Asked.KeepAlive, $Asked.Pipelined, $Asked.Proxy, $Asked.Timeout, $Asked.ReadWriteTimeout) @($true, 'GET', 'Some-Updater/2.1', $false, $false, $null, $false, $false, $false, $null, 5000, 5000)
	Assert-Equal ($Asked.ConnectionGroupName -cmatch '^[A-Z][a-zA-Z]+Updater\.[0-9a-f]{32}$') $true $Asked.ConnectionGroupName
	[void](Get-File -Timeout 60000 -Deadline 100)
	Assert-Equal @([Web]::Asked[0].Timeout, [Web]::Asked[0].ReadWriteTimeout, [Web]::Told[1]) @(97, 97, 'read 0 65536 95') 'never longer than what is left'
	[void](Get-File -Selection (New-Selection @{ Routes = @($Relay) }))
	$Proxy = [Web]::Asked[0].Proxy
	Assert-Equal @([string]$Proxy.Address, $Proxy.BypassProxyOnLocal) @('http://relay.example:8080/', $false)
	foreach ($Pair in @('Negotiate', $true), @('NTLM', $false), @('Basic', $false)) { Assert-Equal ($null -ne $Proxy.Credentials.GetCredential([Uri]'http://relay.example:8080/', $Pair[0])) $Pair[1] "signing in by $($Pair[0])" }
}

Test-Case 'what cannot be a request is refused before anything is touched' {
	foreach ($Given in @{ Timeout = 0 }, @{ Deadline = 0 }, @{ Started = 0 }, @{ Timeout = -1 }, @{ Deadline = -1 }, @{ Started = -1 }) { $Run = Get-File @Given -Before { Write-Fixture $World.File 'old' }; Assert-Equal @($Run.said, $Run.stage, $Run.text) @('Canonical updater routing owner is unavailable.', 'start', 'old') (Format-Value $Given) }
	Assert-Equal @((Get-File -Timeout 1).said, (Get-File -Started 1).said) @('', '')
	$Said = ''; try { Invoke-ErgoptiUpdaterDownload ([WebAsked]::Create($First)) $World.File 1 @{} $null 1 1 } catch { $Said = $_.Exception.Message }
	Assert-Equal $Said 'Canonical updater routing owner is unavailable.'
	$Run = Get-File -From 'http://release.example/app'
	Assert-Equal @($Run.said, $Run.told, $World.Routed) @('Updater destination was refused.', @(), @()) 'no route is even looked for'
	$Run = Get-File -Before { Write-Fixture $World.File 'old'; [Shared]::Unerasable = 'app\.exe$' }
	Assert-Equal @($Run.receipt.stage, $Run.receipt.native_errno, $Run.told) @('file_remove', '5', @())
	$Run = Get-File -Before { Write-Fixture "$($World.Folder)/new" 'a file' }
	Assert-Equal @($Run.receipt.stage, $Run.told) @('file_create', @())
	[System.IO.File]::Delete("$($World.Folder)/new")
}

Test-Case 'a choice of routes that is not whole is not followed' {
	$Refused = 'Canonical updater route was refused.'
	foreach ($Change in @{ Ok = $false }, @{ Ok = 1 }, @{ Routes = 'x' }, @{ Routes = @() }, @{ MaxRoutes = '3' }, @{ MaxRoutes = 0 }, @{ MaxRoutes = [long][int]::MaxValue + 1 }, @{ Routes = @($Direct, $Direct); MaxRoutes = 1 }, @{ MaxRedirects = '2' }, @{ MaxRedirects = -1 }, @{ MaxRedirects = [long][int]::MaxValue + 1 }) {
		$Run = Get-File -Selection (New-Selection $Change)
		Assert-Equal @($Run.said, $Run.stage, $Run.told, $Run.receipt.failure_provenance) @($Refused, 'proxy_resolve', @(), 'unknown') (Format-Value $Change)
	}
	Assert-Equal (Get-File -Selection { }).said $Refused
	$Named = @{ stage = 'named' }
	Assert-Equal (Get-File -Selection @{ Ok = $false; Receipt = $Named }).receipt $Named
	Assert-Equal (Get-File -Selection @{ Ok = $false; Receipt = 'text' }).receipt.stage 'proxy_resolve'
	foreach ($Change in @{ MaxRoutes = 1 }, @{ MaxRoutes = [long]1 }, @{ MaxRoutes = [int]::MaxValue }, @{ MaxRedirects = 0 }, @{ MaxRedirects = [long]0 }, @{ MaxRedirects = [int]::MaxValue }) { Assert-Equal (Get-File -Selection (New-Selection $Change)).said '' (Format-Value $Change) }
}

Test-Case 'what the choice still holds, or fell back from, is told' {
	Assert-Equal @((Get-File).state.ContainsKey('NativeCleanupDebt'), (Get-File).state.ContainsKey('PacFallbackStage')) @($false, $false)
	Assert-Equal (Get-File -Selection @{ Ok = $false; CleanupDebt = $true }).state.NativeCleanupDebt $true
	foreach ($Value in $false, 1) { Assert-Equal (Get-File -Selection (New-Selection @{ CleanupDebt = $Value })).state.ContainsKey('NativeCleanupDebt') $false }
	Assert-Equal (Get-File -Selection (New-Selection @{ PacFallbackStage = 'native_pac_download' })).state.PacFallbackStage 'native_pac_download'
	$Run = Get-File -Selection ([pscustomobject](New-Selection @{ PacFallbackStage = 'x' }))
	Assert-Equal @($Run.said, $Run.state.ContainsKey('PacFallbackStage')) @('', $false)
}

Test-Case 'every route is one it knows before the first is taken' {
	$With = { param($Change) $Route = $Relay.Clone(); foreach ($Key in $Change.Keys) { $Route[$Key] = $Change[$Key] }; $Route }
	foreach ($Row in @(@{ Kind = 'socks' }, 'Updater route descriptor was refused.'), @(@{ Kind = 'Proxy' }, 'Updater route descriptor was refused.'), @(@{ Kind = 7 }, 'Updater route descriptor was refused.'), @(@{ Endpoint = 7 }, 'Updater route descriptor was refused.'), @(@{ Kind = 'direct' }, 'Invalid direct route.'),
		@(@{ Authentication = 'none' }, 'Updater proxy authentication policy was refused.'), @(@{ Authentication = @('current_user_proxy_only') }, 'Updater proxy authentication policy was refused.'), @(@{ Endpoint = 'relay' }, 'Updater proxy protocol was refused.'), @(@{ Endpoint = 'https://relay.example/' }, 'Updater proxy protocol was refused.'), @(@{ Endpoint = 'http://me@relay.example/' }, 'Updater proxy protocol was refused.'), @(@{ Endpoint = 'http://relay.example/x' }, 'Updater proxy protocol was refused.'), @(@{ Endpoint = 'http://relay.example/?x' }, 'Updater proxy protocol was refused.'), @(@{ Endpoint = 'http://relay.example/#x' }, 'Updater proxy protocol was refused.')) {
		$Run = Get-File -Selection (New-Selection @{ Routes = @($Direct, (& $With $Row[0])) })
		Assert-Equal @($Run.said, $Run.told, $Run.stage) @($Row[1], @(), 'proxy_resolve') (Format-Value $Row[0])
	}
}

Test-Case 'the next route is tried when a connection cannot be made' {
	$Both = New-Selection @{ Routes = @($Relay, $Direct) }
	foreach ($Status in 'NameResolutionFailure', 'ProxyNameResolutionFailure', 'ConnectFailure') {
		$Run = Get-File @((& $Failing $Status), [WebReply]::new()) $Both
		Assert-Equal @($Run.said, $Run.text, $Run.told[0..2]) @('', 'new app', @("ask $First", 'abort', "ask $First")) $Status
		Assert-Equal @([Web]::Asked[0].Given, [Web]::Asked[1].Given, ($null -eq [Web]::Asked[0].Proxy), ($null -eq [Web]::Asked[1].Proxy), ([Web]::Asked[0].ConnectionGroupName -eq [Web]::Asked[1].ConnectionGroupName)) @($true, $false, $false, $true, $false)
	}
	foreach ($Failure in (& $Failing 'Timeout'), (& $Failing 'TrustFailure'), [System.IO.IOException]::new('no way')) {
		$Run = Get-File @($Failure, [WebReply]::new()) $Both
		Assert-Equal @($Run.said, $Run.told, $Run.text, (& $Debts $Run)) @('no way', @("ask $First", 'abort'), $null, @())
	}
	Assert-Equal @((Get-File @((& $Failing 'TrustFailure'))).receipt.stage, (Get-File @((& $Failing 'Timeout'))).receipt.dotnet_web_status) @('tls', 'Timeout')
	$Run = Get-File @((& $Failing 'ConnectFailure'), (& $Failing 'NameResolutionFailure')) $Both
	Assert-Equal @($Run.said, $Run.receipt.dotnet_web_status, $Run.told.Count) @('no way', 'NameResolutionFailure', 4) 'the last one is told'
	$Run = Get-File @([WebReply]::new(), [WebReply]::new()) $Both
	Assert-Equal @($Run.said, [Web]::Asked.Count) @('', 1) 'a route that answers is the only one asked'
	Assert-Equal (Get-File @($null)).said 'No updater response.'
}

Test-Case 'a request that cannot be ended, or that was answered, is the last' {
	$Both = New-Selection @{ Routes = @($Relay, $Direct) }
	$Run = Get-File @((& $Failing 'ConnectFailure'), [WebReply]::new()) $Both -Fault 'abort'
	Assert-Equal @($Run.said, $Run.told, $Run.receipt.dotnet_web_status, $Run.receipt.stage, (& $Debts $Run)) @('no way', @("ask $First", 'abort'), 'ConnectFailure', 'connect', @('request connect'))
	$Run = Get-File @((& $Failing 'ConnectFailure' ([WebRefused]::new(502))), [WebReply]::new()) $Both
	Assert-Equal @($Run.said, $Run.told, $Run.receipt.http_status, (& $Debts $Run)) @('no way', @("ask $First", 'abort', 'refusal closed'), 502, @())
	$Run = Get-File @((& $Failing 'ProtocolError' ([WebRefused]::new(407)))) $Both -Fault 'refusal'
	Assert-Equal @($Run.receipt.http_status, $Run.receipt.stage, (& $Debts $Run)) @(407, 'http', @('response http')) 'and one that stays is owed'
}

Test-Case 'a redirect is followed under the same limits' {
	$Run = Get-File @((New-Reply 302 '/two'), (New-Reply 307 'https://files.example/three'), [WebReply]::new())
	Assert-Equal @($Run.said, $Run.text) @('', 'new app')
	Assert-Equal @($Run.told | Where-Object { $_ -notmatch '^read' }) @("ask $First", 'answer closed', 'ask https://release.example/two', 'answer closed', 'ask https://files.example/three', 'body closed', 'answer closed')
	Assert-Equal @($World.Routed | ForEach-Object { $_.Split(' ')[0] }) @($First, 'https://release.example/two', 'https://files.example/three') 'each address has its own route'
	Assert-Equal @([Web]::Asked | ForEach-Object { $_.Given }) @($true, $false, $false)
	foreach ($Row in @(@((New-Reply 302 '/2'), (New-Reply 302 '/3'), (New-Reply 302 '/4')), 'http', 3), @(@(New-Reply 302), 'http', 1)) { $Run = Get-File $Row[0]; Assert-Equal @($Run.said, $Run.receipt.stage, [Web]::Asked.Count, $Run.told[-1], (& $Debts $Run)) @('Updater redirect was refused.', $Row[1], $Row[2], 'answer closed', @()) }
	Assert-Equal @((Get-File @(New-Reply 302 'http://release.example/')).said, [Web]::Asked.Count) @('Updater destination was refused.', 1)
	$World.Turn = 0
	$Run = Get-File @((New-Reply 302 '/two'), [WebReply]::new()) { $World.Turn++; New-Selection @{ MaxRedirects = 1 + $World.Turn } }
	Assert-Equal @($Run.said, [Web]::Asked.Count) @('Updater route policy changed during the operation.', 1)
	Assert-Equal @($Run.told | Where-Object { $_ -eq 'answer closed' }).Count 1 'the first answer is let go once'
	Assert-Equal (Get-File @((New-Reply 302 '/two'), [WebReply]::new()) (New-Selection @{ MaxRedirects = 1 })).said ''
	Assert-Equal (Get-File @((New-Reply 302 '/two'), [WebReply]::new()) (New-Selection @{ MaxRedirects = 0 })).said 'Updater redirect was refused.'
	$Run = Get-File @((New-Reply 302 '/two'), [WebReply]::new()) -Fault 'answer'
	Assert-Equal @($Run.receipt.stage, [Web]::Asked.Count, (& $Debts $Run)) @('http', 1, @('response http'))
}

Test-Case 'an answer that is not the file is refused with its status' {
	foreach ($Status in 404, 206, 500) {
		$Run = Get-File @(New-Reply $Status)
		Assert-Equal @($Run.said, $Run.text, $Run.receipt, $Run.told[-1]) @('Updater response was refused.', $null, @{ backend = 'dotnet'; stage = 'http'; failure_provenance = 'verified'; http_status = $Status; http_response_source = 'unavailable' }, 'answer closed') "$Status"
	}
}

Test-Case 'a file that came meanwhile is not written over' {
	$Run = Get-File -Before { [Web]::During = { Write-Fixture $World.File 'theirs' } }
	Assert-Equal @($Run.text, $Run.receipt.stage, $Run.told[1..2]) @('theirs', 'file_create', @('body closed', 'answer closed'))
}

Test-Case 'a failure half way is told by its step, and all is let go' {
	$Cut = [WebReply]::new(); $Cut.Body.Breaks = 'cut'
	$Run = Get-File @($Cut) -Before { [Shared]::Unclosed = 'app.exe' }
	Assert-Equal @($Run.said, $Run.receipt.stage, $Run.receipt.dotnet_web_status, (& $Debts $Run), $Run.told[-2, -1]) @('cut', 'connect', 'ConnectionClosed', @('output file_write'), @('body closed', 'answer closed'))
	$Run = Get-File -Before { [Shared]::Full = 'app.exe' }
	Assert-Equal @($Run.receipt.stage, $Run.receipt.native_errno, $Run.told[-2, -1]) @('file_write', '112', @('body closed', 'answer closed')) 'a disk that is full'
	$Run = Get-File -Before { [Shared]::Unclosed = 'app.exe' }
	Assert-Equal @($Run.said, $Run.receipt.stage, (& $Debts $Run)) @('no close', 'file_write', @())
	Assert-Equal @((Get-File @((& $Failing 'Timeout'))).stage, (Get-File -Deadline 4).stage, (Get-File @($Cut)).stage, (Get-File -Fault 'body').stage) @('connect', 'connect', 'connect', 'connect') 'the step it stopped at, for the diagnostic of the driver'
	foreach ($Row in @('body', 'connect', @('input connect')), @('answer', 'http', @('response http'))) { $Run = Get-File -Fault $Row[0]; Assert-Equal @($Run.said, $Run.receipt.stage, (& $Debts $Run), $Run.size) @('no close', $Row[1], $Row[2], $null) $Row[0] }
}

Test-Case 'time is looked at before each step' {
	$World.Seen = ''
	$Run = Get-File
	$Looks = [int]([Native]::Now - 1000)
	Assert-Equal $Looks 13
	$Steps = 'connect', 'proxy_resolve', 'proxy_resolve', 'connect', 'connect', 'connect', 'connect', 'connect', 'connect', 'connect', 'file_write', 'file_write', 'http'
	foreach ($At in 1..$Looks) {
		$Run = Get-File -Deadline $At
		Assert-Equal @($Run.said, $Run.state.Reason) @('Updater download deadline expired.', 'deadline') "look $At"
		$World.Seen += "$($Run.receipt.stage) "
	}
	Assert-Equal $World.Seen.Trim() ($Steps -join ' ')
	Assert-Equal (Get-File -Deadline ($Looks + 1)).said ''
}

Complete-Test
