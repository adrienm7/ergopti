# tools/test/windows_scripts/test_ollama_acquisition.ps1

# ==============================================================================
# MODULE: The Ollama Archive as It Is Downloaded
# DESCRIPTION:
# What ollama_managed_acquisition.ps1 makes, signs and lets go around a transfer,
# what it prints for the progress bar, and what it tells when the transfer, the
# file or the time fails. Only the transfer itself is planned by the test.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama_managed_acquisition.ps1')

$Stage = "$ManagedFolder\.stage-$Ticket"

function Get-ErgoptiUpdaterRemainingMilliseconds($Started, $Deadline, $State) {
	$World.Looks++
	Assert-Equal @($Started, $Deadline) @([int64]100, 9000) 'the clock of the operation'
	if ($World.Looks -eq $World.ExpiresAt) { if ($State) { $State.Reason = 'deadline' }; throw 'expired' }
	return 7
}
function Resolve-ErgoptiNativeNetworkRoutes($Url, $Left, $Config, $Environment, $Policy, $Defaults) { $World.Routes += "$Url $Left [$Config] [$Environment] $Policy $Defaults" }
function Invoke-ErgoptiUpdaterArtifactDownload($Url, $NewExe, $Connect, $State, $Resolver, $Deadline, $Started, $Size, $Policy, $Defaults, $ReadEnvironment, $Open) {
	$World.State = $State
	$World.Asked = "$($Url.GetType().Name) $Url $NewExe $Connect $Deadline $Started $Size $Policy $Defaults [$ReadEnvironment]"
	& $Resolver 'https://asked.example/' 55
	return & $World.Transfer $NewExe $Size $State $Open
}
$Whole = {
	param($Path, $Size, $State, $Open)
	$Owner = & $Open $Path $Size
	$World.Owner = $Owner
	$World.Current = & $Owner.is_current $Owner
	$Owner.stream.Write($World.Zip, 0, $World.Zip.Length); $Owner.stream.Dispose()
	return $Size
}

<#
.SYNOPSIS
Downloads the pinned archive; gives the receipt or the failure.
#>
function Get-Archive([scriptblock]$Transfer = $Whole, [hashtable]$Change = @{}) {
	[Spoken]::Clear()
	$World.Transfer = $Transfer; $World.Looks = 0; $World.ExpiresAt = -1; $World.Routes = ''
	foreach ($Key in $Change.Keys) { $World[$Key] = $Change[$Key] }
	$Result = @{ receipt = $null; failure = $null }
	$Source = Open-OllamaReleaseSource 'C:\app\releases.json' $World.Catalogue 'windows-amd64'
	$Source.url = 'https://release.example/a'
	$World.Release = $Source.stream
	try {
		$Result.receipt = Use-Root {
			param($Root)
			$Given = @{ Root = $Root; Source = $Source; Ticket = $Ticket; ConnectTimeoutMs = 300; DeadlineMs = 9000; StartedTick = 100; PolicyPath = 'policy'; DefaultsPath = 'defaults'; ProgressIntervalMs = 5; ReadConfig = { 'config' }; ReadEnvironment = { 'environment' } }
			foreach ($Key in $Change.Keys) { if ($Given.ContainsKey($Key)) { $Given[$Key] = $Change[$Key] } }
			Invoke-OllamaManagedArchiveDownload @Given
		}
	} catch { $Result.failure = $_.Exception } finally { $Source.stream.Dispose() }
	return $Result
}

Test-Case 'the archive lands in a private stage, signed in the journal' {
	New-Disk
	$Run = Get-Archive
	Assert-Equal $Run.failure $null 'the failure'
	$Done = $Run.receipt
	Assert-Equal @($Done.ok, $Done.phase, $Done.ticket, $Done.archive, $Done.bytes, $Done.sha256, $Done.pac_fallback_stage) @($true, 'downloaded', $Ticket, "$Stage\ollama-windows-amd64.zip", [int64]$World.Zip.Length, (Get-Digest $World.Zip), '')
	Assert-Equal @([Drive]::Held) @() 'what stays open'
	Assert-Equal @((Get-WindowsTree $Stage) | ForEach-Object { $_ -creplace '[0-9a-f]{32}', '<token>' }) @('curl.<token>', 'curl.<token>/artifact.bin', 'curl.<token>/headers.bin', 'ollama-windows-amd64.zip')
	Assert-Equal ([Drive]::List($Stage)) $Private
	Assert-Equal $World.Asked "Uri https://release.example/a $Stage\ollama-windows-amd64.zip 300 9000 100 $($World.Zip.Length) policy defaults [ 'environment' ]"
	Assert-Equal $World.Routes "https://asked.example/ 55 [ 'config' ] [ 'environment' ] policy defaults"
	Assert-Equal @($World.Current, ($World.State.OwnedCaptureDirectory -cmatch '\\\.stage-[0-9a-f]{32}\\curl\.[0-9a-f]{32}$')) @($true, $true)
	$Lines = [System.IO.File]::ReadAllText([Drive]::At("$ManagedFolder\.creation-$Ticket.jsonl")).TrimEnd("`n").Split("`n")
	Assert-Equal @($Lines | Select-Object -Skip 1 | ForEach-Object { $Record = $_ | ConvertFrom-Json; "$($Record.kind) $($Record.path -creplace '[0-9a-f]{32}', '<token>')" }) @('stage-intent ', 'stage-owned ', 'directory-intent curl.<token>', 'directory-owned curl.<token>',
		'file-intent curl.<token>/artifact.bin', 'file-owned curl.<token>/artifact.bin', 'file-intent curl.<token>/headers.bin', 'file-owned curl.<token>/headers.bin', 'file-intent ollama-windows-amd64.zip', 'file-owned ollama-windows-amd64.zip')
	Assert-Equal $Done.creation_wal_sha256 (Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At("$ManagedFolder\.creation-$Ticket.jsonl"))))
	$First = ([Spoken]::Out().Split("`n")[0]) | ConvertFrom-Json
	Assert-Equal @($First.phase, $First.creation_wal_identity) @('creation-owned', $Done.creation_wal_identity) 'the journal is told first'
	Assert-Equal @($Done.stage_identity, $Done.archive_identity, ($Done.root_identity -match '^[0-9a-f]{8}:[0-9a-f]{16}$')) @($Done.stage_identity, $World.Owner.identity, $true)
	Assert-Equal (Use-Root { param($Root) Remove-OllamaPartialStage $Root $Ticket $Done.creation_wal_identity $Done.creation_wal_sha256 }).phase 'retired' 'and its journal cleans it'
}

Test-Case 'a request without its limits is refused before anything is made' {
	New-Disk
	foreach ($Change in @{ Ticket = 'x' }, @{ Ticket = "$Ticket`n" }, @{ ConnectTimeoutMs = 0 }, @{ DeadlineMs = 0 }, @{ StartedTick = 0 }, @{ ProgressIntervalMs = 0 }, @{ Source = @{ stream = 'text' } }) {
		$Run = Get-Archive $Whole $Change
		Assert-Equal @($Run.failure.Message, (Get-WindowsTree $ManagedFolder)) @('Managed archive acquisition requires its original source and clock.', @('root-owner.json', 'versions')) (Format-Value $Change)
	}
	$Closed = [System.IO.MemoryStream]::new(); $Closed.Dispose()
	Assert-Equal (Get-Archive $Whole @{ Source = @{ stream = $Closed } }).failure.Message 'Managed archive acquisition requires its original source and clock.'
}

Test-Case 'a disk too small is told as a full disk' {
	New-Disk
	[Drive]::Free = $World.Zip.Length - 1
	$Failure = (Get-Archive).failure
	Assert-Equal @($Failure.Message, $Failure.HResult, $Failure.Data['ollama_failure_stage'], $Failure.Data['ollama_failure_reason']) @('The pinned archive does not fit its private target volume.', -2147024784, 'file_create', 'download')
	Assert-Equal (Get-WindowsTree $ManagedFolder) @('root-owner.json', 'versions')
	[Drive]::Free = $World.Zip.Length
	Assert-Equal (Get-Archive).failure $null
}

Test-Case 'another file than the pinned one is refused, whatever the transfer said' {
	$Words = 'The complete acquired archive differs from its original identity or pin.'
	$Bad = @(
		{ param($Path, $Size, $State, $Open) [void](& $Whole $Path $Size $State $Open); return $Size - 1 }
		{ param($Path, $Size, $State, $Open) $Owner = & $Open $Path $Size; $Bytes = [byte[]]::new($Size); $Owner.stream.Write($Bytes, 0, $Bytes.Length); $Owner.stream.Dispose(); return $Size }
		{ param($Path, $Size, $State, $Open) $Owner = & $Open $Path $Size; $Owner.stream.WriteByte(1); $Owner.stream.Dispose(); return $Size }
		{ param($Path, $Size, $State, $Open) [void](& $Whole $Path $Size $State $Open); $Real = [Drive]::At($Path); [System.IO.File]::Move($Real, "$Real.old"); [System.IO.File]::WriteAllBytes($Real, $World.Zip); return $Size }
		{ param($Path, $Size, $State, $Open) [System.IO.File]::WriteAllBytes([Drive]::At($Path), $World.Zip); return $Size }
	)
	foreach ($Transfer in $Bad) {
		New-Disk
		$Failure = (Get-Archive $Transfer).failure
		Assert-Equal @($Failure.Message, $Failure.Data['ollama_failure_reason'], @([Drive]::Held)) @($Words, 'verify', @()) "$Transfer"
	}
}

Test-Case 'the output is the one archive that was asked for' {
	New-Disk
	foreach ($Transfer in { param($Path, $Size, $State, $Open) & $Open "$Path.x" $Size }, { param($Path, $Size, $State, $Open) & $Open $Path ($Size + 1) }) {
		New-Disk
		Assert-Equal @((Get-Archive $Transfer).failure.Message, @([Drive]::Held)) @('The captured archive output request changed.', @())
	}
}

Test-Case 'an output that is no longer ours says so' {
	foreach ($Lost in 'nothing', 'the file', 'the release') {
		New-Disk
		$World.Lost = $Lost
		[void](Get-Archive {
				param($Path, $Size, $State, $Open)
				$Owner = & $Open $Path $Size
				if ($World.Lost -eq 'the file') { $Owner.identity = 'x' }
				if ($World.Lost -eq 'the release') { $World.Release.Dispose() }
				$World.Current = & $Owner.is_current $Owner
				$Owner.stream.Dispose()
				return $Size
			})
		Assert-Equal $World.Current ($Lost -eq 'nothing') "with $Lost lost"
	}
}

Test-Case 'a transfer that fails leaves the journal and its own words' {
	New-Disk
	$Run = Get-Archive { param($Path, $Size, $State, $Open) $State.Stage = 'connect'; $State.Reason = 'download'; $State.Receipt = @{ backend = 'winhttp' }; throw [TimeoutException]::new('no answer') }
	$Data = $Run.failure.Data
	Assert-Equal @($Run.failure.Message, $Run.failure.GetType().Name, $Data['ollama_failure_stage'], $Data['ollama_failure_reason'], $Data['ollama_network_receipt'], $Data['ollama_creation_receipt'].ticket, $Data.Contains('ollama_cleanup_pending')) @('no answer', 'TimeoutException', 'connect', 'download', @{ backend = 'winhttp' }, $Ticket, $false)
	Assert-Equal @(@([Drive]::Held), [Spoken]::Error()) @(@(), '')
	New-Disk
	Assert-Equal (Get-Archive { throw 'x' }).failure.Data.Contains('ollama_network_receipt') $false 'no network receipt is invented'
}

Test-Case 'time that runs out stops it at each step' {
	New-Disk
	[void](Get-Archive)
	$Looks = $World.Looks
	Assert-Equal $Looks 4 'how often the time is looked at'
	foreach ($At in 1..$Looks) {
		New-Disk
		$Run = Get-Archive $Whole @{ ExpiresAt = $At }
		Assert-Equal @($Run.receipt, $Run.failure.Message, @([Drive]::Held)) @($null, 'expired', @()) "look $At"
		Assert-Equal $Run.failure.Data.Contains('ollama_creation_receipt') ($At -gt 1) "what can be cleaned at look $At"
	}
}

Test-Case 'a folder Windows does not let go is a failure of its own, or added to the first' {
	foreach ($Pair in @('\curl.', 'Archive capture retains exact directory close debt.'), @(".stage-$Ticket", 'Archive acquisition retains exact stage close debt.')) {
		New-Disk
		$World.Ending = $Pair[0]
		$Refuse = { $Name = if ($World.Ending -eq '\curl.') { [System.IO.Path]::GetFileName($World.State.OwnedCaptureDirectory.Replace('\', '/')) } else { $World.Ending }; [Drive]::Refuse('close', $Name, 1, 6) }
		$Failure = (Get-Archive { param($Path, $Size, $State, $Open) & $Refuse; & $Whole $Path $Size $State $Open }).failure
		Assert-Equal @($Failure.Message, $Failure.Data['ollama_creation_receipt'].ticket) @($Pair[1], $Ticket)
		New-Disk
		$Failure = (Get-Archive { & $Refuse; throw 'first' }).failure
		Assert-Equal @($Failure.Message, $Failure.Data['ollama_cleanup_pending'], [Spoken]::Error().Trim()) @('first', $true, 'Archive cleanup retains exact physical debt.')
	}
}

# The table the watcher reads once at each look: a busy host can take long to give it a turn,
# so a test waits for its looks and never for a time.
Add-Doubles @'
public class WatchedTransfer : System.Collections.Hashtable {
	int looks;
	public int Looks { get { return System.Threading.Volatile.Read(ref looks); } }
	public WatchedTransfer(long held) { base["held"] = held; }
	public override object this[object key] {
		get { System.Threading.Interlocked.Increment(ref looks); return base[key]; }
		set { base[key] = value; }
	}
}
'@
$MostWaitMs = 60000

<#
.SYNOPSIS
Waits until the watcher has read the capture as it is now, from start to end.
#>
function Wait-Look {
	# The first look may have read the size before the last change.
	$Seen = $World.Watched.Looks + 2
	if (-not [System.Threading.SpinWait]::SpinUntil([Func[bool]] { $World.Watched.Looks -ge $Seen }, $MostWaitMs)) { throw 'The watcher looks no more.' }
}

<#
.SYNOPSIS
Watches a capture while it takes each size in turn; gives the lines printed.
#>
function Watch-Progress([int[]]$Sizes, [int64]$Held = 0) {
	$Writer = [System.IO.StringWriter]::new()
	Write-WindowsFile 'C:\capture.bin' ''
	$World.Watched = [WatchedTransfer]::new($Held)
	$Watcher = Start-OllamaArchiveProgress 'C:\capture.bin' 200 5 $Writer $World.Watched
	try {
		Wait-Look
		foreach ($Size in $Sizes) { [System.IO.File]::WriteAllBytes([Drive]::At('C:\capture.bin'), [byte[]]::new($Size)); Wait-Look }
	} finally { Stop-OllamaArchiveProgress $Watcher }
	return ,@($Writer.ToString().Trim().Split("`n") | ForEach-Object { $_.Trim() })
}

Test-Case 'the bar moves by whole percents, up only, and to the end' {
	New-Disk
	$Line = { param($Bytes) '{"phase":"transfer","bytes":' + $Bytes + ',"total":200}' }
	Assert-Equal (Watch-Progress 1, 3, 100, 50, 200) @((& $Line 0), (& $Line 3), (& $Line 100), (& $Line 200)) 'half a percent and a step back print nothing'
	Assert-Equal (Watch-Progress 50 100) @((& $Line 100), (& $Line 150)) 'the bytes already kept count'
	Assert-Equal (Watch-Progress 250) @((& $Line 0), (& $Line 250))
	Assert-Equal (Watch-Progress 250, 400).Count 2 'never past one hundred percent'
}

Test-Case 'a bar that breaks is told, and never the failure of the download' {
	New-Disk
	Stop-OllamaArchiveProgress $null
	foreach ($Given in @('capture.bin', 1, 1), @('C:\capture.bin', 0, 1), @('C:\capture.bin', 1, 0)) { Assert-Refused { Start-OllamaArchiveProgress $Given[0] $Given[1] $Given[2] ([System.IO.StringWriter]::new()) } 'Archive progress requires its capture, pinned size and interval.' }
	Assert-Refused { Start-OllamaArchiveProgress 'C:\capture.bin' 1 1 $null } 'Archive progress requires its capture, pinned size and interval.'
	[Spoken]::Clear()
	$Watcher = Start-OllamaArchiveProgress 'C:\absent.bin' 200 5 ([System.IO.StringWriter]::new())
	Stop-OllamaArchiveProgress $Watcher
	Assert-Equal ([Spoken]::Error() -match '^Archive progress watcher stopped: .*The archive capture is missing\.') $true ([Spoken]::Error())
}

Complete-Test
