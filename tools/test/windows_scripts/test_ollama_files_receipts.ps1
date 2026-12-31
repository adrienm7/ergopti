# tools/test/windows_scripts/test_ollama_files_receipts.ps1

# ==============================================================================
# MODULE: What an Ollama Receipt Must Say
# DESCRIPTION:
# ollama_managed_files.ps1 over receipts and journals changed field by field,
# whose digest is the one it is given: each field alone is enough to refuse.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

$Stage = "$ManagedFolder\.stage-$Ticket"
$Journal = "$ManagedFolder\.creation-$Ticket.jsonl"
$Versions = "$ManagedFolder\versions"

<#
.SYNOPSIS
Rewrites the receipt of a fresh stage, then opens that stage by its new digest; gives the refusal, or nothing.
#>
function Open-Changed([scriptblock]$Change) {
	New-Disk
	$World.Receipt = New-Stage
	$File = [Drive]::At("$Stage\prepared.json")
	$Said = [System.IO.File]::ReadAllText($File) | ConvertFrom-Json
	& $Change $Said
	$Text = $Said | ConvertTo-Json -Depth 9 -Compress
	[System.IO.File]::WriteAllText($File, $Text)
	[Spoken]::Clear()
	try {
		return Use-Root { param($Root) $Open = Open-OllamaPreparedStage $Root $Ticket $World.Receipt.stage_identity (Get-Digest ([System.Text.Encoding]::UTF8.GetBytes($Text))); Close-OllamaPreparedStage $Open; 'opened' }
	} catch { return $_.Exception.Message } finally { Assert-Equal @(@([Drive]::Held), [Spoken]::Error()) @(@(), '') 'what stays open, and is said' }
}

Test-Case 'a receipt owns its stage by each of its fields' {
	Assert-Equal (Open-Changed { }) 'opened'
	Assert-Equal (Open-Changed { $args[0].asset = 'windows-arm64' }) 'opened'
	foreach ($Change in { $args[0].kind = 'other' }, { $args[0].ticket = '0' * 32 }, { $args[0].identity = 'x' }, { $args[0].root_identity = 'x' }, { $args[0].version = '1.2' }, { $args[0].version = 'v1.2.3' }, { $args[0].asset = 'linux-amd64' }, { $args[0].archive_sha256 = 'x' }) { Assert-Equal (Open-Changed $Change) 'The prepared receipt does not own this stage.' "$Change" }
}

Test-Case 'a folder of a receipt is named once, with its identity' {
	Assert-Equal (Open-Changed { $args[0].directories += 'LIB' }) 'The prepared receipt contains colliding directories.'
	Assert-Equal (Open-Changed { $args[0].files += $args[0].files[0] }) 'The prepared receipt contains colliding files.'
	foreach ($Change in { $args[0].directory_identities.PSObject.Properties.Remove('lib') }, { $args[0].directory_identities.lib = 'x' }) { Assert-Equal (Open-Changed $Change) 'A prepared directory identity changed before publication or cleanup.' "$Change" }
}

Test-Case 'a version stands under the name its receipt gives, and is followed there' {
	New-Disk
	$World.Receipt = New-Stage
	Use-Root {
		param($Root)
		$Open = Open-OllamaPreparedStage $Root $Ticket $World.Receipt.stage_identity $World.Receipt.manifest_sha256
		$World.Published = Publish-OllamaPreparedStage $Root $Open
		Assert-Equal @($Open.path, $Open.owned_files['ollama.exe'].CanRead) @($World.Published.version_path, $true) 'where the stage is now, and its files'
		Close-OllamaPreparedStage $Open
	}
	$Native = 'Ergopti.Ollama.ManagedNative' -as [type]
	$Open = { param($Path) $Handle = $Native::OpenDirectory($Path, $true); try { Use-Root { param($Root) $Checked = Open-OllamaPreparedStage $Root $Ticket $World.Receipt.stage_identity $World.Receipt.manifest_sha256 $false $Path $Handle; Close-OllamaPreparedChildren $Checked; Assert-Equal @($Checked.streams.Count, $Checked.directory_handles.Count) @(0, 0) 'what a move must not find open'; 'opened' } } finally { [void]$Native::CloseHandle($Handle) } }
	Assert-Equal (& $Open $World.Published.version_path) 'opened'
	[System.IO.Directory]::Move([Drive]::At($World.Published.version_path), [Drive]::At("$Versions\other"))
	Assert-Refused { & $Open "$Versions\other" } 'The published target differs from its exact prepared source.'
}

<#
.SYNOPSIS
Rewrites the bytes of the journal of a fresh stage, then erases by it; gives the phase, or that it was refused.
#>
function Remove-ByJournal([scriptblock]$Change, [string]$Asset = 'windows-amd64') {
	New-Disk
	[void](New-Stage)
	$File = [Drive]::At($Journal)
	[byte[]]$Bytes = & $Change ([System.IO.File]::ReadAllBytes($File))
	[System.IO.File]::WriteAllBytes($File, $Bytes)
	$Native = 'Ergopti.Ollama.ManagedNative' -as [type]
	$Held = $Native::OpenRegularFile($Journal, $false); $Identity = $Native::Identity($Held.SafeFileHandle.DangerousGetHandle()); $Held.Dispose()
	try { return (Use-Root { param($Root) Remove-OllamaPartialStage $Root $Ticket $Identity (Get-Digest $Bytes) }).phase } catch { return 'refused' } finally { Assert-Equal @([Drive]::Held) @() 'what stays open' }
}

Test-Case 'a journal is whole text in one encoding, for either archive' {
	$Text = { param($Bytes) [System.Text.Encoding]::UTF8.GetString($Bytes) }
	Assert-Equal (Remove-ByJournal { param($Bytes) , $Bytes }) 'retired'
	Assert-Equal (Remove-ByJournal { param($Bytes) , [System.Text.Encoding]::UTF8.GetBytes((& $Text $Bytes).Replace('windows-amd64', 'windows-arm64')) }) 'retired'
	Assert-Equal (Remove-ByJournal { param($Bytes) , ([byte[]](0xff, 0xfe) + [System.Text.Encoding]::Unicode.GetBytes((& $Text $Bytes))) }) 'refused'
	# A name no file has: it would be taken for a file that is already gone.
	Assert-Equal (Remove-ByJournal { param($Bytes) $All = (& $Text $Bytes); $Count = $All.TrimEnd("`n").Split("`n").Count; , [System.Text.Encoding]::Latin1.GetBytes($All + '{"kind":"file-intent","sequence":' + $Count + ',"path":"gone' + [char]0xff + '","identity":""}' + "`n") }) 'refused'
}

Test-Case 'a folder that is gone hides none of the others' {
	New-Disk
	New-Release ([ordered]@{ 'ollama.exe' = 'program'; 'a/one' = '1'; 'bb/two' = '2' })
	$Receipt = New-Stage
	[System.IO.Directory]::Delete([Drive]::At("$Stage\a"), $true)
	Assert-Equal (Use-Root { param($Root) Remove-OllamaPartialStage $Root $Ticket $Receipt.creation_wal_identity $Receipt.creation_wal_sha256 }).phase 'retired'
	Assert-Equal (Get-WindowsTree $ManagedFolder) @('root-owner.json', 'versions')
}

Test-Case 'a stage whose removal was cut is removed whole at the next one' {
	New-Disk
	New-Release ([ordered]@{ 'ollama.exe' = 'program'; 'a/one' = '1'; 'bb/two' = '2' })
	$World.Receipt = New-Stage
	$Erase = { Use-Root { param($Root) (Remove-OllamaPreparedStage $Root $Ticket $World.Receipt.stage_identity $World.Receipt.manifest_sha256).phase } }
	[Drive]::Refuse('erase', "$Stage\bb", -1, 5)
	$Said = 'retired'; try { $Said = & $Erase } catch { $Said = 'refused' }
	[Drive]::Allow()
	Assert-Equal $Said 'refused'
	if ([System.IO.Directory]::Exists([Drive]::At("$Stage\a"))) { [System.IO.Directory]::Delete([Drive]::At("$Stage\a"), $true) }
	Assert-Equal @((& $Erase), (Get-WindowsTree $ManagedFolder)) @('retired', @(".creation-$Ticket.jsonl", 'root-owner.json', 'versions'))
}

Test-Case 'a receipt that misses a field is refused by the name of that field' {
	& {
		Set-StrictMode -Off
		. $Files
		Assert-Equal ((Open-Changed { $args[0].PSObject.Properties.Remove('kind') }) -match "'kind'") $true
	}
}

Test-Case 'a journal holds its lines and nothing around them' {
	Assert-Equal (Remove-ByJournal { param($Bytes) , ([byte[]](0xef, 0xbb, 0xbf) + $Bytes) }) 'refused' 'a mark before them'
	Assert-Equal (Remove-ByJournal { param($Bytes) , ($Bytes + [System.Text.Encoding]::ASCII.GetBytes("  `n")) }) 'refused' 'a blank one after them'
}

Test-Case 'of two folders that are wrong, the shortest name is told' {
	New-Disk
	New-Release ([ordered]@{ 'ollama.exe' = 'program'; 'a/b/y' = '1'; 'c/x' = '2' })
	[void](New-Stage)
	$File = [Drive]::At($Journal)
	$Lines = [System.IO.File]::ReadAllText($File).TrimEnd("`n").Split("`n")
	$Of = { param($Line, $Path) ($Line | ConvertFrom-Json).kind -match '^directory' -and ($Line | ConvertFrom-Json).path -ceq $Path }
	$Moved = @($Lines | Select-Object -Skip 1 | Where-Object { & $Of $_ 'c' })
	$Others = @($Lines | Select-Object -Skip 1 | Where-Object { -not (& $Of $_ 'c') -and -not ((& $Of $_ 'a/b') -and $_.Contains('owned')) })
	$Rank = 0
	$Text = (@($Lines[0]) + @($Others + $Moved | ForEach-Object { $Rank++; $_ -creplace '"sequence":\d+', "`"sequence`":$Rank" })) -join "`n"
	[System.IO.File]::WriteAllText($File, "$Text`n")
	$Folder = [Drive]::At("$Stage\c"); [System.IO.Directory]::Move($Folder, "$($World.Folder)/moved"); [void][System.IO.Directory]::CreateDirectory($Folder); [Drive]::SetList("$Stage\c", $Private)
	$Native = 'Ergopti.Ollama.ManagedNative' -as [type]
	$Held = $Native::OpenRegularFile($Journal, $false); $Identity = $Native::Identity($Held.SafeFileHandle.DangerousGetHandle()); $Held.Dispose()
	Assert-Refused { Use-Root { param($Root) Remove-OllamaPartialStage $Root $Ticket $Identity (Get-Digest ([System.IO.File]::ReadAllBytes($File))) } } 'Partial cleanup refuses a replacement child directory.'
}

Complete-Test
