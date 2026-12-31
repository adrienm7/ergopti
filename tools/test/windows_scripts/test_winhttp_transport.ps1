# tools/test/windows_scripts/test_winhttp_transport.ps1

# ==============================================================================
# MODULE: One Request over One Route
# DESCRIPTION:
# The engine of ergopti_winhttp_transport.ps1 over a scripted Windows HTTP stack:
# what it asks of the stack, the time it keeps for its own answer, which headers
# and which proxies it accepts, and what it tells of a failure.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
public class ErgoptiWinHttpSpec {
	public string Url, Method, UserAgent, ProxyEndpoint, ResponsePath, HeaderPath, ProgressPath; public string[] HeaderNames, HeaderValues; public byte[] Body;
	public int ConnectTimeoutMs, BudgetMs, ReserveMs, MaxHeaderBytes; public long MaxResponseBytes; public bool RevocationBestEffort;
}
public class HttpAnswer {
	public bool Completed = true, Retired = true, ProxyUsed, ProxyAnswered, RevocationRelaxed; public string Failure = "", Stage = "s", TlsStatus = "", Diagnostic = "d", RawHeaders = "HTTP/1.1 200 OK\r\nA: b\r\n\r\n", File = "abc"; public int Status = 200, NativeError; public long Delivered = 3;
}
public static class ErgoptiWinHttpTransport {
	public static long Now = 1000; public static ErgoptiWinHttpSpec Spec; public static HttpAnswer Next; public static bool Probed = true; public static int Schemes = 3, ProbeMs; public static string Before;
	public static long CurrentTick() { return Now; }
	public static bool ProbeStack(int limit) { ProbeMs = limit; return Probed; }
	public static int IntegratedSchemes() { return Schemes; }
	public static HttpAnswer Execute(ErgoptiWinHttpSpec spec) {
		Spec = spec; Before = System.IO.File.ReadAllText(spec.ResponsePath) + "|" + System.IO.File.ReadAllText(spec.HeaderPath);
		System.IO.File.WriteAllText(spec.ResponsePath, Next.File); return Next;
	}
}
'@
. (Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_winhttp_transport.ps1')
$Direct = @{ Kind = 'direct'; Endpoint = '' }
$Relay = @{ Kind = 'proxy'; Endpoint = 'http://relay.example:8080/' }

<#
.SYNOPSIS
An engine for one request, with what a case changes of its input.
#>
function New-Engine([hashtable]$Change = @{}) {
	$World.Answer = @{ child_quiesced = $true }
	$Given = [pscustomobject]@{ started_tick = 900; deadline_ms = 10100; connect_timeout_ms = 70; max_response_bytes = 5000000000; max_header_bytes = 90; response_path = "$($World.Folder)/body"; header_path = "$($World.Folder)/headers"; revocation_best_effort = $false; headers = @([pscustomobject]@{ name = 'N'; value = 'V' }, [pscustomobject]@{ name = 'M'; value = 'W' }); body = "$([char]0xe9)"; user_agent = $null; progress_path = $null }
	foreach ($Key in $Change.Keys) { $Given.$Key = $Change[$Key] }
	[ErgoptiWinHttpTransport]::Now = 1000; [ErgoptiWinHttpTransport]::Next = [HttpAnswer]::new(); [ErgoptiWinHttpTransport]::Spec = $null; [ErgoptiWinHttpTransport]::Probed = $true; [ErgoptiWinHttpTransport]::Schemes = 3
	return New-ErgoptiWinHttpAttemptEngine $Given $World.Answer
}

<#
.SYNOPSIS
Sends the request of an engine whose stack answers with these changes.
#>
function Send-One([hashtable]$Reply = @{}, [hashtable]$Change = @{}, $Route = $Direct, [bool]$SendBody = $true, [bool]$SendHeaders = $true) {
	$World.Machine = New-Engine $Change
	foreach ($Key in $Reply.Keys) { [ErgoptiWinHttpTransport]::Next.$Key = $Reply[$Key] }
	return $World.Machine.InvokeRoute([Uri]'https://a.example/x', $Route, 'POST', $SendBody, $SendHeaders)
}

Test-Case 'the time left is what remains of the request' {
	$Machine = New-Engine
	Assert-Equal @($Machine.GetRemainingBudget(), $Machine.GetNativeRemainingBudget()) @(10000, 10000)
	[ErgoptiWinHttpTransport]::Now = 10999
	Assert-Equal @($Machine.GetRemainingBudget(), $Machine.GetNativeRemainingBudget()) @(1, 1)
	foreach ($Now in 11000, 12000) {
		[ErgoptiWinHttpTransport]::Now = $Now
		Assert-Equal $Machine.GetNativeRemainingBudget() 0
		Assert-Refused { $Machine.GetRemainingBudget() } 'Exception calling "GetRemainingBudget" with "0" argument(s): "The original request budget expired."'
	}
	[ErgoptiWinHttpTransport]::Now = 900
	Assert-Equal $Machine.GetRemainingBudget() 10100
	[ErgoptiWinHttpTransport]::Now = 899
	Assert-Refused { $Machine.GetRemainingBudget() } 'Exception calling "GetRemainingBudget" with "0" argument(s): "The native request clock moved backwards."'
}

Test-Case 'the stack is asked for exactly this request' {
	Write-Fixture "$($World.Folder)/body" 'old'; Write-Fixture "$($World.Folder)/headers" 'old'
	$Metrics = Send-One @{ ProxyUsed = $true; RevocationRelaxed = $true; TlsStatus = 't'; NativeError = 5 }
	$Spec = [ErgoptiWinHttpTransport]::Spec
	Assert-Equal @($Spec.Url, $Spec.Method, $Spec.UserAgent, $Spec.ProxyEndpoint, $Spec.HeaderNames, $Spec.HeaderValues, $Spec.Body, $Spec.ConnectTimeoutMs, $Spec.BudgetMs, $Spec.ReserveMs, $Spec.ProgressPath, $Spec.MaxResponseBytes, $Spec.MaxHeaderBytes, $Spec.RevocationBestEffort) @('https://a.example/x', 'POST', $null, $null, @('N', 'M'), @('V', 'W'), [byte[]](0xc3, 0xa9), 70, 9000, 500, $null, 5000000000, 90, $false)
	Assert-Equal @($Spec.ResponsePath, $Spec.HeaderPath, [ErgoptiWinHttpTransport]::Before) @("$($World.Folder)/body", "$($World.Folder)/headers", '|') 'nothing of an earlier route is left'
	Assert-Equal $Metrics @{ completed = $true; failure = ''; status = 200; delivered = 3; proxy_used = $true; proxy_answered = $false; native_error = 5; stage = 's'; tls_status = 't'; revocation_relaxed = $true; child_quiesced = $true; diagnostic = 'd'; headers = @{ status = 200; headers = @{ a = 'b' } } }
	Assert-Equal ([System.IO.File]::ReadAllText("$($World.Folder)/headers")) "HTTP/1.1 200 OK`r`nA: b`r`n`r`n"
	Assert-Equal ([System.IO.File]::ReadAllBytes("$($World.Folder)/headers")[0]) ([byte]72) 'no mark before the headers'
	[void](Send-One @{} @{ user_agent = 'me'; progress_path = '/steps'; revocation_best_effort = $true } $Relay $false $false)
	$Spec = [ErgoptiWinHttpTransport]::Spec
	Assert-Equal @($Spec.UserAgent, $Spec.ProgressPath, $Spec.RevocationBestEffort, $Spec.ProxyEndpoint, $Spec.HeaderNames, $Spec.HeaderValues, $Spec.Body) @('me', '/steps', $true, 'relay.example:8080', $null, $null, $null)
	[void](Send-One @{} @{ user_agent = ''; headers = @(); body = '' })
	$Spec = [ErgoptiWinHttpTransport]::Spec
	Assert-Equal @($Spec.UserAgent, $Spec.HeaderNames, $Spec.HeaderValues, $Spec.Body) @($null, $null, $null, $null)
	[void](Send-One @{} @{ headers = @([pscustomobject]@{ name = 'N'; value = 'V' }); body = 'x' })
	$Spec = [ErgoptiWinHttpTransport]::Spec
	Assert-Equal @($Spec.HeaderNames, $Spec.HeaderValues, $Spec.Body) @(@('N'), @('V'), [byte[]](120)) 'one header and one letter are sent too'
	[void](Send-One @{} @{ user_agent = 7; progress_path = 7 })
	Assert-Equal @([ErgoptiWinHttpTransport]::Spec.UserAgent, [ErgoptiWinHttpTransport]::Spec.ProgressPath) @($null, $null)
}

Test-Case 'a part of the time is kept to write the answer' {
	foreach ($Row in @(10000, 9000, 500), @(2000, 1500, 250), @(400, 300, 50), @(100, 50, 25), @(40, 1, 25)) {
		[void](Send-One @{} @{ deadline_ms = 100 + $Row[0] })
		Assert-Equal @([ErgoptiWinHttpTransport]::Spec.BudgetMs, [ErgoptiWinHttpTransport]::Spec.ReserveMs) @($Row[1], $Row[2]) "of $($Row[0]) ms"
	}
}

<#
.SYNOPSIS
Requires sending to be refused with this message.
#>
function Assert-Unsent([string]$Message, [hashtable]$Reply = @{}, [hashtable]$Change = @{}, $Route = $Direct) {
	Assert-Refused { Send-One $Reply $Change $Route } "Exception calling `"InvokeRoute`" with `"5`" argument(s): `"$Message`""
}

Test-Case 'only an exact relay is spoken to' {
	foreach ($Row in @('http://a.example:1', 'a.example:1'), @('http://a.example/', 'a.example:80'), @('http://mutated:1', 'mutated:1'), @('http://[::1]:3128/', '[::1]:3128'), @("http://caf$([char]0xe9).example:65535/", 'xn--caf-dma.example:65535')) {
		[void](Send-One @{} @{} @{ Kind = 'proxy'; Endpoint = $Row[0] })
		Assert-Equal ([ErgoptiWinHttpTransport]::Spec.ProxyEndpoint) $Row[1]
	}
	foreach ($Endpoint in 'relay', 'https://a.example/', 'http://me@a.example/', 'http://a.example:0/', 'http://a.example/?q', 'http://a.example/#f', 'http://a.example/p') {
		Assert-Unsent 'The exact proxy relay was refused.' @{} @{} @{ Kind = 'proxy'; Endpoint = $Endpoint }
		Assert-Equal ([ErgoptiWinHttpTransport]::Spec) $null $Endpoint
	}
	foreach ($Kind in 'Direct', 'socks') { Assert-Unsent 'The route kind was refused.' @{} @{} @{ Kind = $Kind; Endpoint = '' } }
	Assert-Unsent 'The original request budget expired.' @{} @{ deadline_ms = 100 }
}

Test-Case 'the headers that count are those of the last answer' {
	$Read = { param($Raw, $Status = 200) (Send-One @{ RawHeaders = $Raw; Status = $Status }).headers }
	Assert-Equal (& $Read "HTTP/1.1 407 No`r`nOld: 1`r`n`r`nHTTP/1.1 201 Yes`r`nX-Two:  a:b `r`n: no name`r`nx-two: last`r`nno colon`r`nE:`r`n`r`n" 201) @{ status = 201; headers = @{ 'x-two' = 'last'; e = '' } }
	Assert-Equal (& $Read "HTTP/2 200`nA: b`n`nnot a block`nC: d") @{ status = 200; headers = @{ a = 'b' } }
	Assert-Equal (& $Read "HTTP/1.1 200 OK`r`n`r`n") @{ status = 200; headers = @{} } 'an answer without headers'
	Assert-Equal (& $Read "noise`n`nHTTP/1.1 200 OK`nA: b`n`n") @{ status = 200; headers = @{ a = 'b' } }
	Assert-Equal (Send-One @{ Completed = $false; RawHeaders = "noise`n`n" }).headers @{ status = 0; headers = @{} }
	foreach ($Code in 0, 31, 127) { Assert-Unsent 'Native response header syntax was refused.' @{ RawHeaders = "HTTP/1.1 200 OK`nA: b$([char]$Code)c`n`n" } }
}

Test-Case 'an answer whose account is wrong is refused' {
	Assert-Unsent 'Native response accounting was refused.' @{ Status = 201 }
	Assert-Unsent 'Native response accounting was refused.' @{ Delivered = 4 }
	Assert-Unsent 'Native response accounting was refused.' @{ RawHeaders = '' }
	$Cut = Send-One @{ Completed = $false; Status = 0; Delivered = 1 }
	Assert-Equal @($Cut.completed, $Cut.headers) @($false, @{ status = 200; headers = @{ a = 'b' } }) 'a body cut half way still says what came'
	Assert-Equal ([System.IO.File]::ReadAllText("$($World.Folder)/headers")) ''
	Assert-Equal (Send-One @{ Completed = $false; RawHeaders = '' }).headers @{ status = 0; headers = @{} }
}

Test-Case 'a stack that still holds something is never told as done' {
	Assert-Equal @((Send-One).child_quiesced, $World.Machine.ChildQuiesced(), $World.Answer.child_quiesced) @($true, $true, $true)
	Assert-Equal @((Send-One @{ Retired = $false }).child_quiesced, $World.Machine.ChildQuiesced(), $World.Answer.child_quiesced) @($false, $false, $false)
	$Machine = New-Engine; [ErgoptiWinHttpTransport]::Probed = $false
	Assert-Refused { $Machine.ObserveCapability() } 'Exception calling "ObserveCapability" with "0" argument(s): "The system HTTP stack did not retire its probe handles."'
	Assert-Equal @($Machine.ChildQuiesced(), $World.Answer.child_quiesced) @($false, $false)
}

Test-Case 'the ways to sign in to a proxy are read from the stack' {
	foreach ($Row in @(0, $false, $false, $false), @(1, $true, $false, $true), @(2, $false, $true, $true), @(3, $true, $true, $true), @(4, $false, $false, $false)) {
		$Machine = New-Engine; [ErgoptiWinHttpTransport]::Schemes = $Row[0]
		Assert-Equal $Machine.ObserveCapability() @{ tls_backend = 'schannel'; version = 'winhttp'; spnego = $Row[1]; ntlm = $Row[2]; sspi = $Row[3] } "schemes $($Row[0])"
	}
	Assert-Equal ([ErgoptiWinHttpTransport]::ProbeMs) 1000
	[void](New-Engine @{ deadline_ms = 400 }).ObserveCapability()
	Assert-Equal ([ErgoptiWinHttpTransport]::ProbeMs) 300
}

Test-Case 'the next route is tried only when nothing of the request moved' {
	$Machine = New-Engine
	$Good = @{ proxy_used = $true; child_quiesced = $true; completed = $false; status = 0; delivered = 0; failure = 'proxy_connect' }
	Assert-Equal $Machine.TestFailover($Good, $Relay) $true
	Assert-Equal $Machine.TestFailover($Good, $Direct) $false
	foreach ($Change in @{ failure = 'proxy_name_resolution' }, @{ failure = 'tls' }, @{ proxy_used = $false }, @{ child_quiesced = $false }, @{ completed = $true }, @{ status = 407 }, @{ delivered = 1 }) {
		$Metrics = $Good.Clone(); foreach ($Key in $Change.Keys) { $Metrics[$Key] = $Change[$Key] }
		Assert-Equal $Machine.TestFailover($Metrics, $Relay) ($Change['failure'] -eq 'proxy_name_resolution') (Format-Value $Change)
	}
}

Test-Case 'a failure is told by where it happened' {
	$Machine = New-Engine
	$Tell = { param($Change, $Url = 'https://a.example/')
		$Metrics = @{ proxy_used = $false; completed = $false; failure = 'x'; tls_status = ''; stage = 'seen'; native_error = 0; status = 407 }
		foreach ($Key in $Change.Keys) { $Metrics[$Key] = $Change[$Key] }
		$Machine.GetFailureReceipt($Metrics, [Uri]$Url) }
	$Base = @{ backend = 'winhttp'; stage = 'seen'; failure_provenance = 'verified'; tls_verification = 'enforced'; proxy_mode = 'direct'; http_response_source = 'unavailable' }
	$With = { param($Change) $Whole = $Base.Clone(); foreach ($Key in $Change.Keys) { $Whole[$Key] = $Change[$Key] }; $Whole }
	Assert-Equal (& $Tell @{}) $Base
	$Plain = $Base.Clone(); $Plain.Remove('tls_verification')
	Assert-Equal (& $Tell @{} 'http://a.example/') $Plain
	Assert-Equal (& $Tell @{ proxy_used = $true; native_error = 12002 }) (& $With @{ proxy_mode = 'selected'; native_errno_domain = 'win32'; native_errno = '12002' })
	Assert-Equal (& $Tell @{ failure = 'proxy_name_resolution' }) (& $With @{ stage = 'proxy_resolve'; proxy_resolution_status = 'unavailable' })
	Assert-Equal (& $Tell @{ failure = 'tls' }) (& $With @{ stage = 'tls' })
	Assert-Equal (& $Tell @{ failure = 'tls'; tls_status = 'expired' }) (& $With @{ stage = 'tls'; tls_status = 'expired' })
	Assert-Equal (& $Tell @{ failure = 'oversize' }) (& $With @{ stage = 'http' })
	Assert-Equal (& $Tell @{ failure = 'file_write' }) (& $With @{ stage = 'file_write' })
	foreach ($Failure in 'deadline', 'refused') { Assert-Equal (& $Tell @{ failure = $Failure }) (& $With @{ stage = 'connect'; failure_provenance = 'unknown' }) }
	Assert-Equal (& $Tell @{ completed = $true; proxy_used = $true; native_error = 5 }) (& $With @{ stage = 'proxy_connect'; proxy_mode = 'selected'; http_response_source = 'proxy'; proxy_connect_status = 407 })
	Assert-Equal (& $Tell @{ completed = $true } 'http://a.example/') @{ backend = 'winhttp'; stage = 'http'; failure_provenance = 'verified'; proxy_mode = 'direct'; http_response_source = 'proxy'; http_status = 407 }
}

Complete-Test
