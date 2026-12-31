# tools/test/windows_scripts/test_ollama_acquisition_corners.ps1

# ==============================================================================
# MODULE: The Smallest Ollama Download
# DESCRIPTION:
# ollama_managed_acquisition.ps1 with limits of one, the files it keeps on the
# disk before it trusts them, and the last steps of the progress bar.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama_managed_acquisition.ps1')
Add-Doubles 'public class Told : System.IO.StringWriter { public int Flushes; public override void Flush() { Flushes++; } }'

function Get-ErgoptiUpdaterRemainingMilliseconds($Started, $Deadline, $State) { $World.Looks++; if ($World.Looks -eq $World.ExpiresAt) { throw 'expired' }; return 7 }
function Resolve-ErgoptiNativeNetworkRoutes { }
function Invoke-ErgoptiUpdaterArtifactDownload($Url, $NewExe, $Connect, $State, $Resolver, $Deadline, $Started, $Size, $Policy, $Defaults, $ReadEnvironment, $Open) {
	$World.State = $State
	$World.Given = "$($State.NativeCleanupDebt) $($State.Transfer.held) $($State.CleanupDebt.Count) [$($State.PacFallbackStage)]"
	& $World.During
	$Owner = & $Open $NewExe $Size
	$Owner.stream.Write($World.Zip, 0, $World.Zip.Length); $Owner.stream.Dispose()
	return $Size
}

<#
.SYNOPSIS
Downloads the pinned archive, with these limits; gives the receipt or the failure.
#>
function Get-Archive([scriptblock]$During = { }, [int]$Limit = 1) {
	New-Disk; [Spoken]::Clear()
	$World.During = $During; $World.Looks = 0; $World.ExpiresAt = -1
	$Source = Open-OllamaReleaseSource 'C:\app\releases.json' $World.Catalogue 'windows-amd64'
	$Source.url = 'https://release.example/a'
	try { $Done = Use-Root { param($Root) Invoke-OllamaManagedArchiveDownload $Root $Source $Ticket $Limit $Limit $Limit 'policy' 'defaults' $Limit }; return $Done } catch { return $_.Exception } finally { $Source.stream.Dispose() }
}

Test-Case 'one is a limit, and the capture is on the disk before its download' {
	$Done = Get-Archive
	Assert-Equal $Done.phase 'downloaded'
	$Calls = @([Drive]::Calls | ForEach-Object { $_ -creplace '[0-9a-f]{32}', '<token>' } | Where-Object { $_ -match '\\curl\.<token>' })
	$Capture = "$ManagedFolder\.stage-<token>\curl.<token>"
	Assert-Equal $Calls @("make protected $Capture", "hold folder $Capture", "create $Capture\artifact.bin", "keep $Capture\artifact.bin", "create $Capture\headers.bin", "keep $Capture\headers.bin", "close $Capture")
	Assert-Equal @([Drive]::Calls -ccontains "lease folder $ManagedFolder\.stage-$Ticket") @($true) 'the stage is held as what will be moved'
	Assert-Equal $World.Given 'False 0 0 []' 'the transfer starts with nothing owed and nothing kept'
}

Test-Case 'the bar ends with the download' {
	[void](Get-Archive)
	$Before = [Spoken]::Out()
	[System.IO.File]::WriteAllBytes([Drive]::At("$($World.State.OwnedCaptureDirectory)\artifact.bin"), [byte[]]::new($World.Zip.Length))
	[System.Threading.Thread]::Sleep(60)
	Assert-Equal ([Spoken]::Out()) $Before
}

Test-Case 'the first thing that went wrong is the one told' {
	$Said = Get-Archive { $World.ExpiresAt = $World.Looks + 1; throw 'first' }
	Assert-Equal @($Said.Message, $Said.Data.Contains('ollama_cleanup_pending'), [Spoken]::Error()) @('first', $false, '') 'time that runs out after a failure is no second one'
	$Said = Get-Archive { [Drive]::Refuse('close', [System.IO.Path]::GetFileName($World.State.OwnedCaptureDirectory.Replace('\', '/')), 1, 6); [Drive]::Refuse('close', ".stage-$Ticket", 1, 6) }
	Assert-Equal $Said.Message 'Archive capture retains exact directory close debt.'
}

<#
.SYNOPSIS
Watches a capture of 200 bytes while it takes these lengths; gives the writer.
#>
function Watch-Lengths([int[]]$Lengths, [int64]$Total = 200) {
	$Writer = [Told]::new()
	Write-WindowsFile 'C:\capture.bin' ''
	$World.Watcher = Start-OllamaArchiveProgress 'C:\capture.bin' $Total 1 $Writer
	try { foreach ($Length in @(0) + $Lengths) { [System.IO.File]::WriteAllBytes([Drive]::At('C:\capture.bin'), [byte[]]::new($Length)); [System.Threading.Thread]::Sleep(60) } } finally { Stop-OllamaArchiveProgress $World.Watcher }
	return $Writer
}
$Bytes = { param($Writer) @($Writer.ToString().Trim().Split("`n") | ForEach-Object { ($_ | ConvertFrom-Json).bytes }) }

Test-Case 'the last percent is told once, and only at the end' {
	New-Disk
	Assert-Equal (& $Bytes (Watch-Lengths 199, 200, 250)) @(0, 199, 200)
	Assert-Equal (& $Bytes (Watch-Lengths 1 1)) @(0, 1) 'a file of one byte'
}

Test-Case 'each line is given at once, and nothing is kept of the watch' {
	New-Disk
	Assert-Equal (Watch-Lengths 100).Flushes 2
	$Said = ''; try { [void]$World.Watcher.shell.AddScript('1') } catch { $Said = $_.Exception.InnerException.GetType().Name }
	Assert-Equal @($Said, $World.Watcher.stop.SafeWaitHandle.IsClosed) @('PSObjectDisposedException', $true)
}

$Unproved = 'Archive refusal cannot prove its final creation journal image.'
$Owed = 'Archive cleanup retains exact physical debt.'

Test-Case 'a journal that cannot be read again is said, beside the first failure' {
	$Said = Get-Archive { [Drive]::Refuse('digest', '.jsonl', -1, 0); throw 'first' }
	Assert-Equal @($Said.Message, $Said.Data.Contains('ollama_creation_receipt'), @([Spoken]::Error().Trim().Split("`n") | ForEach-Object { $_.Trim() })) @('first', $false, @($Unproved, $Owed))
	# Read for the receipt, then once more when all is closed.
	$Said = Get-Archive { [Drive]::Refuse('digest', '.jsonl', -1, 0, 2) }
	Assert-Equal @(($Said.Message -match 'It cannot be read'), $Said.Data.Contains('ollama_creation_receipt')) @($true, $false) 'a whole download is no success then'
}

Test-Case 'a journal that breaks as it is closed is told, unless something else came first' {
	$Break = { [Drive]::Refuse('break', '.jsonl', 1, 0) }
	Assert-Equal ((Get-Archive $Break).Message -match 'It broke while it was closed') $true
	$Said = Get-Archive { & $Break; [Drive]::Refuse('close', [System.IO.Path]::GetFileName($World.State.OwnedCaptureDirectory.Replace('\', '/')), 1, 6) }
	Assert-Equal $Said.Message 'Archive capture retains exact directory close debt.'
	$Said = Get-Archive { [Drive]::Refuse('digest', '.jsonl', -1, 0, 2); & $Break; [Drive]::Refuse('close', [System.IO.Path]::GetFileName($World.State.OwnedCaptureDirectory.Replace('\', '/')), 1, 6) }
	Assert-Equal ($Said.Message -match 'It cannot be read') $true
}

Test-Case 'a machine that opens no more runspace has no bar, and is told why' {
	$Shell = 'System.Management.Automation.PowerShell'
	Update-TypeData -TypeName $Shell -MemberType ScriptMethod -MemberName BeginInvoke -Value { $World.Shell = $this; throw 'no runspace' }
	$Said = 'started'
	try { [void](Start-OllamaArchiveProgress 'C:\capture.bin' 1 1 ([System.IO.StringWriter]::new())) } catch { $Said = $_.Exception.InnerException.Message } finally { Remove-TypeData -TypeName $Shell }
	Assert-Equal $Said 'no runspace'
	$After = ''; try { [void]$World.Shell.AddScript('1') } catch { $After = $_.Exception.InnerException.GetType().Name }
	Assert-Equal $After 'PSObjectDisposedException' 'what was made for it is let go'
}

Complete-Test
