# tools/test/windows_scripts/test_ollama_files_earlier.ps1

# ==============================================================================
# MODULE: The Ollama Versions Before the Current One
# DESCRIPTION:
# When ollama_managed_files.ps1 finds or removes a published version: only a leaf
# its own receipt proves, beside the current one, with every other entry kept and
# named, and an interrupted removal finished at the next start.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

$Old = 'a' * 32
$Versions = "$ManagedFolder\versions"

<#
.SYNOPSIS
A disk with version 1.0.0 published before the current 1.2.3; gives the name of each.
#>
function New-Versions {
	New-Disk
	New-Release -Version '1.0.0'
	$World.Earlier = New-Version $Old
	$World.OldLeaf = [System.IO.Path]::GetFileName($World.Published.version_path.Replace('\', '/'))
	New-Release
	[void](New-Version)
	$World.Leaf = [System.IO.Path]::GetFileName($World.Published.version_path.Replace('\', '/'))
}

<#
.SYNOPSIS
Runs a body over the managed folder and the pinned release.
#>
function Use-Source([scriptblock]$Work) {
	$Source = Open-OllamaReleaseSource 'C:\app\releases.json' $World.Catalogue 'windows-amd64'
	try { return Use-Root { param($Root) & $Work $Root $Source } } finally { $Source.stream.Dispose() }
}
function Remove-Earlier([string]$Name = $Ticket) { return Use-Source { param($Root, $Source) Remove-OllamaEarlierVersions $Root $Source $Name } }
function Find-Version { return Use-Source { param($Root, $Source) Inspect-OllamaPublishedVersion $Root $Source } }
function Get-Leaves { return ,@([System.IO.Directory]::GetFileSystemEntries([Drive]::At($Versions)) | ForEach-Object { [System.IO.Path]::GetFileName($_) } | Sort-Object -CaseSensitive) }

Test-Case 'the version before is removed whole, the current one kept' {
	New-Versions
	$Done = Remove-Earlier
	Assert-Equal @($Done.ok, $Done.phase, $Done.ticket, $Done.current, $Done.removed, $Done.kept, $Done.Contains('error')) @($true, 'versions_retired', $Ticket, $World.Leaf, @($World.OldLeaf), @(), $false)
	Assert-Equal @((Get-Leaves), @([Drive]::Held)) @(@($World.Leaf), @())
	Assert-Equal @((Get-WindowsTree $ManagedFolder) | Where-Object { $_ -match '^\.' }) @(".creation-$Ticket.jsonl", ".creation-$Old.jsonl") 'no note of the removal is left'
	Assert-Equal (Remove-Earlier).removed @() 'again, with nothing to remove'
}

Test-Case 'a removal is noted before the version moves, and the note goes last' {
	New-Versions
	[Drive]::Calls.Clear()
	[void](Remove-Earlier)
	$Steps = @([Drive]::Calls | Where-Object { $_ -match '^(?:keep .*retire-|rename to|erase .*(?:retire-|cleanup-|\.stage-[0-9a-f]+$))' } | ForEach-Object { $_.Replace($ManagedFolder, 'R').Replace($Old, 'old') })
	Assert-Equal $Steps @('keep R\.retire-old.json', 'rename to R\.stage-old', 'erase R\.stage-old', 'erase R\.cleanup-old.json', 'erase R\.retire-old.json')
}

Test-Case 'nothing is removed beside a version that is not there, or without a ticket' {
	New-Versions
	[System.IO.Directory]::Delete([Drive]::At("$Versions\$($World.Leaf)"), $true)
	Assert-Closed { Remove-Earlier } 'Earlier versions are retired only beside the published pinned version.'
	foreach ($Name in '', "$Ticket`n", $Ticket.ToUpperInvariant()) { Assert-Closed { Remove-Earlier $Name } 'Version retirement needs its originating private ticket.' }
	Assert-Equal (Get-Leaves) @($World.OldLeaf)
}

Test-Case 'a removal that was cut is finished at the next start' {
	foreach ($At in 'ollama.exe', ".stage-$Old", ".cleanup-$Old.json", ".retire-$Old.json") {
		New-Versions
		[Drive]::Refuse('erase', $At, 1, 32)
		$Done = Remove-Earlier
		Assert-Equal @($Done.ok, @($Done.removed), $Done.kept.Count, $Done.kept[0].name, @([Drive]::Held)) @($false, @(), 1, $World.OldLeaf, @()) "cut at $At"
		Assert-Equal $Done.error "$($World.OldLeaf): $($Done.kept[0].error)"
		$Done = Remove-Earlier
		Assert-Equal @($Done.ok, $Done.kept.Count) @($true, 0) "taken up again after $At"
		Assert-Equal @((Get-WindowsTree $ManagedFolder) | Where-Object { $_ -match '^\.' }) @(".creation-$Ticket.jsonl", ".creation-$Old.jsonl") "nothing is left after $At"
	}
}

Test-Case 'a version in use is kept where it is, and tried again' {
	New-Versions
	[Drive]::Refuse('rename to', ".stage-$Old", 1, 5)
	$Done = Remove-Earlier
	Assert-Equal @($Done.ok, $Done.kept[0].name, (Get-Leaves).Count, @([Drive]::Held)) @($false, $World.OldLeaf, 2, @())
	New-Versions
	[Drive]::Refuse('lease', 'ollama.exe', 1, 32)
	Assert-Equal @((Remove-Earlier).ok, (Get-Leaves).Count, @([Drive]::Held), (Remove-Earlier).ok) @($false, 2, @(), $true)
	New-Versions
	[Drive]::Refuse('close', ".stage-$Old", 1, 6)
	$Done = Remove-Earlier
	Assert-Equal @($Done.kept[0].error, @([Drive]::Held).Count) @('The moved version retains its directory close debt.', 1)
}

Test-Case 'what is no version of ours is kept and named' {
	New-Versions
	Write-WindowsFile "$Versions\notes.txt" 'mine'
	Write-WindowsFile "$Versions\models\kept" 'mine'
	[void][System.IO.Directory]::CreateDirectory([Drive]::At("$Local\elsewhere"))
	$Link = '9.9.9-windows-amd64-' + ('0' * 64)
	[void][System.IO.Directory]::CreateSymbolicLink([Drive]::At("$Versions\$Link"), [Drive]::At("$Local\elsewhere"))
	Write-WindowsFile "$Versions\$('8.8.8-windows-arm64-' + ('0' * 64))" 'a file'
	$Done = Remove-Earlier
	Assert-Equal @($Done.ok, $Done.removed) @($false, @($World.OldLeaf))
	$No = 'An entry that is no managed version leaf is kept.'
	Assert-Equal @($Done.kept | ForEach-Object { "$($_.name): $($_.error)" }) @("8.8.8-windows-arm64-$('0' * 64): $No", "${Link}: A reparse point is never followed or removed.", "models: $No", "notes.txt: $No")
	Assert-Equal $Done.error "8.8.8-windows-arm64-$('0' * 64): $No" 'the first one is the error told'
	Assert-Equal ([System.IO.Directory]::Exists([Drive]::At("$Local\elsewhere"))) $true
}

Test-Case 'a version whose receipt does not prove it is kept' {
	$Receipt = { "$Versions\$($World.OldLeaf)\prepared.json" }
	New-Versions
	$Real = [Drive]::At((& $Receipt))
	[System.IO.File]::WriteAllText($Real, [System.IO.File]::ReadAllText($Real).Replace("`"ticket`":`"$Old`"", '"ticket":"x"'))
	Assert-Equal (Remove-Earlier).kept[0].error 'The version receipt names no private ticket.'
	New-Versions
	Write-WindowsFile "$Versions\$($World.OldLeaf)\ollama.exe" 'PROGRAM'
	Assert-Equal @((Remove-Earlier).kept[0].error, @([Drive]::Held)) @('A prepared runtime file changed before publication.', @())
	New-Versions
	Write-WindowsFile "$ManagedFolder\.stage-$Old\x" ''
	Assert-Equal @((Remove-Earlier).kept[0].error, @([Drive]::Held)) @('The version stage name is already taken.', @())
	Assert-Equal (Get-Leaves).Count 2
}

Test-Case 'a note of another removal is never followed' {
	New-Versions
	$Id = Use-Root { param($Root) $Root.identity }
	Write-WindowsFile "$ManagedFolder\.retire-x.json" '{}'
	Assert-Equal (Remove-Earlier).kept[0].error 'An unknown retirement journal name.'
	[System.IO.File]::Delete([Drive]::At("$ManagedFolder\.retire-x.json"))
	$Name = "$ManagedFolder\.retire-$('b' * 32).json"
	foreach ($Change in @{ kind = 'x' }, @{ ticket = 'x' }, @{ root_identity = 'x' }, @{ leaf = $World.Leaf }) {
		$Note = [ordered]@{ kind = 'ollama-retire'; ticket = 'b' * 32; root_identity = $Id; identity = $World.Earlier.stage_identity; manifest_sha256 = $World.Earlier.manifest_sha256; leaf = 'old' }
		foreach ($Key in $Change.Keys) { $Note[$Key] = $Change[$Key] }
		Write-WindowsFile $Name ($Note | ConvertTo-Json)
		$Done = Remove-Earlier
		Assert-Equal @($Done.kept | ForEach-Object { $_.name, $_.error }) @(".retire-$('b' * 32).json", 'A foreign retirement journal cannot be followed.') (Format-Value $Change)
	}
	Assert-Equal @([Drive]::Held) @()
}

Test-Case 'a version is found by its release, and only when it is whole' {
	New-Disk
	Assert-Equal (Find-Version) ([ordered]@{ ok = $true; phase = 'missing' })
	[void](New-Version)
	$Target = $World.Published.version_path
	Assert-Equal @((Find-Version).phase, @([Drive]::Held)) @('published', @())
	$Real = [Drive]::At("$Target\prepared.json")
	$Text = [System.IO.File]::ReadAllText($Real)
	foreach ($Pair in @('"version":"1.2.3"', '"version":"1.2.4"'), @('"asset":"windows-amd64"', '"asset":"windows-arm64"'), @('"archive_sha256":"', '"archive_sha256":"0'), @('"catalogue_sha256":"', '"catalogue_sha256":"0')) {
		[System.IO.File]::WriteAllText($Real, $Text.Replace($Pair[0], $Pair[1]))
		Assert-Closed { Find-Version } 'An existing published version differs from its admitted release source.'
	}
	[System.IO.File]::WriteAllText($Real, $Text)
	Write-WindowsFile "$Target\ollama.exe" 'PROGRAM'
	Assert-Closed { Find-Version } 'A prepared runtime file changed before publication.'
	Write-WindowsFile "$Target\ollama.exe" 'program'
	[Drive]::Refuse('close', '-windows-amd64-' + (Get-Digest $World.Zip), 1, 6)
	Assert-Refused { Find-Version } 'Published inspection retains its exact stage lease.'
}

Complete-Test
