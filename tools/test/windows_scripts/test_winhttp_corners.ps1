# tools/test/windows_scripts/test_winhttp_corners.ps1

# ==============================================================================
# MODULE: The Smallest Requests and Answers of a Route
# DESCRIPTION:
# The engine of ergopti_winhttp_transport.ps1 where one of something is not none:
# one header, one byte of a body, a status without a header, an answer after words
# that are none.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
public class ErgoptiWinHttpSpec {
	public string Url, Method, UserAgent, ProxyEndpoint, ResponsePath, HeaderPath, ProgressPath; public string[] HeaderNames, HeaderValues; public byte[] Body;
	public int ConnectTimeoutMs, BudgetMs, ReserveMs, MaxHeaderBytes; public long MaxResponseBytes; public bool RevocationBestEffort;
}
public class HttpAnswer { public bool Completed, Retired = true, ProxyUsed, ProxyAnswered, RevocationRelaxed; public string Failure = "", Stage = "", TlsStatus = "", Diagnostic = "", RawHeaders; public int Status, NativeError; public long Delivered; }
public static class ErgoptiWinHttpTransport {
	public static ErgoptiWinHttpSpec Spec; public static HttpAnswer Next;
	public static long CurrentTick() { return 0; }
	public static HttpAnswer Execute(ErgoptiWinHttpSpec spec) { Spec = spec; return Next; }
}
'@
. (Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_winhttp_transport.ps1')

<#
.SYNOPSIS
Sends a request with these headers and this body to a server that answers with these raw headers; gives what was read of them.
#>
function Send-One([string]$Raw, [object[]]$Headers = @(), [string]$Body = '', [bool]$Completed = $true, [int]$Status = 200) {
	$Given = [pscustomobject]@{ started_tick = 0; deadline_ms = 5000; connect_timeout_ms = 1; max_response_bytes = 1; max_header_bytes = 1; response_path = "$($World.Folder)/body"; header_path = "$($World.Folder)/headers"; revocation_best_effort = $false; headers = $Headers; body = $Body; user_agent = $null; progress_path = $null }
	$Answer = [HttpAnswer]::new(); $Answer.RawHeaders = $Raw; $Answer.Completed = $Completed; $Answer.Status = $Status
	[ErgoptiWinHttpTransport]::Next = $Answer
	$Metrics = (New-ErgoptiWinHttpAttemptEngine $Given @{}).InvokeRoute([Uri]'https://a.example/', @{ Kind = 'direct' }, 'POST', $true, $true)
	return $Metrics.headers
}

Test-Case 'one header is sent, and one byte' {
	[void](Send-One "HTTP/1.1 200 OK`r`n`r`n" @([pscustomobject]@{ name = 'N'; value = 'V' }) 'x')
	$Spec = [ErgoptiWinHttpTransport]::Spec
	Assert-Equal @($Spec.HeaderNames, $Spec.HeaderValues, $Spec.Body) @(@('N'), @('V'), [byte[]](0x78))
}

Test-Case 'an answer is found wherever it stands' {
	Assert-Equal (Send-One "HTTP/1.1 200 OK`r`n`r`n") @{ status = 200; headers = @{} } 'a status without a header'
	Assert-Equal (Send-One "words`r`n`r`nHTTP/1.1 200 OK`r`nA: b`r`n`r`n") @{ status = 200; headers = @{ a = 'b' } } 'after words that are no answer'
	foreach ($Raw in 'words', '', $null) { Assert-Equal (Send-One $Raw @() '' $false 0) @{ status = 0; headers = @{} } "« $Raw »" }
}

Test-Case 'a relay needs a name, which a mark no one sees is not' {
	[ErgoptiWinHttpTransport]::Spec = $null
	$Given = [pscustomobject]@{ started_tick = 0; deadline_ms = 5000; user_agent = $null }
	Assert-Refused { (New-ErgoptiWinHttpAttemptEngine $Given @{}).InvokeRoute([Uri]'https://a.example/', @{ Kind = 'proxy'; Endpoint = "http://$([char]0x200e)/" }, 'GET', $false, $false) } 'Exception calling "InvokeRoute" with "5" argument(s): "The exact proxy relay was refused."'
	Assert-Equal ([ErgoptiWinHttpTransport]::Spec) $null
}

Test-Case 'the engine gives its seven calls, not what it is made of' {
	$Engine = New-ErgoptiWinHttpAttemptEngine ([pscustomobject]@{}) @{}
	Assert-Equal @($Engine.PSObject.Methods | Where-Object { $_ -is [Management.Automation.PSScriptMethod] } | ForEach-Object { $_.Name } | Sort-Object) @('ChildQuiesced', 'GetFailureReceipt', 'GetNativeRemainingBudget', 'GetRemainingBudget', 'InvokeRoute', 'ObserveCapability', 'TestFailover')
}

Complete-Test
