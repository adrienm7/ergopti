# tools/test/windows_scripts/test_ollama_files_versions.ps1

# ==============================================================================
# MODULE: An Ollama Version From Archive to Removal
# DESCRIPTION:
# What ollama_managed_files.ps1 leaves on the disk at each step: the private stage,
# its journal and receipt, the published version, and nothing once it is retired.
# Whatever changed between two steps stops the next one, with nothing left open.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

$Stage = "$ManagedFolder\.stage-$Ticket"
$Journal = "$ManagedFolder\.creation-$Ticket.jsonl"
$Read = { param($Path) [System.IO.File]::ReadAllText([Drive]::At($Path)) }

<#
.SYNOPSIS
Opens the prepared stage and closes it again.
#>
function Test-Stage($Receipt, [bool]$Retiring = $false) {
	Use-Root { param($Root) Close-OllamaPreparedStage (Open-OllamaPreparedStage $Root $Ticket $Receipt.stage_identity $Receipt.manifest_sha256 $Retiring) }
}

<#
.SYNOPSIS
Publishes the prepared stage; gives the receipt.
#>
function Publish-Stage($Receipt, [string]$Name = $Ticket) {
	return Use-Root {
		param($Root)
		$Open = Open-OllamaPreparedStage $Root $Name $Receipt.stage_identity $Receipt.manifest_sha256
		$World.Open = $Open
		try { return Publish-OllamaPreparedStage $Root $Open } finally { Close-OllamaPreparedStage $Open }
	}
}

Test-Case 'a prepared stage holds the archive, its receipt, and a journal of what was made' {
	New-Disk
	$Receipt = New-Stage $Ticket $true
	Assert-Equal @([Drive]::Held) @() 'what stays open'
	Assert-Equal (Get-WindowsTree $Stage) @('lib', 'lib/runners', 'lib/runners/one.dll', 'notes.txt', 'ollama.exe', 'prepared.json', 'stage-owner.json')
	Assert-Equal @((& $Read "$Stage\ollama.exe"), (& $Read "$Stage\lib\runners\one.dll"), (& $Read "$Stage\notes.txt")) @('program', 'one', '')
	foreach ($Folder in $Stage, "$Stage\lib", "$Stage\lib\runners") { Assert-Equal ([Drive]::List($Folder)) $Private $Folder }
	$Id = '[0-9a-f]{8}:[0-9a-f]{16}'
	$Lines = (& $Read $Journal).TrimEnd("`n").Split("`n")
	Assert-Equal ($Lines[0] -creplace $Id, '<id>') ('{"kind":"ollama-creation","ticket":"' + $Ticket + '","root_identity":"<id>","identity":"<id>","version":"1.2.3","asset":"windows-amd64","archive_sha256":"' + (Get-Digest $World.Zip) + '","catalogue_sha256":"' + $World.Catalogue + '"}')
	$Kinds = @(foreach ($Line in ($Lines | Select-Object -Skip 1)) { $Record = $Line | ConvertFrom-Json; "$($Record.sequence) $($Record.kind) $($Record.path)$(if ($Record.identity) { ' id' })" })
	Assert-Equal $Kinds @('1 stage-intent ', '2 stage-owned  id', '3 file-intent stage-owner.json', '4 file-owned stage-owner.json id', '5 directory-intent lib', '6 directory-owned lib id', '7 directory-intent lib/runners', '8 directory-owned lib/runners id',
		'9 file-intent ollama.exe', '10 file-owned ollama.exe id', '11 file-intent lib/runners/one.dll', '12 file-owned lib/runners/one.dll id', '13 file-intent notes.txt', '14 file-owned notes.txt id', '15 file-intent prepared.json', '16 file-owned prepared.json id') 'each thing is announced, then signed'
	$Prepared = & $Read "$Stage\prepared.json" | ConvertFrom-Json
	Assert-Equal @($Prepared.kind, $Prepared.ticket, $Prepared.version, $Prepared.asset, $Prepared.archive_sha256, $Prepared.catalogue_sha256, $Prepared.identity) @('ollama-prepared', $Ticket, '1.2.3', 'windows-amd64', (Get-Digest $World.Zip), $World.Catalogue, $Receipt.stage_identity)
	Assert-Equal @(@($Prepared.directories), @($Prepared.directory_identities.PSObject.Properties.Name)) @(@('lib', 'lib/runners'), @('lib', 'lib/runners'))
	Assert-Equal @($Prepared.files | ForEach-Object { "$($_.path) $($_.bytes) $($_.sha256)" }) @("ollama.exe 7 $(Get-Digest ([System.Text.Encoding]::UTF8.GetBytes('program')))", "lib/runners/one.dll 3 $(Get-Digest ([System.Text.Encoding]::UTF8.GetBytes('one')))", "notes.txt 0 $(Get-Digest @())")
	Assert-Equal @(& $Read "$Stage\stage-owner.json" | ConvertFrom-Json | ForEach-Object { $_.kind, $_.ticket, $_.identity, $_.root_identity }) @('ollama-stage', $Ticket, $Receipt.stage_identity, $Receipt.root_identity)
	Assert-Equal @($Receipt.ok, $Receipt.phase, $Receipt.stage, $Receipt.ticket, $Receipt.version, $Receipt.asset, $Receipt.expanded_bytes, $Receipt.files) @($true, 'prepared', $Stage, $Ticket, '1.2.3', 'windows-amd64', [long]10, 3)
	Assert-Equal @($Receipt.manifest_sha256, $Receipt.creation_wal_sha256) @((Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At("$Stage\prepared.json")))), (Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At($Journal)))))
	$Said = [Spoken]::Out() | ConvertFrom-Json
	Assert-Equal @($Said.phase, $Said.ticket, $Said.creation_wal_identity, $Said.creation_wal_sha256) @('creation-owned', $Ticket, $Receipt.creation_wal_identity, (Get-Digest ([System.Text.Encoding]::UTF8.GetBytes($Lines[0] + "`n")))) 'the journal is told before anything is made'
	foreach ($File in 'ollama.exe', 'prepared.json', 'stage-owner.json') { Assert-Equal ([Drive]::Calls -ccontains "keep $Stage\$File") $true "$File is on the disk itself" }
}

Test-Case 'each step is in the journal, on the disk, before it is taken' {
	New-Disk
	[void](New-Stage)
	$Calls = @([Drive]::Calls | Where-Object { $_ -match '^(?:keep .*jsonl|make protected .*stage|create .*stage)' } | ForEach-Object { $_ -replace '^keep .*', 'journal' -replace [regex]::Escape($Stage), 'S' })
	Assert-Equal $Calls @('journal', 'journal', 'make protected S', 'journal', 'journal', 'create S\stage-owner.json', 'journal', 'journal', 'make protected S\lib', 'journal', 'journal', 'make protected S\lib\runners', 'journal',
		'journal', 'create S\ollama.exe', 'journal', 'journal', 'create S\lib\runners\one.dll', 'journal', 'journal', 'create S\notes.txt', 'journal', 'journal', 'create S\prepared.json', 'journal')
	Assert-Equal ([Spoken]::Out()) '' 'nothing is told when it is not asked'
	New-Disk
	$World.Seen = [Collections.Generic.List[string]]::new()
	[void](New-Stage $Ticket $false { param($Path, $Identity) $World.Seen.Add("$Path $((Get-Item ([Drive]::At("$Stage\$Path"))).Length) $($Identity -match '^[0-9a-f]{8}:[0-9a-f]{16}$')") })
	Assert-Equal @($World.Seen) @('ollama.exe 0 True', 'lib/runners/one.dll 0 True', 'notes.txt 0 True') 'a file is signed while it is empty'
}

Test-Case 'a disk too small, or a name that is not a ticket, makes nothing' {
	New-Disk
	[Drive]::Free = 9
	$Said = $null
	try { [void](New-Stage) } catch { $Said = $_.Exception }
	Assert-Equal @($Said.Message, $Said.HResult, @([Drive]::Held)) @('The complete portable archive will not fit on the target volume.', -2147024784, @())
	Assert-Equal (Get-WindowsTree $ManagedFolder) @('root-owner.json', 'versions')
	[Drive]::Free = 10
	[void](New-Stage)
	foreach ($Name in '', $Ticket.ToUpperInvariant().Substring(1), "$Ticket`n", "x$($Ticket.Substring(1))") { Assert-Closed { New-Stage $Name } 'A stage needs its originating private ticket.' }
}

Test-Case 'a preparation that fails gives the journal its cleanup needs' {
	foreach ($File in 'ollama.exe', 'prepared.json', 'one.dll') {
		New-Disk
		[Drive]::Refuse('write', $File, -1, 112)
		$Failure = $null
		try { [void](New-Stage) } catch { $Failure = $_.Exception }
		Assert-Equal @([Drive]::Held) @() "what stays open when $File does not fit"
		$Debt = $Failure.Data['ollama_creation_receipt']
		Assert-Equal @($Debt.ticket, $Debt.creation_wal_sha256) @($Ticket, (Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At($Journal)))))
		[Drive]::Allow()
		$Done = Use-Root { param($Root) Remove-OllamaPartialStage $Root $Ticket $Debt.creation_wal_identity $Debt.creation_wal_sha256 }
		Assert-Equal @($Done.ok, $Done.phase, $Done.ticket) @($true, 'retired', $Ticket)
		Assert-Equal @((Get-WindowsTree $ManagedFolder), @([Drive]::Held)) @(@('root-owner.json', 'versions'), @()) 'all of it is gone'
	}
}

Test-Case 'a published version is the prepared one, moved whole' {
	New-Disk
	$Receipt = New-Stage
	$Done = Publish-Stage $Receipt
	$Target = "$ManagedFolder\versions\1.2.3-windows-amd64-$(Get-Digest $World.Zip)"
	Assert-Equal @($Done.ok, $Done.phase, $Done.version_path, $Done.version_identity, $Done.ticket, $Done.archive_sha256, $Done.executable) @($true, 'published', $Target, $Receipt.stage_identity, $Ticket, (Get-Digest $World.Zip), "$Target\ollama.exe")
	Assert-Equal @((Get-WindowsTree $Target).Count, [System.IO.Directory]::Exists([Drive]::At($Stage)), @([Drive]::Held)) @(7, $false, @())
	Assert-Equal @($World.Open.publication_receipt.renamed, $World.Open.publication_receipt.version_path) @($true, $Target)
	$Source = Open-OllamaReleaseSource 'C:\app\releases.json' $World.Catalogue 'windows-amd64'
	[Drive]::Calls.Clear()
	$Found = Use-Root { param($Root) Inspect-OllamaPublishedVersion $Root $Source }
	Assert-Equal @([Drive]::Calls | Where-Object { $_ -match 'folder' -and $_ -match "versions\\[^\\]+$" } | ForEach-Object { $_.Split(' ')[0] }) @('lease') 'nobody else may move it or erase it meanwhile'
	Assert-Equal @($Found.phase, $Found.ticket, $Found.version_identity, $Found.manifest_sha256, $Found.version_path, $Found.executable, $Found.archive_sha256, $Found.root_identity) @('published', $Ticket, $Receipt.stage_identity, $Receipt.manifest_sha256, $Target, "$Target\ollama.exe", (Get-Digest $World.Zip), $Receipt.root_identity)
	$Source.stream.Dispose()
	Assert-Equal @([Drive]::Held) @()
}

Test-Case 'a move Windows refuses, or a target already there, is a debt that is told' {
	New-Disk
	$Receipt = New-Stage
	[Drive]::Refuse('rename to', (Get-Digest $World.Zip), 1, 5)
	$Failure = $null
	try { [void](Publish-Stage $Receipt) } catch { $Failure = $_.Exception }
	$Debt = $Failure.Data['ollama_publication_receipt']
	Assert-Equal @($Debt.renamed, $Debt.cleanup_pending, $Debt.ticket, $Debt.stage_identity, $Debt.manifest_sha256, @([Drive]::Held)) @($false, $true, $Ticket, $Receipt.stage_identity, $Receipt.manifest_sha256, @())
	[void](Publish-Stage $Receipt)
	$Again = New-Stage ('f' * 32)
	$Failure = $null
	try { [void](Publish-Stage $Again ('f' * 32)) } catch { $Failure = $_.Exception }
	Assert-Equal $Failure.Data['ollama_publication_receipt'].renamed $false
}

Test-Case 'whatever changed in a prepared stage stops the next step' {
	$Changed = [ordered]@{
		'A prepared runtime file changed before publication.' = { Write-WindowsFile "$Stage\ollama.exe" 'PROGRAM' }, { Write-WindowsFile "$Stage\notes.txt" 'x' }, { [System.IO.File]::Move([Drive]::At("$Stage\notes.txt"), [Drive]::At("$Stage\old")); Write-WindowsFile "$Stage\notes.txt" '' }
		'The exact prepared receipt changed.' = , { Write-WindowsFile "$Stage\prepared.json" '{}' }
		'A foreign file entered the held owned inventory.' = { Write-WindowsFile "$Stage\extra" '' }, { Write-WindowsFile "$Stage\lib\runners\extra" '' }
		'A foreign directory entered the held owned inventory.' = { [void][System.IO.Directory]::CreateDirectory([Drive]::At("$Stage\extra")) }, { [void][System.IO.Directory]::CreateDirectory([Drive]::At("$Stage\lib\extra")) }
		'Owned inventory preserves unexpected reparse content.' = , { [void][System.IO.File]::CreateSymbolicLink([Drive]::At("$Stage\lib\link"), '/nowhere') }
		'The exact stage creation receipt changed.' = , { Write-WindowsFile "$Stage\stage-owner.json" ((& $Read "$Stage\stage-owner.json").Replace('ollama-stage', 'other')) }
		'An expected prepared directory is absent.' = , { [System.IO.Directory]::Delete([Drive]::At("$Stage\lib"), $true) }
		'The managed directory has untrusted owner or inheritance.' = { [Drive]::SetList($Stage, 'O:BAD:P') }, { [Drive]::SetList("$Stage\lib\runners", 'O:BAD:P') }
		'A retiring stage cannot be published.' = , { Write-WindowsFile "$ManagedFolder\.cleanup-$Ticket.json" '{}' }
	}
	foreach ($Words in $Changed.Keys) {
		foreach ($Change in $Changed[$Words]) {
			New-Disk
			$Receipt = New-Stage
			Test-Stage $Receipt
			& $Change
			Assert-Closed { Test-Stage $Receipt } $Words
		}
	}
}

Test-Case 'a folder of the same name is not the prepared one' {
	New-Disk
	$Receipt = New-Stage
	foreach ($Pair in @("$Stage\lib\runners", 'A prepared directory identity changed before publication or cleanup.'), @($Stage, 'The exact prepared directory was replaced.')) {
		$Real = [Drive]::At($Pair[0])
		[System.IO.Directory]::Move($Real, "$Real.old")
		[void][System.IO.Directory]::CreateDirectory($Real)
		[Drive]::SetList($Pair[0], $Private)
		foreach ($Entry in [System.IO.Directory]::GetFileSystemEntries("$Real.old")) { [System.IO.Directory]::Move($Entry, "$Real/$([System.IO.Path]::GetFileName($Entry))") }
		[System.IO.Directory]::Delete("$Real.old")
		Assert-Closed { Test-Stage $Receipt } $Pair[1]
	}
}

Test-Case 'only the receipts of that very stage open it' {
	New-Disk
	$Receipt = New-Stage
	$Open = { param($Name = $Ticket, $Digest = $Receipt.manifest_sha256, $Retiring = $false, $Published = '', $Handle = [IntPtr]::Zero) Use-Root { param($Root) Close-OllamaPreparedStage (Open-OllamaPreparedStage $Root $Name $Receipt.stage_identity $Digest $Retiring $Published $Handle) } }
	foreach ($Pair in @('x', $Receipt.manifest_sha256), @("$Ticket`n", $Receipt.manifest_sha256), @($Ticket, 'x'), @($Ticket, "$($Receipt.manifest_sha256)`n")) { Assert-Closed { & $Open $Pair[0] $Pair[1] } 'Prepared stage admission needs exact originating receipts.' }
	$Words = 'Published validation requires its retained stage handle and exact versions parent.'
	$Version = "$ManagedFolder\versions\1.2.3-windows-amd64-$(Get-Digest $World.Zip)"
	Assert-Closed { & $Open $Ticket $Receipt.manifest_sha256 $true $Version ([IntPtr]1) } $Words
	Assert-Closed { & $Open $Ticket $Receipt.manifest_sha256 $false $Version } $Words
	Assert-Closed { & $Open $Ticket $Receipt.manifest_sha256 $false $Stage ([IntPtr]1) } $Words
	Assert-Closed { & $Open $Ticket $Receipt.manifest_sha256 $false '' ([IntPtr]1) } 'A retained publication handle needs its canonical target.'
}

Complete-Test
