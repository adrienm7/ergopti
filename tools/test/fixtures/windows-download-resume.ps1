# tools/test/fixtures/windows-download-resume.ps1
# Controls of the Windows artifact download over a scripted transfer engine:
# see test-windows-download-resume.cjs, which runs them.
param(
	[Parameter(Mandatory = $true)][string]$Vendor,
	[Parameter(Mandatory = $true)][string]$Work,
	[Parameter(Mandatory = $true)][string]$Network,
	[Parameter(Mandatory = $true)][string]$Vectors,
	[Parameter(Mandatory = $true)][string]$Defaults
)
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'

# The native clock and folder call, on any system: the shipped ones are a Windows DLL.
Add-Type -TypeDefinition @'
public static class ErgoptiUpdaterMonotonicClock {
	static readonly System.Diagnostics.Stopwatch Clock = System.Diagnostics.Stopwatch.StartNew();
	public static ulong GetTickCount64() { return (ulong)Clock.ElapsedMilliseconds + 1; }
	public static bool CreateDirectoryW(string path, System.IntPtr security) {
		System.IO.Directory.CreateDirectory(path); return true;
	}
}
'@
# The scripted engine stands where the script loads the WinHTTP one.
[IO.File]::WriteAllText((Join-Path $Work 'ergopti_winhttp_transport.ps1'), @'
function New-ErgoptiWinHttpAttemptEngine($Parameters, $Answer) {
	$Engine = [pscustomobject]@{ Parameters = $Parameters }
	$Engine | Add-Member ScriptMethod GetRemainingBudget { return [int](60000 - [ErgoptiUpdaterMonotonicClock]::GetTickCount64()) }
	$Engine | Add-Member ScriptMethod GetNativeRemainingBudget { return $this.GetRemainingBudget() }
	$Engine | Add-Member ScriptMethod ObserveCapability { return @{ sspi = $true } }
	$Engine | Add-Member ScriptMethod ChildQuiesced { return $true }
	$Engine | Add-Member ScriptMethod TestFailover { param($Metrics, $Route) return $false }
	$Engine | Add-Member ScriptMethod GetFailureReceipt { param($Metrics, $Destination)
		return @{ backend = 'winhttp'; stage = 'connect'; failure_provenance = 'verified' } }
	$Engine | Add-Member ScriptMethod InvokeRoute { param($Destination, $Route, $Method, $SendBody, $SendHeaders)
		$Range = @($this.Parameters.headers | Where-Object { $_.name -ceq 'Range' })
		$Offset = if ($SendHeaders -and $Range.Count) { [int]($Range[0].value -replace '^bytes=(\d+)-$', '$1') } else { 0 }
		$global:Requests.Add([string]$Destination.AbsolutePath + '@' + $Offset)
		$Step = $global:Steps[[Math]::Min($global:Requests.Count, $global:Steps.Count) - 1]
		return & $Step $Offset $this.Parameters.response_path
	}
	return $Engine
}
'@)
Copy-Item (Join-Path $Vendor 'ergopti_updater_download.ps1') $Work
. (Join-Path $Work 'ergopti_updater_download.ps1')
# The shipped route functions alone: loading the file whole needs its Windows DLLs.
$Tree = [Management.Automation.Language.Parser]::ParseFile((Join-Path $Vendor 'ergopti_network_routes.ps1'), [ref]$null, [ref]$null)
foreach ($Function in $Tree.EndBlock.Statements) {
	if ($Function -is [Management.Automation.Language.FunctionDefinitionAst]) { . ([scriptblock]::Create($Function.Extent.Text)) }
}

$Passed = 0
function Require([bool]$Condition, [string]$Message) { if (-not $Condition) { throw ('CONTROL FAILED: ' + $Message) } }
function Pass { $script:Passed++ }

# ── 1. The policy copy and the shared corpus ────────────────────────────────

$Shipped = Get-Content (Join-Path $Network 'download_retry.json') -Raw | ConvertFrom-Json
Require ($ErgoptiDownloadRetryPolicy.max_failures -eq $Shipped.max_failures_without_progress) 'max_failures differs from the shared file'
foreach ($Name in @('max_attempts', 'first_delay_ms', 'max_delay_ms')) {
	Require ($ErgoptiDownloadRetryPolicy[$Name] -eq $Shipped.$Name) ($Name + ' differs from the shared file')
}
foreach ($Name in @('http_statuses', 'refused_reasons')) {
	Require (($ErgoptiDownloadRetryPolicy[$Name] -join ',') -ceq ($Shipped.$Name -join ',')) ($Name + ' differs from the shared file')
}
Pass
$Corpus = Get-Content $Vectors -Raw | ConvertFrom-Json
Require ($Corpus.cases.Count -gt 5) 'the shared corpus is empty'
foreach ($Case in $Corpus.cases) {
	$State = New-ErgoptiDownloadRetryState $Corpus.total
	for ($Index = 0; $Index -lt $Case.failures.Count; $Index++) {
		$Given = $Case.failures[$Index]
		$Answer = Get-ErgoptiDownloadRetry $State @{ received = $Given.received; answered = $Given.answered;
			status = [int]$Given.status; ranges = ($null -eq $Given.ranges -or $Given.ranges); reason = [string]$Given.reason }
		$Expected = $Case.answers[$Index]
		$Said = if ($null -eq $Answer) { 'give up' } else { '' + $Answer.delay_ms + '@' + $Answer.offset }
		$Wanted = if ($null -eq $Expected) { 'give up' } else { '' + $Expected.delay_ms + '@' + $Expected.offset }
		Require ($Said -ceq $Wanted) ($Case.name + ', failure ' + ($Index + 1) + ': ' + $Said + ' instead of ' + $Wanted)
	}
	Pass
}

# ── 2. The download itself ──────────────────────────────────────────────────

$ErgoptiDownloadRetryPolicy.first_delay_ms = 1
$ErgoptiDownloadRetryPolicy.max_delay_ms = 2
$Body = [byte[]](0..2999 | ForEach-Object { $_ * 7 % 251 })
# Answers one request with bytes $Offset..$End of the file, cut when $Cut is set.
function Send([string]$Path, [int]$Status, [int]$Offset, [int]$End, [bool]$Cut, [hashtable]$Headers = @{}) {
	[byte[]]$Part = [byte[]]::new($End - $Offset)
	[Array]::Copy($Body, $Offset, $Part, 0, $Part.Length)
	[IO.File]::WriteAllBytes($Path, $Part)
	return @{ completed = -not $Cut; failure = $(if ($Cut) { 'network' } else { '' }); status = $Status; delivered = $Part.Length;
		proxy_answered = $false; proxy_used = $false; headers = @{ status = $Status; headers = $Headers } }
}
function Rest([string]$Path, [int]$Offset, [int]$End, [bool]$Cut) {
	return Send $Path 206 $Offset $End $Cut @{ 'content-range' = 'bytes ' + $Offset + '-2999/3000' }
}
$Whole = { param($Offset, $Path) Send $Path 200 0 3000 $false }
$Cut = { param($Offset, $Path) Send $Path 200 0 1000 $true }
$Continue = { param($Offset, $Path) Rest $Path $Offset 3000 $false }
$Short = { param($Offset, $Path) Send $Path 200 0 1000 $false }
$Silent = { param($Offset, $Path) $Nothing = Send $Path 0 0 0 $true; $Nothing.failure = 'connect'; return $Nothing }
$Cases = @(
	@{ name = 'a cut stream continues where it stopped'; steps = @($Cut, $Continue); asked = '/a@0 /a@1000'; ok = $true },
	@{ name = 'a body shorter than announced continues too'; steps = @($Short, $Continue); asked = '/a@0 /a@1000'; ok = $true },
	@{ name = 'each new cut continues further'; steps = @($Cut, { param($Offset, $Path) Rest $Path $Offset 1500 $true }, $Continue)
		asked = '/a@0 /a@1000 /a@1500'; ok = $true },
	@{ name = 'a proxy that drops the range sends the whole file'; steps = @($Cut, $Whole); asked = '/a@0 /a@1000'; ok = $true },
	@{ name = 'another part than the one asked for is not kept'
		steps = @($Cut, { param($Offset, $Path) Send $Path 206 0 3000 $false @{ 'content-range' = 'bytes 0-2999/3000' } }, $Whole)
		asked = '/a@0 /a@1000 /a@0'; ok = $true },
	@{ name = 'a busy page never enters the file'; steps = @($Cut, { param($Offset, $Path) Send $Path 503 0 40 $false }, $Continue)
		asked = '/a@0 /a@1000 /a@1000'; ok = $true },
	@{ name = 'the network lost after a cut is waited for'; steps = @($Cut, $Silent, $Continue); asked = '/a@0 /a@1000 /a@1000'; ok = $true },
	@{ name = 'each attempt starts from the first address'
		steps = @({ param($Offset, $Path) Send $Path 302 0 0 $false @{ location = 'https://files.example/s1' } }, $Cut,
			{ param($Offset, $Path) Send $Path 302 0 0 $false @{ location = 'https://files.example/s2' } }, $Continue)
		asked = '/a@0 /s1@0 /a@1000 /s2@1000'; ok = $true },
	@{ name = 'no answer at all is told at once'; steps = @($Silent); asked = '/a@0'; ok = $false },
	@{ name = 'a refusal is told at once'; steps = @({ param($Offset, $Path) Send $Path 404 0 40 $false }); asked = '/a@0'; ok = $false },
	@{ name = 'a full disk is told at once'
		steps = @({ param($Offset, $Path) $Full = Send $Path 200 0 1000 $true; $Full.failure = 'file_write'; return $Full }); asked = '/a@0'; ok = $false },
	@{ name = 'a stream that brings nothing new is given up on'; steps = @($Cut, { param($Offset, $Path) Rest $Path $Offset $Offset $true })
		asked = '/a@0 /a@1000 /a@1000 /a@1000 /a@1000'; ok = $false }
)
foreach ($Case in $Cases) {
	$global:Requests = [Collections.Generic.List[string]]::new()
	$global:Steps = $Case.steps
	$Target = Join-Path $Work ('out/' + [Guid]::NewGuid().ToString('N') + '.bin')
	$State = @{ Stage = 'proxy_resolve'; Reason = 'download'; Receipt = @{}; CleanupDebt = @(); Transfer = @{ held = 0 } }
	$Resolver = { param($Destination, $Budget)
		@{ Ok = $true; Routes = @(@{ Kind = 'direct'; Endpoint = ''; Authentication = 'none' }); MaxRoutes = 4; MaxRedirects = 3; CleanupDebt = $false } }
	$Failure = $null
	try {
		$Size = Invoke-ErgoptiUpdaterArtifactDownload ([Uri]'https://release.example/a') $Target 3000 $State $Resolver 50000 `
			([ErgoptiUpdaterMonotonicClock]::GetTickCount64()) 3000 (Join-Path $Network 'proxy_policy.json') $Defaults { param($Variable) '' }
	} catch { $Failure = $_ }
	$Reason = if ($null -ne $Failure) { [string]$Failure + ' ' + $Failure.ScriptStackTrace } else { 'accepted' }
	Require (($null -eq $Failure) -eq $Case.ok) ($Case.name + ': ' + $Reason)
	Require (($global:Requests -join ' ') -ceq $Case.asked) ($Case.name + ': asked ' + ($global:Requests -join ' '))
	if ($Case.ok) {
		Require ($Size -eq 3000) ($Case.name + ': size ' + $Size)
		$Written = [IO.File]::ReadAllBytes($Target)
		Require (($Written -join ',') -ceq ($Body -join ',')) ($Case.name + ': the file differs')
	}
	Require (@(Get-ChildItem (Join-Path $Work 'out') -Directory).Count -eq 0) ($Case.name + ': the capture folder remains')
	Require ($State.CleanupDebt.Count -eq 0) ($Case.name + ': a cleanup is owed')
	Pass
}
[Console]::Out.WriteLine('WINDOWS_DOWNLOAD_RESUME:' + $Passed)
