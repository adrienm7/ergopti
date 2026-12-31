# tools/test/windows_scripts/test_ollama_files_retirement.ps1

# ==============================================================================
# MODULE: What Ollama Leaves Is Removed Exactly
# DESCRIPTION:
# How ollama_managed_files.ps1 erases a stage that was cut, one that is no longer
# wanted, the receipt of a runtime and the versions before the current one: only
# what a signed journal names, only while it is that very object, and again after
# an interruption. All of it lies in the private folder of the test.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

$Stage = "$ManagedFolder\.stage-$Ticket"
$Journal = "$ManagedFolder\.creation-$Ticket.jsonl"
$Cleanup = "$ManagedFolder\.cleanup-$Ticket.json"
$Empty = @('root-owner.json', 'versions')
$Read = { param($Path) [System.IO.File]::ReadAllText([Drive]::At($Path)) }

<#
.SYNOPSIS
The identity and the digest of a file of the managed folder, as the driver keeps them.
#>
function Get-Proof([string]$Path) {
	$Native = 'Ergopti.Ollama.ManagedNative' -as [type]
	$Stream = $Native::OpenRegularFile($Path, $false)
	try { return @{ identity = $Native::Identity($Stream.SafeFileHandle.DangerousGetHandle()); digest = Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At($Path))) } } finally { $Stream.Dispose() }
}

function Remove-Partial([string]$Name = $Ticket, $Proof = (Get-Proof $Journal)) { return Use-Root { param($Root) Remove-OllamaPartialStage $Root $Name $Proof.identity $Proof.digest } }
function Remove-Stage($Receipt, [string]$Name = $Ticket) { return Use-Root { param($Root) Remove-OllamaPreparedStage $Root $Name $Receipt.stage_identity $Receipt.manifest_sha256 } }

Test-Case 'a stage is erased from its journal alone, the deepest first, the journal last' {
	New-Disk
	[void](New-Stage)
	[Drive]::Calls.Clear()
	$Done = Remove-Partial
	Assert-Equal @($Done.ok, $Done.phase, $Done.ticket) @($true, 'retired', $Ticket)
	Assert-Equal @((Get-WindowsTree $ManagedFolder), @([Drive]::Held)) @($Empty, @())
	Assert-Equal @([Drive]::Calls | Where-Object { $_ -match '^erase' } | ForEach-Object { $_.Replace($Stage, 'S').Replace($ManagedFolder, 'R') }) @('erase S\stage-owner.json', 'erase S\ollama.exe', 'erase S\lib\runners\one.dll', 'erase S\notes.txt', 'erase S\prepared.json', 'erase S\lib\runners', 'erase S\lib', 'erase S', "erase R\.creation-$Ticket.jsonl")
}

Test-Case 'a journal whose stage is already gone is all there is to erase' {
	New-Disk
	[void](New-Version)
	Assert-Equal (Remove-Partial).phase 'retired'
	Assert-Equal (Get-WindowsTree $ManagedFolder).Contains(".creation-$Ticket.jsonl") $false
	Assert-Equal ([System.IO.Directory]::GetDirectories([Drive]::At("$ManagedFolder\versions"))).Count 1 'the published version stays'
}

Test-Case 'an interrupted erasure is finished by the next one' {
	New-Disk
	[void](New-Stage)
	$Proof = Get-Proof $Journal
	[Drive]::Refuse('erase', 'notes.txt', 1, 32)
	$Said = $null
	try { [void](Remove-Partial $Ticket $Proof) } catch { $Said = $_.Exception.InnerException.NativeErrorCode }
	Assert-Equal @($Said, @([Drive]::Held)) @(32, @())
	Assert-Equal ([System.IO.File]::Exists([Drive]::At($Journal))) $true 'the journal stays until all is gone'
	Assert-Equal (Remove-Partial $Ticket $Proof).phase 'retired'
	Assert-Equal (Get-WindowsTree $ManagedFolder) $Empty
}

Test-Case 'anything that is not what the journal signed is kept' {
	$Same = { param($Path) $Real = [Drive]::At($Path); $Text = [System.IO.File]::ReadAllText($Real); [System.IO.File]::Move($Real, "$($World.Folder)/kept"); [System.IO.File]::WriteAllText($Real, $Text) }
	$Folder = { param($Path) $Real = [Drive]::At($Path); [System.IO.Directory]::Move($Real, "$Real.old"); [void][System.IO.Directory]::CreateDirectory($Real); [Drive]::SetList($Path, $Private) }
	foreach ($Pair in @({ & $Same "$Stage\ollama.exe" }, 'Partial cleanup refuses a replacement extracted file.'), @({ & $Folder "$Stage\lib\runners" }, 'Partial cleanup refuses a replacement child directory.'), @({ & $Folder $Stage }, 'Partial cleanup refuses a replacement stage directory.'),
		@({ Write-WindowsFile "$Stage\lib\extra" '' }, 'A foreign file entered the held owned inventory.'), @({ [Drive]::SetList($Stage, 'O:BAD:P') }, 'The managed directory has untrusted owner or inheritance.'), @({ [Drive]::SetList("$Stage\lib", 'O:BAD:P') }, 'The managed directory has untrusted owner or inheritance.')) {
		New-Disk
		[void](New-Stage)
		$Proof = Get-Proof $Journal
		& $Pair[0]
		$Before = Get-WindowsTree $ManagedFolder
		Assert-Closed { Remove-Partial $Ticket $Proof } $Pair[1]
		Assert-Equal (Get-WindowsTree $ManagedFolder) $Before 'nothing was erased'
	}
}

<#
.SYNOPSIS
Rewrites the journal of a fresh stage, and requires it to be refused.
#>
function Assert-JournalRefused([scriptblock]$Change, [string]$Words) {
	New-Disk
	[void](New-Stage)
	$Text = & $Change (& $Read $Journal)
	[System.IO.File]::WriteAllText([Drive]::At($Journal), $Text)
	Assert-Closed { Remove-Partial } $Words
}

Test-Case 'a journal that does not read as it was written is refused' {
	Assert-JournalRefused { param($Text) $Text.TrimEnd("`n") } 'The creation journal has an incomplete or noncanonical frame.'
	Assert-JournalRefused { param($Text) $Text.Replace("`n", "`r`n") } 'The creation journal has an incomplete or noncanonical frame.'
	$Call = 'The creation journal does not belong to this exact native call.'
	foreach ($Pair in @('ollama-creation', 'other'), @("`"ticket`":`"$Ticket`"", '"ticket":"x"'), @('"identity":"0', '"identity":"1'), @('"root_identity":"0', '"root_identity":"1'), @('"archive_sha256":"', '"archive_sha256":"0'), @('"catalogue_sha256":"', '"catalogue_sha256":"0'), @('windows-amd64', 'linux-amd64')) {
		Assert-JournalRefused { param($Text) $Lines = $Text.Split("`n"); $Lines[0] = $Lines[0].Replace($Pair[0], $Pair[1]); $Lines -join "`n" } $Call
	}
	foreach ($Pair in @('"sequence":2', '"sequence":3'), @('"file-intent"', '"file-other"')) { Assert-JournalRefused { param($Text) $Text.Replace($Pair[0], $Pair[1]) } 'The creation journal sequence or operation is unknown.' }
	Assert-JournalRefused { param($Text) $Text.Replace('"stage-intent","sequence":1,"path":""', '"stage-intent","sequence":1,"path":"a"') } 'The creation journal stage path is ambiguous.'
	Assert-JournalRefused { param($Text) $Text.Replace('"path":"notes.txt"', '"path":"../notes.txt"') } 'The archive contains traversal, an ambiguous path or a reserved device.'
	$Twice = 'Creation intent duplicates or borrows an existing identity.'
	Assert-JournalRefused { param($Text) $Text.Replace('"path":"notes.txt","identity":""', '"path":"ollama.exe","identity":""') } $Twice
	Assert-JournalRefused { param($Text) $Text.Replace('"path":"notes.txt","identity":""', '"path":"notes.txt","identity":"x"') } $Twice
	$First = 'Creation identity has no exact preceding intent.'
	Assert-JournalRefused { param($Text) $Text.Replace('"directory-intent","sequence":5,"path":"lib"', '"directory-intent","sequence":5,"path":"other"') } $First
	Assert-JournalRefused { param($Text) $Text.Replace('"directory-owned","sequence":6', '"file-owned","sequence":6') } $First
	Assert-JournalRefused { param($Text) $Text -creplace '("sequence":6,"path":"lib","identity":")0', '${1}x' } $First
	Assert-JournalRefused { param($Text) $Text -creplace '"file-intent","sequence":9,"path":"ollama.exe","identity":""', '"file-owned","sequence":9,"path":"lib/runners","identity":"00000000:0000000000000000"' } $First
}

Test-Case 'the journal is the one the driver was told of' {
	New-Disk
	[void](New-Stage)
	$Proof = Get-Proof $Journal
	$Words = 'Partial cleanup requires its exact captured creation journal.'
	foreach ($Wrong in @('x', $Proof), @("$Ticket`n", $Proof), @($Ticket, @{ identity = 'x'; digest = $Proof.digest }), @($Ticket, @{ identity = "$($Proof.identity)`n"; digest = $Proof.digest }), @($Ticket, @{ identity = $Proof.identity; digest = 'x' }), @($Ticket, @{ identity = $Proof.identity; digest = "$($Proof.digest)`n" })) { Assert-Closed { Remove-Partial $Wrong[0] $Wrong[1] } $Words }
	foreach ($Wrong in @{ identity = '00000000:0000000000000000'; digest = $Proof.digest }, @{ identity = $Proof.identity; digest = '0' * 64 }) { Assert-Closed { Remove-Partial $Ticket $Wrong } 'The captured creation journal identity or image changed.' }
}

Test-Case 'what was announced and never signed is a debt, unless it never came' {
	$Cut = { param($Text, $Count) (($Text.Split("`n") | Select-Object -First $Count) -join "`n") + "`n" }
	foreach ($Pair in @(2, 'A present stage without durable creation identity retains ambiguous debt.'), @(1, 'A present stage without durable creation identity retains ambiguous debt.'), @(6, 'A present directory without durable creation identity retains ambiguous debt.'), @(4, 'A present file without durable creation identity retains ambiguous debt.')) {
		New-Disk
		[void](New-Stage)
		[System.IO.File]::WriteAllText([Drive]::At($Journal), (& $Cut (& $Read $Journal) $Pair[0]))
		Assert-Closed { Remove-Partial } $Pair[1]
	}
	New-Disk
	[void](New-Stage)
	[System.IO.File]::WriteAllText([Drive]::At($Journal), (& $Cut (& $Read $Journal) 6))
	foreach ($Name in 'lib', 'ollama.exe', 'notes.txt', 'prepared.json') { $Real = [Drive]::At("$Stage\$Name"); if ([System.IO.Directory]::Exists($Real)) { [System.IO.Directory]::Delete($Real, $true) } else { [System.IO.File]::Delete($Real) } }
	Assert-Equal (Remove-Partial).phase 'retired'
	Assert-Equal (Get-WindowsTree $ManagedFolder) $Empty
}

Test-Case 'a prepared stage is retired by its receipts, in one go or in two' {
	New-Disk
	$Receipt = New-Stage
	$Done = Remove-Stage $Receipt
	Assert-Equal @($Done.ok, $Done.phase, $Done.ticket, @([Drive]::Held)) @($true, 'retired', $Ticket, @())
	Assert-Equal (Get-WindowsTree $ManagedFolder) @(".creation-$Ticket.jsonl", 'root-owner.json', 'versions') 'the creation journal has its own cleanup'
	Assert-Equal (Remove-Stage $Receipt).phase 'retired' 'again, with nothing left'
	foreach ($At in 'ollama.exe', 'notes.txt', '\runners', '\lib', ".stage-$Ticket", '.json') {
		New-Disk
		$Receipt = New-Stage
		[Drive]::Refuse('erase', $At, 1, 32)
		$Said = $null
		try { [void](Remove-Stage $Receipt) } catch { $Said = $_.Exception.InnerException.NativeErrorCode }
		Assert-Equal @($Said, @([Drive]::Held)) @(32, @()) "cut at $At"
		$Note = & $Read $Cleanup | ConvertFrom-Json
		Assert-Equal @($Note.kind, $Note.ticket, $Note.identity, $Note.root_identity, $Note.manifest_sha256, (Get-Digest ([Convert]::FromBase64String($Note.manifest_bytes)))) @('ollama-cleanup', $Ticket, $Receipt.stage_identity, $Receipt.root_identity, $Receipt.manifest_sha256, $Receipt.manifest_sha256) "the note that lets it go on, cut at $At"
		Assert-Equal (Remove-Stage $Receipt).phase 'retired' "taken up again after $At"
		Assert-Equal (Get-WindowsTree $ManagedFolder) @(".creation-$Ticket.jsonl", 'root-owner.json', 'versions') "nothing is left after $At"
	}
}

Test-Case 'a note of another cleanup is never followed' {
	New-Disk
	$Receipt = New-Stage
	[Drive]::Refuse('erase', 'ollama.exe', 1, 32)
	try { [void](Remove-Stage $Receipt) } catch { $null = $_ }
	$Note = & $Read $Cleanup
	$Pairs = @('ollama-cleanup', 'other'), @("`"ticket`":`"$Ticket`"", '"ticket":"x"'), @('"identity":"0', '"identity":"1'), @('"root_identity":"0', '"root_identity":"1'), @('"manifest_sha256":"', '"manifest_sha256":"0')
	foreach ($Pair in $Pairs) {
		Write-WindowsFile $Cleanup $Note.Replace($Pair[0], $Pair[1])
		Assert-Closed { Remove-Stage $Receipt } 'The exact root cleanup journal changed.'
	}
	Write-WindowsFile $Cleanup $Note
	[System.IO.Directory]::Delete([Drive]::At($Stage), $true)
	foreach ($Pair in $Pairs) {
		Write-WindowsFile $Cleanup $Note.Replace($Pair[0], $Pair[1])
		Assert-Closed { Remove-Stage $Receipt } 'A foreign cleanup journal cannot be removed.'
	}
	Write-WindowsFile $Cleanup $Note
	Assert-Equal (Remove-Stage $Receipt).phase 'retired'
	Assert-Equal ([System.IO.File]::Exists([Drive]::At($Cleanup))) $false
	Assert-Closed { Remove-Stage $Receipt "$Ticket`n" } 'Cleanup requires the exact originating private ticket.'
}

$Runtime = 'fedcba9876543210fedcba9876543210'
$RuntimeFile = "$ManagedFolder\.runtime-$Runtime.json"

Test-Case 'the receipt of a runtime that ended is erased once it was seen' {
	New-Disk
	$RootIdentity = Use-Root { param($Root) $Root.identity }
	$Remove = { param([hashtable]$Change = @{}) $Given = @{ ExpectedRoot = $RootIdentity; Ticket = $Ticket; Runtime = $Runtime; ExpectedIdentity = $World.Proof.identity; ExpectedImage = $World.Proof.digest }; foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }; Use-Root { param($Root) Remove-OllamaRuntimeReceipt $Root @Given } }
	$Write = { param([hashtable]$Change = @{}) $Receipt = [ordered]@{ runtime_ticket = $Runtime; ticket = $Ticket; root_identity = $RootIdentity; child_created_filetime = 5 }; foreach ($Key in $Change.Keys) { $Receipt[$Key] = $Change[$Key] }; Write-WindowsFile $RuntimeFile ($Receipt | ConvertTo-Json); $World.Proof = Get-Proof $RuntimeFile }
	$World.Proof = @{ identity = ''; digest = '' }
	Assert-Equal (& $Remove).phase 'retired' 'nothing was written'
	& $Write
	foreach ($Change in @{ ExpectedRoot = 'x' }, @{ Ticket = 'x' }, @{ Ticket = "$Ticket`n" }, @{ Runtime = 'x' }, @{ Runtime = "$Runtime`n" }) { Assert-Closed { & $Remove $Change } 'Runtime retirement requires its exact originating root and tickets.' }
	foreach ($Change in @{ ExpectedIdentity = '' }, @{ ExpectedIdentity = "$($World.Proof.identity)`n" }, @{ ExpectedImage = '' }, @{ ExpectedImage = "$($World.Proof.digest)`n" }) { Assert-Closed { & $Remove $Change } 'An unobserved present runtime receipt retains physical debt.' }
	foreach ($Change in @{ ExpectedIdentity = '00000000:0000000000000000' }, @{ ExpectedImage = '0' * 64 }) { Assert-Closed { & $Remove $Change } 'Runtime retirement refuses a replaced receipt.' }
	foreach ($Change in @{ runtime_ticket = 'x' }, @{ ticket = 'x' }, @{ root_identity = 'x' }) { & $Write $Change; Assert-Closed { & $Remove } 'Runtime retirement refuses a foreign receipt.' }
	foreach ($Value in 0, -1, '5', 1.5) { & $Write @{ child_created_filetime = $Value }; Assert-Closed { & $Remove } 'An older runtime receipt has no captured child creation identity.' }
	& $Write @{ child_created_filetime = 1 }
	$Done = & $Remove
	Assert-Equal @($Done.ok, $Done.phase, $Done.ticket, [System.IO.File]::Exists([Drive]::At($RuntimeFile)), @([Drive]::Held)) @($true, 'retired', $Ticket, $false, @())
}

Complete-Test
