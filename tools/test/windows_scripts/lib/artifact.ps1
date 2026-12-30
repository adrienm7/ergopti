# tools/test/windows_scripts/lib/artifact.ps1

# ==============================================================================
# MODULE: A Scripted Transfer
# DESCRIPTION:
# The engine Invoke-ErgoptiUpdaterArtifactDownload loads from the script beside
# it, answering what each case planned, and a download with every argument a case
# does not change. Dot-sourced after download.ps1.
# ==============================================================================

$World.Engine = Microsoft.PowerShell.Management\Join-Path $World.Root 'engine.ps1'
Write-Fixture $World.Engine @'
function New-ErgoptiWinHttpAttemptEngine($Parameters, $Answer) {
	$World.Parameters = $Parameters
	$World.Answer = $Answer
	$Made = [pscustomobject]@{ Parameters = $Parameters }
	$Made | Add-Member ScriptMethod GetRemainingBudget {
		$World.Budgets++
		if ($World.Budgets -eq $World.ExpiresAt) { $World.Left = 0 }
		if ($World.Left -le 0) { throw 'The original request budget expired.' }
		return $World.Left
	}
	$Made | Add-Member ScriptMethod GetNativeRemainingBudget { return $World.Left }
	$Made | Add-Member ScriptMethod ObserveCapability { if ($World.NoStack) { throw 'no stack' }; $World.Told.Add('capability'); return @{ sspi = $World.Sspi } }
	$Made | Add-Member ScriptMethod ChildQuiesced { return $World.Quiet }
	$Made | Add-Member ScriptMethod TestFailover { param($Metrics, $Route) return [bool]$Metrics.failover }
	$Made | Add-Member ScriptMethod GetFailureReceipt { param($Metrics, $Destination) return @{ backend = 'winhttp'; stage = 'said of ' + $Destination.AbsolutePath } }
	$Made | Add-Member ScriptMethod InvokeRoute { param($Destination, $Route, $Method, $SendBody, $SendHeaders)
		$Range = @($this.Parameters.headers | ForEach-Object { $_.name + ':' + $_.value }) -join ','
		$World.Told.Add(("$Method $($Destination.AbsoluteUri) $($Route.Kind) $($Route.Endpoint) body:$SendBody headers:$SendHeaders $Range").TrimEnd())
		if ($World.Breaks) { throw 'the stack broke' }
		if ($World.Steps.Count -eq 0) { throw 'The case planned no such request.' }
		$Step = $World.Steps[0]
		$World.Steps.RemoveAt(0)
		[System.IO.File]::WriteAllBytes($this.Parameters.response_path, [byte[]]@())
		return & $Step $this.Parameters.response_path
	}
	return $Made
}
'@
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_winhttp_transport.ps1') { return $World.Engine }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}

$Body = [byte[]](0..99)
$Direct = @{ Kind = 'direct'; Endpoint = ''; Authentication = 'none' }
$Relay = @{ Kind = 'proxy'; Endpoint = 'http://relay.example:8080/'; Authentication = 'current_user_proxy_only' }

<#
.SYNOPSIS
An answer: bytes From to To of the file, with what a case changes of it.
#>
function Send([int]$From = 0, [int]$To = 100, [hashtable]$Change = @{}) {
	return {
		param($Path)
		[byte[]]$Part = @(if ($To -gt $From) { $Body[$From..($To - 1)] })
		[System.IO.File]::WriteAllBytes($Path, $Part)
		$Metrics = @{ completed = $true; failure = ''; status = $(if ($From) { 206 } else { 200 }); delivered = $Part.Length; proxy_answered = $false
			headers = @{ headers = @{ 'content-range' = "bytes $From-99/100" } } }
		foreach ($Key in $Change.Keys) { $Metrics[$Key] = $Change[$Key] }
		return $Metrics
	}.GetNewClosure()
}

<#
.SYNOPSIS
Runs a download of 100 bytes over the planned answers; gives what it returned or said, and its state.
#>
function Invoke-Download([scriptblock[]]$Steps, [hashtable]$Change = @{}, [hashtable]$State = @{}) {
	[Native]::Clear()
	$World.Steps = [Collections.Generic.List[scriptblock]]::new($Steps)
	$World.Told = [Collections.Generic.List[string]]::new()
	$World.Asked = [Collections.Generic.List[string]]::new()
	$World.Left = 50000; $World.Budgets = 0; $World.ExpiresAt = -1; $World.Sspi = $true; $World.Quiet = $true; $World.NoStack = $false; $World.Breaks = $false
	foreach ($Key in $Change.Keys) { $World[$Key] = $Change[$Key] }
	$Given = @{ Destination = [Uri]'https://release.example/a'; NewExe = "$($World.Folder)/out/new.exe"; TimeoutMs = 3000; DeadlineMs = 60000; StartedTick = 900
		AuthenticatedSize = 100; PolicyPath = $Policy; DefaultsPath = $Defaults; ReadEnvironment = { param($Name) $World.Environment.$Name }
		ResolveRoutes = { param($Url, $Left) $World.Asked.Add("$Url $Left"); if ($World.Select) { & $World.Select } else { @{ Ok = $true; Routes = @($World.Routes); MaxRoutes = 3; MaxRedirects = 2; CleanupDebt = $false } } } }
	foreach ($Key in $Change.Keys) { if ($Given.ContainsKey($Key) -or $Key -eq 'OpenDestination') { $Given[$Key] = $Change[$Key] } }
	$State.Stage = 'proxy_resolve'; $State.Reason = 'download'; $State.Receipt = @{}; $State.CleanupDebt = @()
	$Result = @{ size = $null; said = ''; state = $State; file = $null }
	try { $Result.size = Invoke-ErgoptiUpdaterArtifactDownload @Given -State $State } catch { $Result.said = $_.Exception.Message }
	if ([System.IO.File]::Exists($Given.NewExe)) {
		$Result.file = [System.IO.File]::ReadAllBytes($Given.NewExe) -join ','
		[System.IO.File]::Delete($Given.NewExe)
	}
	$Result.captures = @(if ([System.IO.Directory]::Exists("$($World.Folder)/out")) { [System.IO.Directory]::GetDirectories("$($World.Folder)/out") }).Count
	foreach ($Key in @('Select', 'Environment', 'Routes')) { $World[$Key] = $null }
	$World.Routes = $Direct
	return $Result
}
$World.Routes = $Direct
$World.Select = $null
$World.Environment = $null
$Whole = $Body -join ','
