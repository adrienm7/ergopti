# tools/test/windows_scripts/test_ollama_files_debts.ps1

# ==============================================================================
# MODULE: What Windows Does Not Let Go of Ollama
# DESCRIPTION:
# ollama_managed_files.ps1 when a folder or a file does not close, cannot be read
# or written, or comes back once it was erased: each is told by its own words, and
# never taken for a success.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

$Stage = "$ManagedFolder\.stage-$Ticket"
# The functions under test have a $Stage of their own.
$World.Stage = $Stage

<#
.SYNOPSIS
Runs a body over a fresh stage, whose receipt is in $World.Receipt; gives what it refused with, the last words first.
#>
function Get-Refusal([scriptblock]$Body, [scriptblock]$Before = { }) {
	New-Disk
	$World.Receipt = New-Stage
	[Spoken]::Clear()
	. $Before
	$Said = 'done'
	try { [void](Use-Root $Body) } catch { $Said = $_.Exception.GetBaseException().Message }
	[Drive]::Held.Clear()
	return "$Said|$([Spoken]::Error().Trim())"
}
$Open = { param($Root) Open-OllamaPreparedStage $Root $Ticket $World.Receipt.stage_identity $World.Receipt.manifest_sha256 }
$Partial = { param($Root) Remove-OllamaPartialStage $Root $Ticket $World.Receipt.creation_wal_identity $World.Receipt.creation_wal_sha256 }
$Remove = { param($Root) Remove-OllamaPreparedStage $Root $Ticket $World.Receipt.stage_identity $World.Receipt.manifest_sha256 }
$Publish = { param($Root) $Stage1 = & $Open $Root; try { Publish-OllamaPreparedStage $Root $Stage1 } finally { Close-OllamaPreparedStage $Stage1 } }
$Stuck = { param($Ending, $Times = 1) [Drive]::Refuse('close', $Ending, $Times, 6) }

Test-Case 'a stage that is refused names each folder that stays open' {
	$Changed = { [System.IO.File]::WriteAllText([Drive]::At("$Stage\notes.txt"), 'more') }
	$Words = 'A prepared runtime file changed before publication.'
	Assert-Equal (Get-Refusal $Open $Changed) "$Words|"
	Assert-Equal (Get-Refusal $Open { . $Changed; & $Stuck '\runners' }) "$Words|Prepared child directory refusal retains close debt."
	Assert-Equal (Get-Refusal $Open { . $Changed; & $Stuck ".stage-$Ticket" }) "$Words|Prepared stage refusal retains a directory close debt."
	$Foreign = { Write-WindowsFile "$Stage\extra" '' }
	$Words = 'A foreign file entered the held owned inventory.'
	Assert-Equal (Get-Refusal $Partial $Foreign) "$Words|"
	Assert-Equal (Get-Refusal $Partial { . $Foreign; & $Stuck '\runners' }) "$Words|Partial cleanup retains child directory close debt."
	Assert-Equal (Get-Refusal $Partial { . $Foreign; & $Stuck ".stage-$Ticket" }) "$Words|Partial cleanup retains stage close debt."
}

Test-Case 'a file or a folder that does not close stops what follows' {
	Assert-Equal (Get-Refusal $Publish { & $Stuck '\notes.txt' }) 'An exact prepared file retains physical close debt.|'
	Assert-Equal (Get-Refusal $Publish { & $Stuck '\runners' }) 'An exact prepared child directory retains close debt.|'
	Assert-Equal (Get-Refusal { param($Root) Close-OllamaPreparedStage (& $Open $Root) } { & $Stuck ".stage-$Ticket" }) 'The exact prepared stage handle retains close debt.|'
	Assert-Equal (Get-Refusal $Partial { & $Stuck '\runners' }) 'Partial child directory retains physical close debt.|'
	Assert-Equal (Get-Refusal $Partial { & $Stuck ".stage-$Ticket" }) 'Partial stage retains physical close debt.|'
	Assert-Equal (Get-Refusal $Remove { & $Stuck '\runners' }) 'An exact retired child directory retains close debt.|'
}

Test-Case 'a stage that comes back once it was erased is no clean end' {
	foreach ($Row in @($Partial, 'Partial stage still retains physical deletion debt.', '.creation'), @($Remove, 'The exact marked directory still retains physical cleanup debt.', '.cleanup')) {
		Assert-Equal (Get-Refusal $Row[0] { [Drive]::Before = "close $Stage"; [Drive]::Meanwhile = { [void][System.IO.Directory]::CreateDirectory([Drive]::At($World.Stage)) } }) "$($Row[1])|"
		Assert-Equal @((Get-WindowsTree $ManagedFolder) | Where-Object { $_.StartsWith($Row[2]) }).Count 1 'its journal stays'
	}
}

<#
.SYNOPSIS
Prepares a stage on a new disk after a body changed what Windows allows; gives the refusal and what stays open.
#>
function Get-Preparation([scriptblock]$Before) {
	New-Disk
	. $Before
	$Said = 'done'; $Data = $null
	try { [void](New-Stage) } catch { $Said = $_.Exception.GetBaseException().Message; $Data = $_.Exception.Data }
	$World.Owed = $null -ne $Data -and $Data.Contains('ollama_creation_receipt')
	return @($Said, @([Drive]::Held), [Spoken]::Error().Trim())
}

Test-Case 'a stage that cannot be made leaves nothing open' {
	$Full = [System.ComponentModel.Win32Exception]::new(112).Message
	Assert-Equal (Get-Preparation { [Drive]::Refuse('write', '.jsonl', 1, 112) }) @($Full, @(), '') 'its journal'
	Assert-Equal (Get-Preparation { [Drive]::Before = "create $Stage\notes.txt"; [Drive]::Meanwhile = { [Drive]::Refuse('write', '.jsonl', 1, 112) } }) @($Full, @(), '') 'the line of a file'
	Assert-Equal $World.Owed $true 'what was made is told'
	Assert-Equal (Get-Preparation { [Drive]::Refuse('write', 'notes.txt', 1, 112); [Drive]::Refuse('write', 'ollama.exe', 1, 112); [Drive]::Refuse('digest', '.jsonl', 1, 0) }) @($Full, @(), 'Preparation refusal cannot prove its final creation journal image.')
	Assert-Equal $World.Owed $false
	foreach ($Row in @('\runners', 'The exact prepared child directory retains close debt.'), @(".stage-$Ticket", 'The exact prepared directory retains handle close debt.')) { Assert-Equal (Get-Preparation { & $Stuck $Row[0] })[0] $Row[1] }
}

Test-Case 'an erasure cut twice tells the second cut' {
	Assert-Equal (Get-Refusal $Remove { [Drive]::Refuse('erase', 'notes.txt', 1, 32) }) "$([System.ComponentModel.Win32Exception]::new(32).Message)|"
	[Spoken]::Clear(); [Drive]::Refuse('erase', 'notes.txt', 1, 5)
	$Said = ''; try { [void](Use-Root $Remove) } catch { $Said = $_.Exception.GetBaseException().Message }
	Assert-Equal @($Said, @([Drive]::Held)) @([System.ComponentModel.Win32Exception]::new(5).Message, @())
	$Kept = Use-Root { param($Root) Open-OllamaPreparedStage $Root $Ticket $World.Receipt.stage_identity $World.Receipt.manifest_sha256 $true }
	Close-OllamaPreparedStage $Kept
	Assert-Equal @([Drive]::Held) @() 'its journal is let go with it'
	Assert-Equal (Use-Root $Remove).phase 'retired'
	Assert-Equal @((Use-Root $Remove).ok, (Use-Root $Remove).phase) @($true, 'retired') 'and once more changes nothing'
}

<#
.SYNOPSIS
Runs the program; gives its status and the last line it printed.
#>
function Invoke-Last([string]$Action, [hashtable]$Change = @{}) {
	[Spoken]::Clear()
	$Given = @{ Action = $Action; ManagedRoot = $ManagedFolder; CataloguePath = 'C:\app\releases.json'; CatalogueSha256 = $World.Catalogue; AssetId = 'windows-amd64'; ArchivePath = 'C:\Profiles\me\Downloads\archive.zip'; TicketId = $Ticket }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	try { [void](& $Files @Given) } catch { $World.Loose = $_.Exception.Message }
	$World.Kept = @([Drive]::Held); [Drive]::Held.Clear()
	return @{ code = $LASTEXITCODE; lines = @([Spoken]::Out().Substring(1).Trim().Split("`n") | ForEach-Object { $_ | ConvertFrom-Json }) }
}

Test-Case 'the program tells a version it published though it could not end well' {
	New-Disk
	$Receipt = New-Stage
	$Given = @{ StageIdentity = $Receipt.stage_identity; ManifestSha256 = $Receipt.manifest_sha256 }
	[Drive]::Refuse('close', $ManagedFolder, 1, 6)
	$Run = Invoke-Last 'publish' $Given
	Assert-Equal @($Run.code, $Run.lines.Count, $Run.lines[0].phase, $Run.lines[0].publication_receipt.renamed, $Run.lines[0].publication_receipt.stage_identity) @(1, 1, 'refused', $true, $Receipt.stage_identity)
	$Target = $Run.lines[0].publication_receipt.version_path
	Assert-Equal (Invoke-Last 'inspect').lines[0].phase 'published'
	New-Disk
	$Receipt = New-Stage
	[Drive]::Refuse('close', $Target, 1, 6)
	$Run = Invoke-Last 'publish' @{ StageIdentity = $Receipt.stage_identity; ManifestSha256 = $Receipt.manifest_sha256 }
	Assert-Equal @($Run.code, $Run.lines.Count, $Run.lines[0].phase, $Run.lines[0].publication_receipt.renamed) @(1, 1, 'refused', $true) 'nor is it called published while its folder stays open'
}

Test-Case 'the program lets go of the release it refused' {
	New-Disk
	[void](New-Version)
	$Folder = [System.IO.Directory]::GetDirectories([Drive]::At("$ManagedFolder\versions"))[0]
	[System.IO.File]::AppendAllText("$Folder/notes.txt", 'more')
	$Run = Invoke-Last 'inspect'
	Assert-Equal @($Run.code, $Run.lines[0].error, $World.Kept) @(1, 'A prepared runtime file changed before publication.', @())
}

Test-Case 'the program says yes when there is nothing left to do' {
	New-Disk
	$Id = Use-Root { param($Root) $Root.identity }
	foreach ($Row in @('cleanup', @{ StageIdentity = '00000000:0000000000000000'; ManifestSha256 = '0' * 64 }), @('retire_runtime', @{ RootIdentity = $Id; RuntimeTicket = 'f' * 32 })) { $Run = Invoke-Last $Row[0] $Row[1]; Assert-Equal @($Run.code, $Run.lines[0].ok, $Run.lines[0].phase) @(0, $true, 'retired') $Row[0] }
}

Test-Case 'what the program prints is text that refuses what is none' {
	New-Disk
	('Console' -as [type])::OutputEncoding = $null
	[void](Invoke-Last 'inspect')
	$Encoding = ('Console' -as [type])::OutputEncoding
	Assert-Equal @($Encoding.WebName, $Encoding.GetPreamble().Length) @('utf-8', 0)
	$Said = ''; try { [void]$Encoding.GetString([byte[]](0xff)) } catch { $Said = $_.Exception.InnerException.GetType().Name }
	Assert-Equal $Said 'DecoderFallbackException'
}

Test-Case 'an earlier version that is kept names what stays open, and only that' {
	foreach ($Stays in $false, $true) {
		New-Disk
		New-Release -Version '1.0.0'
		[void](New-Version ('a' * 32))
		$Old = $World.Published.version_path
		New-Release
		[void](New-Version)
		Write-WindowsFile "$Old\extra" ''
		[Spoken]::Clear()
		if ($Stays) { & $Stuck $Old }
		$Source = Open-OllamaReleaseSource 'C:\app\releases.json' $World.Catalogue 'windows-amd64'
		try { $Done = Use-Root { param($Root) Remove-OllamaEarlierVersions $Root $Source $Ticket } } finally { $Source.stream.Dispose() }
		[Drive]::Held.Clear()
		Assert-Equal @($Done.ok, $Done.kept[0].error, [Spoken]::Error().Trim()) @($false, 'A foreign file entered the held owned inventory.', $(if ($Stays) { 'Version retirement retains a directory close debt.' } else { '' }))
	}
}

Test-Case 'the program lets go of the release when it has nothing to compare it with' {
	New-Disk
	Use-Root { }
	$World.Loose = $null
	$Run = Invoke-Last 'retire_versions'
	Assert-Equal @($Run.code, $Run.lines[0].error, $World.Kept, $World.Loose) @(1, 'Earlier versions are retired only beside the published pinned version.', @(), $null)
}

Complete-Test
