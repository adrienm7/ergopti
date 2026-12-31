# tools/test/windows_scripts/test_updater_download_rules.ps1

# ==============================================================================
# MODULE: The Rules of a Download
# DESCRIPTION:
# What ergopti_updater_download.ps1 decides from values alone: what a failure is
# called, how much time is left, which address may be followed, and when an
# interrupted download is taken up again.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/download.ps1')

$Wrapped = { param($Inner) [Management.Automation.MethodInvocationException]::new('outer', $Inner) }

Test-Case 'the cause of a failure is looked for under what PowerShell wraps it in' {
	$Cause = [IO.IOException]::new('cause')
	Assert-Equal (Get-ErgoptiUpdaterNativeException (& $Wrapped (& $Wrapped $Cause))).Message 'cause'
	Assert-Equal (Get-ErgoptiUpdaterNativeException ([InvalidOperationException]::new('told', $Cause))).Message 'told'
	Assert-Equal (Get-ErgoptiUpdaterNativeException (& $Wrapped $null)).Message 'outer'
	Assert-Equal (Get-ErgoptiUpdaterNativeException $null) $null
}

Test-Case 'a failure already named keeps its name' {
	$Named = @{ stage = 'tls' }
	Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([Exception]::new('x')) @{ Stage = 'http'; Receipt = $Named }) $Named
	Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([Exception]::new('x')) @{ Stage = 'http'; Receipt = @{} }) @{ backend = 'dotnet'; stage = 'http'; failure_provenance = 'unknown' }
}

Test-Case 'only the steps the driver knows are named' {
	foreach ($Stage in 'proxy_resolve', 'connect', 'http', 'tls', 'file_read', 'file_write', 'file_create', 'file_remove') {
		Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([Exception]::new('x')) @{ Stage = $Stage }) @{ backend = 'dotnet'; stage = $Stage; failure_provenance = 'unknown' }
	}
	Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([Exception]::new('x')) @{ Stage = 'other' }).stage 'connect'
}

Test-Case 'a file that fails says why, with the number Windows gave when it has one' {
	foreach ($Stage in 'file_read', 'file_write', 'file_create', 'file_remove') {
		Assert-Equal (Get-ErgoptiUpdaterFailureReceipt (& $Wrapped ([ComponentModel.Win32Exception]::new(5))) @{ Stage = $Stage }) @{
			backend = 'dotnet'; stage = $Stage; failure_provenance = 'verified'; native_errno_domain = 'win32'; native_errno = '5' }
		Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([ComponentModel.Win32Exception]::new(0)) @{ Stage = $Stage }).failure_provenance 'unknown'
		# 0x80070070: the disk is full. The other codes are .NET's own and name nothing in Windows.
		$Full = [IO.IOException]::new('full', -2147024784)
		Assert-Equal (Get-ErgoptiUpdaterFailureReceipt (& $Wrapped $Full) @{ Stage = $Stage }) @{
			backend = 'dotnet'; stage = $Stage; failure_provenance = 'verified'; native_errno_domain = 'win32'; native_errno = '112' }
		Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([UnauthorizedAccessException]::new('x')) @{ Stage = $Stage }).native_errno '5' 'a refused access'
		Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([IO.IOException]::new('x')) @{ Stage = $Stage }) @{ backend = 'dotnet'; stage = $Stage; failure_provenance = 'unknown' }
		Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([ArgumentException]::new('x')) @{ Stage = $Stage }).failure_provenance 'unknown'
	}
	$Network = Get-ErgoptiUpdaterFailureReceipt ([ComponentModel.Win32Exception]::new(5)) @{ Stage = 'connect' }
	Assert-Equal $Network @{ backend = 'dotnet'; stage = 'connect'; failure_provenance = 'unknown' } 'a number of the network is not one of a file'
}

Test-Case 'a request that fails says at which step' {
	$Named = { param($Status, $Response = $null) Get-ErgoptiUpdaterFailureReceipt ([Net.WebException]::new('x', $null, $Status, $Response)) @{ Stage = 'connect' } }
	Assert-Equal (& $Named 'TrustFailure') @{ backend = 'dotnet'; stage = 'tls'; failure_provenance = 'verified'; dotnet_web_status = 'TrustFailure'
		tls_verification = 'enforced'; tls_status = 'untrusted_certificate' }
	Assert-Equal (& $Named 'SecureChannelFailure') @{ backend = 'dotnet'; stage = 'tls'; failure_provenance = 'unknown'; dotnet_web_status = 'SecureChannelFailure'; tls_verification = 'enforced' }
	Assert-Equal (& $Named 'ProtocolError' ([Answered]::new(407))) @{ backend = 'dotnet'; stage = 'http'; failure_provenance = 'verified'; dotnet_web_status = 'ProtocolError'
		http_status = 407; http_response_source = 'unavailable' }
	Assert-Equal (& $Named 'ConnectFailure') @{ backend = 'dotnet'; stage = 'connect'; failure_provenance = 'unknown'; dotnet_web_status = 'ConnectFailure' }
	Assert-Equal (& $Named ([Enum]::ToObject([Net.WebExceptionStatus], 999))) @{ backend = 'dotnet'; stage = 'connect'; failure_provenance = 'unknown' }
}

Test-Case 'the time left counts from the start of the update' {
	[Native]::Now = 1500
	Assert-Equal (Get-ErgoptiUpdaterRemainingMilliseconds 1000 2000) 1500
	Assert-Equal (Get-ErgoptiUpdaterRemainingMilliseconds 1500 1) 1
	Assert-Equal (Get-ErgoptiUpdaterRemainingMilliseconds 1 ([int]::MaxValue)) ([int]::MaxValue - 1499)
	$State = @{ Reason = 'download' }
	Assert-Refused { Get-ErgoptiUpdaterRemainingMilliseconds 1000 500 $State } 'Updater download deadline expired.'
	Assert-Equal $State.Reason 'deadline'
	Assert-Refused { Get-ErgoptiUpdaterRemainingMilliseconds 1000 499 } 'Updater download deadline expired.'
	foreach ($Pair in @(0, 2000), @(-1, 2000), @(1501, 2000), @(1000, 0), @(1000, -1)) {
		Assert-Refused { Get-ErgoptiUpdaterRemainingMilliseconds $Pair[0] $Pair[1] $State } 'Original updater monotonic deadline was refused.'
	}
	Assert-Equal (Get-ErgoptiUpdaterRemainingMilliseconds 1 ([int]1500)) 1
}

Test-Case 'what could not be let go is owed, and never hides the first failure' {
	$State = @{}
	$Gone = [Held]::new()
	Close-ErgoptiUpdaterResource $Gone 'output' 'file_write' $State
	Assert-Equal @($Gone.Times, $State.Count) @(1, 0)
	Close-ErgoptiUpdaterResource $null 'output' 'file_write' $State
	Assert-Equal $State.Count 0
	$Stuck = [Held]::new(); $Stuck.Refusal = 'held'
	Close-ErgoptiUpdaterResource $Stuck 'output' 'file_write' $State
	Close-ErgoptiUpdaterResource $Stuck 'response' 'http' $State
	Assert-Equal $State.CleanupDebt @(
		@{ resource = 'output'; receipt = @{ backend = 'dotnet'; stage = 'file_write'; failure_provenance = 'unknown' } }
		@{ resource = 'response'; receipt = @{ backend = 'dotnet'; stage = 'http'; failure_provenance = 'unknown' } }
	)
}

Test-Case 'only a plain https address is downloaded from' {
	Assert-ErgoptiUpdaterDestination 'https://a.example/b?c=d'
	foreach ($Refused in 'http://a.example/', 'https://user@a.example/', 'https://a.example/#x') {
		Assert-Refused { Assert-ErgoptiUpdaterDestination $Refused } 'Updater destination was refused.'
	}
	Assert-Refused { Assert-ErgoptiUpdaterDestination ([Uri]::new('/b', [UriKind]::Relative)) } 'Updater destination was refused.'
}

Test-Case 'an answer ends the request, or sends it on as often as is allowed' {
	$Decide = { param($Status, $Location = '/next', $Hop = 0, $Most = 2) Get-ErgoptiUpdaterRedirectDecision 'https://a.example/one' $Status $Location $Hop $Most }
	foreach ($Status in 200, 300, 304, 404) { Assert-Equal (& $Decide $Status) @{ Action = 'terminal' } }
	foreach ($Status in 301, 302, 303, 307, 308) { Assert-Equal (& $Decide $Status) @{ Action = 'follow'; Next = 'https://a.example/next' -as [Uri] } }
	Assert-Equal ([string](& $Decide 302 'https://b.example/x' 1).Next) 'https://b.example/x'
	Assert-Refused { & $Decide 302 '/next' 2 } 'Updater redirect was refused.'
	foreach ($Location in '', $null, "/a`r", "/a$([char]0x7f)") { Assert-Refused { & $Decide 302 $Location } 'Updater redirect was refused.' }
	Assert-Refused { & $Decide 302 'http://a.example/' } 'Updater destination was refused.'
}

Test-Case 'one attempt says what it brought and why it is not all' {
	$Of = {
		param([hashtable]$Change, $Held = 0)
		$Metrics = @{ status = 200; proxy_answered = $false; failure = ''; completed = $true; delivered = 40; headers = @{ headers = @{} } }
		foreach ($Key in $Change.Keys) { $Metrics[$Key] = $Change[$Key] }
		Get-ErgoptiArtifactAttempt $Metrics $Held 100
	}
	$Said = { param($Start, $Delivered, $Answered, $Ranges, $Status, $Reason) @{ start = $Start; delivered = $Delivered; answered = $Answered; ranges = $Ranges; status = $Status; reason = $Reason } }
	Assert-Equal (& $Of @{}) (& $Said 0 40 $true $true 0 '')
	Assert-Equal (& $Of @{ delivered = 100 }) (& $Said 0 100 $true $true 0 '')
	Assert-Equal (& $Of @{ delivered = 101 }) (& $Said 0 101 $true $true 0 'integrity')
	Assert-Equal (& $Of @{} 30) (& $Said 0 40 $true $false 0 '') 'the whole file again'
	$Part = @{ status = 206; headers = @{ headers = @{ 'content-range' = 'bytes 30-99/100' } } }
	Assert-Equal (& $Of $Part 30) (& $Said 30 40 $true $true 0 '')
	Assert-Equal (& $Of ($Part + @{ delivered = 71 }) 30) (& $Said 30 71 $true $true 0 'integrity')
	Assert-Equal (& $Of $Part 31) (& $Said 31 0 $true $false 0 '') 'another part than the one asked for'
	foreach ($Range in 'bytes 30-99/1000', 'bytes 30-/100', 'x bytes 30-99/100', "bytes 30-99/100`n", 'BYTES 30-99/100') {
		Assert-Equal (& $Of @{ status = 206; headers = @{ headers = @{ 'content-range' = $Range } } } 30).ranges $false "« $Range »"
	}
	Assert-Equal (& $Of @{ status = 503 }) (& $Said 0 0 $false $true 503 '')
	Assert-Equal (& $Of @{ status = 503; completed = $false }) (& $Said 0 0 $false $true 0 '')
	Assert-Equal (& $Of @{ status = 416 } 30) (& $Said 30 0 $true $false 0 '') 'a server that has no such part'
	Assert-Equal (& $Of @{ proxy_answered = $true }) (& $Said 0 0 $false $true 200 '') 'a page of the proxy is no part of the file'
	foreach ($Pair in @('file_write', 'file'), @('tls', 'certificate'), @('oversize', 'integrity'), @('network', '')) {
		Assert-Equal (& $Of @{ failure = $Pair[0] }).reason $Pair[1] $Pair[0]
	}
}

Test-Case 'an interrupted download is taken up again while it moves' {
	$State = New-ErgoptiDownloadRetryState 100
	Assert-Equal $State @{ total = [int64]100; attempts = 0; failures = 0; best = [int64]0; answered = $false; ranges = $true }
	$Fail = { param($Received, $Answered = $true, $Status = 0, $Ranges = $true, $Reason = '') Get-ErgoptiDownloadRetry $State @{ received = $Received; answered = $Answered; status = $Status; ranges = $Ranges; reason = $Reason } }
	Assert-Equal (& $Fail 10) @{ delay_ms = 2000; offset = [int64]10 }
	Assert-Equal (& $Fail 10) @{ delay_ms = 4000; offset = [int64]10 }
	Assert-Equal (& $Fail 20) @{ delay_ms = 2000; offset = [int64]20 }
	Assert-Equal (& $Fail 20 $false) @{ delay_ms = 4000; offset = [int64]20 } 'an answer given once counts'
	Assert-Equal (& $Fail 20) @{ delay_ms = 8000; offset = [int64]20 }
	Assert-Equal (& $Fail 20) @{ delay_ms = 16000; offset = [int64]20 }
	Assert-Equal (& $Fail 20) $null 'the fifth time without a new byte'
	$State = New-ErgoptiDownloadRetryState 100
	Assert-Equal (& $Fail 100) @{ delay_ms = 2000; offset = [int64]0 } 'a complete file that is wrong starts over'
	Assert-Equal (& $Fail 100 $true 0 $false) @{ delay_ms = 4000; offset = [int64]0 }
	$State = New-ErgoptiDownloadRetryState 100
	Assert-Equal (& $Fail 10 $true 0 $false) @{ delay_ms = 2000; offset = [int64]0 }
	Assert-Equal (& $Fail 20) @{ delay_ms = 2000; offset = [int64]0 } 'a server that sends no part never will'
}

Test-Case 'what waiting cannot mend is given up at once' {
	$Fail = { param([hashtable]$Change) $Failure = @{ received = 10; answered = $true; status = 0; ranges = $true; reason = '' }; foreach ($Key in $Change.Keys) { $Failure[$Key] = $Change[$Key] }
		Get-ErgoptiDownloadRetry (New-ErgoptiDownloadRetryState 100) $Failure }
	foreach ($Reason in 'file', 'certificate', 'cancelled', 'integrity') { Assert-Equal (& $Fail @{ reason = $Reason }) $null $Reason }
	foreach ($Status in 408, 429, 500, 502, 503, 504) { Assert-Equal (& $Fail @{ status = $Status; answered = $false }).delay_ms 2000 "$Status" }
	foreach ($Status in 400, 404, 501) { Assert-Equal (& $Fail @{ status = $Status }) $null "$Status" }
	Assert-Equal (& $Fail @{ answered = $false }) $null 'nobody ever answered'
}

Test-Case 'twenty attempts are the most, however far each goes' {
	$State = New-ErgoptiDownloadRetryState 1000
	foreach ($Number in 1..19) {
		Assert-Equal (Get-ErgoptiDownloadRetry $State @{ received = $Number; answered = $true; status = 0; ranges = $true; reason = '' }).offset ([int64]$Number) "attempt $Number"
	}
	Assert-Equal (Get-ErgoptiDownloadRetry $State @{ received = 20; answered = $true; status = 0; ranges = $true; reason = '' }) $null
}

Test-Case 'the longest wait is half a minute' {
	$Given = $ErgoptiDownloadRetryPolicy.max_failures
	$ErgoptiDownloadRetryPolicy.max_failures = 9
	try {
		$State = New-ErgoptiDownloadRetryState 100
		$Waits = foreach ($Number in 1..6) { (Get-ErgoptiDownloadRetry $State @{ received = 0; answered = $true; status = 0; ranges = $true; reason = '' }).delay_ms }
		Assert-Equal $Waits @(2000, 4000, 8000, 16000, 30000, 30000)
	} finally { $ErgoptiDownloadRetryPolicy.max_failures = $Given }
}

Complete-Test
