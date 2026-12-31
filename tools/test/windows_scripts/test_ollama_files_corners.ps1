# tools/test/windows_scripts/test_ollama_files_corners.ps1

# ==============================================================================
# MODULE: The Limits of the Ollama Files
# DESCRIPTION:
# ollama_managed_files.ps1 without its inputs, over the paths at the edge of what
# it takes, and after an erasure that was cut among several folders.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

Test-Case 'a program that is told nothing does nothing, and says so' {
	New-Disk
	& { $ErrorActionPreference = 'Continue'; Set-StrictMode -Off; & $Files }
	$Said = [Spoken]::Out().Substring(1) | ConvertFrom-Json
	Assert-Equal @($LASTEXITCODE, $Said.error, $Said.ticket) @(1, 'An explicit native file operation is required.', '')
}

Test-Case 'a path is refused for its first name too' {
	foreach ($Path in 'C:\\a', 'C:\|a', 'C:\a\|b', 'C:\ \a', 'C:\.\a') { Assert-Refused { Assert-OllamaLocalPath $Path } 'The managed path has an ambiguous native component.' }
	Assert-Equal (Assert-OllamaLocalPath 'C:\a') 'C:\a' 'one letter is a name'
}

Test-Case 'a folder is only made with a journal' {
	New-Disk
	Assert-Refused { Hold-OllamaStageDirectories $ManagedFolder @('new') $true } 'Directory creation requires its exact durable call-scoped journal.'
}

Test-Case 'an erasure that was cut among several folders is finished' {
	New-Disk
	New-Release ([ordered]@{ 'ollama.exe' = 'program'; 'a/one' = '1'; 'bb/two' = '2'; 'ccc/three' = '3' })
	$Receipt = New-Stage
	[Drive]::Refuse('erase', '\a', 1, 32)
	$Remove = { Use-Root { param($Root) Remove-OllamaPreparedStage $Root $Ticket $Receipt.stage_identity $Receipt.manifest_sha256 } }
	try { [void](& $Remove) } catch { $null = $_ }
	Assert-Equal @((Get-WindowsTree $ManagedFolder) | Where-Object { $_ -match '^\.stage-[0-9a-f]+/' } | ForEach-Object { $_.Split('/')[-1] }) @('a') 'the longest names go first'
	Assert-Equal (& $Remove).phase 'retired'
	Assert-Equal @((Get-WindowsTree $ManagedFolder), @([Drive]::Held)) @(@(".creation-$Ticket.jsonl", 'root-owner.json', 'versions'), @())
}

$Leases = { param($Ending) @([Drive]::Calls | Where-Object { $_ -match '^(?:lease|hold|observe|read) ' -and $_.EndsWith($Ending) } | ForEach-Object { $_ -creplace ' C:\\.*$', '' }) }
$Everyone = 'S-1-1-0'

Test-Case 'what will be moved or erased is held as such' {
	New-Disk
	$Receipt = New-Stage
	foreach ($Ending in '\lib', ".stage-$Ticket") { Assert-Equal (& $Leases $Ending) 'lease folder' "while it is made, $Ending" }
	[Drive]::Calls.Clear()
	[Drive]::Refuse('erase', '\lib', 1, 32)
	$Remove = { Use-Root { param($Root) Remove-OllamaPreparedStage $Root $Ticket $Receipt.stage_identity $Receipt.manifest_sha256 } }
	try { [void](& $Remove) } catch { $null = $_ }
	foreach ($Ending in '\lib', ".stage-$Ticket") { Assert-Equal (& $Leases $Ending) 'lease folder' "while it is erased, $Ending" }
	[Drive]::Calls.Clear()
	$Said = ''; try { [void](Use-Root { param($Root) Open-OllamaPreparedStage $Root $Ticket $Receipt.stage_identity $Receipt.manifest_sha256 }) } catch { $Said = $_.Exception.Message }
	Assert-Equal $Said 'A retiring stage cannot be published.' 'nor is a half erased one admitted unless it is asked for'
	[void](& $Remove)
	Assert-Equal (& $Leases ".cleanup-$Ticket.json") 'lease'
}

Test-Case 'a version that runs is only looked at, down to its last file' {
	New-Disk
	$Receipt = New-Version
	$Published = $World.Published.version_path
	$Native = 'Ergopti.Ollama.ManagedNative' -as [type]
	foreach ($Looks in $true, $false) {
		[Drive]::Calls.Clear()
		$Handle = $Native::OpenObservedDirectory($Published)
		try { Use-Root { param($Root) Close-OllamaPreparedChildren (Open-OllamaPreparedStage $Root $Ticket $Receipt.stage_identity $Receipt.manifest_sha256 $false $Published $Handle $Looks) } }
		finally { [void]$Native::CloseHandle($Handle) }
		$How = if ($Looks) { 'observe' } else { 'lease' }
		Assert-Equal @((& $Leases '\lib'), (& $Leases '\ollama.exe'), (& $Leases '\prepared.json')) @("$How folder", $How, $How) "looked at only: $Looks"
	}
}

Test-Case 'a refusal names what it could not close, and only that' {
	foreach ($Stuck in $false, $true) {
		New-Disk
		$Receipt = New-Stage
		[Spoken]::Clear(); [Drive]::SetList("$ManagedFolder\.stage-$Ticket\lib\runners", 'O:BAD:P')
		if ($Stuck) { [Drive]::Refuse('close', '\lib', 1, 6) }
		$Said = ''; try { [void](Use-Root { param($Root) Open-OllamaPreparedStage $Root $Ticket $Receipt.stage_identity $Receipt.manifest_sha256 }) } catch { $Said = $_.Exception.Message }
		Assert-Equal @($Said, [Spoken]::Error().Trim()) @('The managed directory has untrusted owner or inheritance.', $(if ($Stuck) { 'Nested directory refusal retains exact native close debt.' } else { '' }))
	}
}

Test-Case 'a receipt is whole text, and ends its line' {
	New-Disk
	[void](New-Stage)
	foreach ($Name in 'stage-owner.json', 'prepared.json') { Assert-Equal ([System.IO.File]::ReadAllText([Drive]::At("$ManagedFolder\.stage-$Ticket\$Name")).EndsWith("}`n")) $true $Name }
	$Marker = [Drive]::At("$ManagedFolder\root-owner.json")
	$Text = [System.IO.File]::ReadAllText($Marker)
	[System.IO.File]::WriteAllText($Marker, $Text, [System.Text.UTF8Encoding]::new($true))
	Assert-Equal (Use-Root { param($Root) $Root.path }) $ManagedFolder 'a mark that says it is UTF-8 is no part of it'
	[System.IO.File]::WriteAllBytes($Marker, [System.Text.Encoding]::Latin1.GetBytes($Text.TrimEnd().TrimEnd('}') + ',"more":"' + [char]0xff + '"}'))
	$Said = $null; try { [void](Use-Root { }) } catch { $Said = $_ }
	Assert-Equal ($null -ne $Said) $true 'bytes that are no text are refused'
}

Test-Case 'every grant on the folder above is read, whatever comes before it' {
	$Parent = "$Local\$AppName"
	foreach ($Rules in "(D;;FA;;;$Everyone)(A;;FA;;;$Everyone)", "(A;;1200a9;;;$Everyone)(A;;FA;;;$Everyone)", "(A;OICIID;FA;;;$Everyone)") {
		New-Disk
		[Drive]::SetList($Parent, "O:${Sid}D:$Rules")
		Assert-Closed { Open-OllamaManagedRoot $ManagedFolder } 'The managed root parent lets another principal write, delete or re-permission it.'
	}
}

<#
.SYNOPSIS
Reads the pinned archive under these budgets; gives how many entries it admits.
#>
function Read-Archive([long]$Bytes = 0, [int]$Entries = 0, [string]$Asset = 'windows-amd64') {
	$Read = Read-OllamaPinnedArchive 'C:\app\releases.json' $World.Catalogue $Asset 'C:\Profiles\me\Downloads\archive.zip' $Bytes $Entries
	try { return $Read.entries.Count } finally { Close-OllamaPinnedArchive $Read }
}

Test-Case 'one is a budget, and one byte is a program' {
	New-Disk
	Assert-Refused { Read-Archive 0 1 } 'The archive exceeds its admitted entry budget or contains nothing.'
	Assert-Refused { Read-Archive 1 } 'The archive exceeds its admitted expanded byte budget.'
	New-Release ([ordered]@{ 'ollama.exe' = 'x' }) @{} '1.2.3' @{ 'ollama.exe' = 1 }
	Assert-Equal (Read-Archive 1 1) 1 'a read-only file is a plain one'
	[void](New-Stage)
	Assert-Equal ([System.IO.File]::ReadAllText([Drive]::At("$ManagedFolder\.stage-$Ticket\ollama.exe"))) 'x'
}

Test-Case 'the archive of the other processor is one too' {
	New-Disk
	$Text = [System.IO.File]::ReadAllText([Drive]::At('C:\app\releases.json')).Replace('windows-amd64', 'windows-arm64')
	Write-WindowsFile 'C:\app\releases.json' $Text
	$World.Catalogue = Get-Digest ([System.Text.Encoding]::UTF8.GetBytes($Text))
	Assert-Equal (Read-Archive 0 0 'windows-arm64') 4
}

Test-Case 'a name that starts with what Windows refuses is refused' {
	Assert-Refused { Assert-OllamaRelativePath '|a' } 'The archive contains traversal, an ambiguous path or a reserved device.'
}

Test-Case 'an archive that is not there is told as such' {
	New-Disk
	[System.IO.File]::Delete([Drive]::At('C:\Profiles\me\Downloads\archive.zip'))
	$Said = $null; try { [void](Read-Archive) } catch { $Said = $_.Exception.GetBaseException() }
	Assert-Equal @($Said.GetType().Name, $Said.NativeErrorCode, @([Drive]::Held)) @('Win32Exception', 2, @())
}

Test-Case 'the lengths an archive declares cannot run over' {
	New-Disk
	New-Release ([ordered]@{ 'ollama.exe' = 'x'; 'two' = 'x' })
	$Real = ${function:Get-OllamaEntryPath}
	try {
		${function:Get-OllamaEntryPath} = { param($Entry) @{ path = $Entry.FullName; directory = $false; bytes = [long]$World.Sizes[$Entry.FullName] } }
		$World.Sizes = @{ 'ollama.exe' = [long]::MaxValue - 5; two = 5 }
		Assert-Equal (Read-Archive) 2 'the largest sum'
		foreach ($Size in 6, [long]::MaxValue, -1) { $World.Sizes.two = $Size; Assert-Refused { Read-Archive } 'The archive length sum overflowed.' }
	} finally { ${function:Get-OllamaEntryPath} = $Real }
}

Test-Case 'a file longer or shorter than it was declared is refused' {
	$Prepare = { Use-Root { param($Root)
			$Archive = Read-OllamaPinnedArchive 'C:\app\releases.json' $World.Catalogue 'windows-amd64' 'C:\Profiles\me\Downloads\archive.zip' 0 0
			try { $Archive.entries[0].bytes = [long]$World.Declared; Prepare-OllamaManagedStage $Root $Archive $Ticket } finally { Close-OllamaPinnedArchive $Archive } } }
	foreach ($Row in @(70000, 65540, 'An extracted stream exceeded its verified declared length.'), @(7, 3, 'An extracted stream exceeded its verified declared length.'), @(7, 8, 'An extracted stream ended before its verified declared length.')) {
		New-Disk
		New-Release ([ordered]@{ 'ollama.exe' = 'x' * $Row[0] })
		$World.Declared = $Row[1]
		Assert-Refused $Prepare $Row[2]
	}
	New-Disk; $World.Declared = 7
	Assert-Equal @((& $Prepare).phase, [Spoken]::Out()) @('prepared', '') 'and it prints nothing unless it is asked to'
}

Test-Case 'an empty folder of the archive is made too' {
	New-Disk
	New-Release ([ordered]@{ 'ollama.exe' = 'x'; 'kept/empty/' = '' })
	[void](New-Stage)
	Assert-Equal @((Get-WindowsTree "$ManagedFolder\.stage-$Ticket") -ccontains 'kept/empty') @($true)
}

Test-Case 'folders are made before what they hold, however many there are' {
	New-Disk
	$Entries = [ordered]@{ 'ollama.exe' = 'x' }
	$Entries[((1..20 | ForEach-Object { "d$_" }) -join '/') + '/end'] = 'x'
	New-Release $Entries
	Assert-Equal (New-Stage).phase 'prepared'
}

Test-Case 'two names that are one are told first' {
	New-Disk
	$Entries = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
	foreach ($Name in 'ollama.exe', 'a', 'A', '../x') { $Entries.Add($Name, 'x') }
	New-Release $Entries
	Assert-Refused { Read-Archive } 'The archive has colliding native paths.'
}

Test-Case 'what is left of a file that is too long is one whole block' {
	New-Disk
	New-Release ([ordered]@{ 'ollama.exe' = 'x' * 70000 })
	try { [void](Use-Root { param($Root)
				$Archive = Read-OllamaPinnedArchive 'C:\app\releases.json' $World.Catalogue 'windows-amd64' 'C:\Profiles\me\Downloads\archive.zip' 0 0
				try { $Archive.entries[0].bytes = [long]65536; Prepare-OllamaManagedStage $Root $Archive $Ticket } finally { Close-OllamaPinnedArchive $Archive } }) } catch { $null = $_ }
	Assert-Equal ([System.IO.FileInfo]::new([Drive]::At("$ManagedFolder\.stage-$Ticket\ollama.exe"))).Length ([long]65536)
}

Test-Case 'a receipt that says nothing is told by what it lacks' {
	New-Disk
	Use-Root { }
	Write-WindowsFile "$ManagedFolder\root-owner.json" '{}'
	$Said = ''; try { Use-Root { } } catch { $Said = $_.Exception.Message }
	Assert-Equal ($Said -match "'kind'") $true $Said
}

Test-Case 'an identity nobody gave is an empty one' {
	New-Disk
	$Id = Use-Root { param($Root) $Root.identity }
	Write-WindowsFile "$ManagedFolder\.cleanup-$Ticket.json" ([ordered]@{ kind = 'ollama-cleanup'; ticket = $Ticket; identity = ''; root_identity = $Id; manifest_sha256 = '' } | ConvertTo-Json)
	[Spoken]::Clear()
	& { $ErrorActionPreference = 'Continue'; Set-StrictMode -Off; & $Files -Action cleanup -ManagedRoot $ManagedFolder -TicketId $Ticket }
	Assert-Equal ([Spoken]::Out().Substring(1) | ConvertFrom-Json).phase 'retired'
}

Complete-Test
