# tools/test/windows_scripts/test_ollama_files_admission.ps1

# ==============================================================================
# MODULE: Which Ollama Archive Is Accepted
# DESCRIPTION:
# What ollama_managed_files.ps1 refuses before it writes anything: a path that is
# ambiguous on Windows, a release that is not the pinned one, an archive that
# would write outside its folder, over itself, or more than it announced.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

Test-Case 'a failure is told with each cause and its numbers' {
	$Cause = [ComponentModel.Win32Exception]::new(5, 'inner')
	$Outer = [InvalidOperationException]::new("one`r`ntwo", $Cause)
	Assert-Equal (Get-OllamaFailureEvidence $Outer 'publish' 'install') ('stage=publish reason=install System.InvalidOperationException hresult=0x80131509 ' +
		'System.ComponentModel.Win32Exception hresult=0x80004005 win32=5 one two')
	$Deep = [Exception]::new('5'); foreach ($Number in 4, 3, 2, 1) { $Deep = [Exception]::new("$Number", $Deep) }
	Assert-Equal ([regex]::Matches((Get-OllamaFailureEvidence $Deep 'a' 'b'), 'System\.Exception')).Count 4 'four causes at most'
	Assert-Equal (Get-OllamaFailureEvidence ([Exception]::new('x')) 'a' 'b') 'stage=a reason=b System.Exception hresult=0x80131500 x'
}

Test-Case 'only an unambiguous path of this machine is accepted' {
	Assert-Equal (Assert-OllamaLocalPath 'C:\a b\c.d') 'C:\a b\c.d'
	foreach ($Path in '\\server\share', 'a\b', 'C:a', "C:\a`r", "C:\a`n", '/a') { Assert-Refused { Assert-OllamaLocalPath $Path } 'Managed paths must be absolute local Windows paths.' }
	foreach ($Path in 'C:\a\\b', 'C:\a\', 'C:\a\.\b', 'C:\a\..\b', 'C:\a.\b', 'C:\a \b', 'C:\a?b', 'C:\a:b', "C:\a`tb", 'C:\a/b') { Assert-Refused { Assert-OllamaLocalPath $Path } 'The managed path has an ambiguous native component.' }
}

Test-Case 'only a plain name inside the archive is accepted' {
	Assert-Equal (Assert-OllamaRelativePath 'lib\a b/c.dll') 'lib/a b/c.dll'
	foreach ($Name in '', '/a', '\a', 'a:b', "a$([char]0)b") { Assert-Refused { Assert-OllamaRelativePath $Name } 'The archive has a rooted, empty, control-bearing or alternate-stream path.' }
	Assert-Refused { Assert-OllamaRelativePath 'a/' } 'The normalized relative path cannot carry trailing separators.'
	foreach ($Name in 'a//b', '../a', 'a/..', './a', 'a./b', 'a /b', 'a/b.', 'a?', 'CON', 'con.txt', 'a/NUL', 'prn', 'aux.x', 'COM1', 'com9.a', 'LPT1', 'lpt9') {
		Assert-Refused { Assert-OllamaRelativePath $Name } 'The archive contains traversal, an ambiguous path or a reserved device.'
	}
	foreach ($Name in 'console', 'COM0', 'COM10', 'nul1', 'lpt', 'a.con') { Assert-Equal (Assert-OllamaRelativePath $Name) $Name }
}

<#
.SYNOPSIS
What the script reads of one entry with these attributes.
#>
function Read-Entry([string]$Name, [long]$Attributes = 0, [string]$Text = '') {
	New-Release ([ordered]@{ $Name = $Text }) @{} '1.2.3' @{ $Name = [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]$Attributes), 0) }
	$Zip = [System.IO.Compression.ZipArchive]::new([System.IO.MemoryStream]::new($World.Zip))
	try { return Get-OllamaEntryPath $Zip.Entries[0] } finally { $Zip.Dispose() }
}

Test-Case 'an entry is a plain file or folder, whatever system packed it' {
	New-Disk
	Assert-Equal (Read-Entry 'a/b' 0 'xyz') @{ path = 'a/b'; directory = $false; bytes = [long]3 }
	Assert-Equal (Read-Entry 'a/b/') @{ path = 'a/b'; directory = $true; bytes = [long]0 }
	Assert-Equal (Read-Entry 'a\b\').path 'a/b'
	Assert-Equal (Read-Entry 'a' 0x81ed0000L).directory $false 'a file of Unix'
	Assert-Equal (Read-Entry 'a/' 0x41ed0010L).directory $true 'a folder of Unix'
	$Linked = 'The archive contains a link, reparse point or nonregular native entry.'
	foreach ($Pair in @('a', 0xa1ff0000L), @('a', 0x400L), @('a', 0x11ff0000L), @('a', 0x41ed0000L), @('a/', 0x81ed0000L)) { Assert-Refused { Read-Entry $Pair[0] $Pair[1] } $Linked }
	Assert-Refused { Read-Entry 'a/' 0 'x' } 'An archive directory carries unexpected payload.'
	foreach ($Name in 'stage-owner.json', 'prepared.json', 'Prepared.json/x') { Assert-Refused { Read-Entry $Name } 'The archive collides with native ownership receipts.' }
	Assert-Equal (Read-Entry 'a/prepared.json').path 'a/prepared.json'
}

Test-Case 'two entries never claim one name' {
	$Of = { param([hashtable[]]$Items) Assert-OllamaArchiveNamespace $Items }
	& $Of @{ path = 'a'; directory = $true }, @{ path = 'a/b'; directory = $false }, @{ path = 'a/c/d'; directory = $false }
	Assert-Refused { & $Of @{ path = 'a'; directory = $true }, @{ path = 'A'; directory = $true } } 'The archive has colliding native paths.'
	foreach ($Pair in @('a', 'a/b'), @('a/b', 'a'), @('a/B', 'a/b/c'), @('a/b', 'a/b/c/d')) {
		Assert-Refused { & $Of @{ path = $Pair[0]; directory = $false }, @{ path = $Pair[1]; directory = $false } } 'The archive has a regular-file ancestor collision.'
	}
}

Test-Case 'the release is the exact file the application pins' {
	New-Disk
	$Open = { param($Asset = 'windows-amd64', $Digest = $World.Catalogue) Open-OllamaReleaseSource 'C:\app\releases.json' $Digest $Asset }
	$Source = & $Open
	Assert-Equal @($Source.version, $Source.asset, $Source.pin.bytes, $Source.catalogue_sha256, $Source.stream.CanRead) @('1.2.3', 'windows-amd64', [int64]$World.Zip.Length, $World.Catalogue, $true)
	Assert-Equal (Get-OllamaReleaseUrl $Source 'files.example.com') 'https://files.example.com/ollama/ollama/releases/download/v1.2.3/ollama-windows-amd64.zip'
	foreach ($Name in '', 'localhost', 'Files.example', 'a_b.example', '-a.example', 'a-.example', 'a.example/', "a.example`n", 'a..b') { Assert-Refused { Get-OllamaReleaseUrl $Source $Name } 'The release download requires the shared release host.' }
	$Source.stream.Dispose()
	foreach ($Pair in @('windows-amd64', $World.Catalogue.Substring(1)), @('windows-amd64', "$($World.Catalogue)`n"), @('linux-amd64', $World.Catalogue)) { Assert-Closed { & $Open $Pair[0] $Pair[1] } 'The captured canonical release source is invalid.' }
	Assert-Closed { & $Open 'windows-amd64' ('0' * 64) } 'The exact canonical release source changed.'
	$Unreadable = 'The selected canonical release receipt is unreadable.'
	foreach ($Change in @{ schema_version = 2 }, @{ version = '1.2' }, @{ version = "1.2.3`n" }, @{ version = 'v1.2.3' }, @{ sha256 = '0' * 63 }, @{ sha256 = "$('0' * 64)`n" }, @{ filename = 'ollama-linux-amd64.zip' }, @{ filename = "ollama-windows-amd64.zip`n" }, @{ bytes = 0 }, @{ bytes = -1 }, @{ bytes = '9' }, @{ bytes = 1.5 }) {
		New-Release -Change $Change
		Assert-Closed { & $Open } $Unreadable
	}
	New-Release -Change @{ filename = 'ollama-windows-arm64.zip' }
	Assert-Closed { & $Open } 'The selected archive basename disagrees with its canonical asset identity.'
	New-Release -Change @{ bytes = 1 }
	(& $Open).stream.Dispose()
}

<#
.SYNOPSIS
Reads the archive of the current release; gives the entries it admits.
#>
function Read-Archive([long]$Expanded = 0, [int]$Entries = 0) {
	$Archive = Read-OllamaPinnedArchive 'C:\app\releases.json' $World.Catalogue 'windows-amd64' 'C:\Profiles\me\Downloads\archive.zip' $Expanded $Entries
	try { return "$($Archive.total) " + (@($Archive.entries | ForEach-Object { $_.path + $(if ($_.directory) { '/' }) }) -join ' ') } finally { Close-OllamaPinnedArchive $Archive }
}

Test-Case 'the archive is the pinned one, within its limits, with one program in it' {
	New-Disk
	Assert-Equal (Read-Archive) '10 ollama.exe lib/ lib/runners/one.dll notes.txt'
	Assert-Equal @([Drive]::Held) @() 'what stays open'
	Assert-Equal (Read-Archive 10 4) '10 ollama.exe lib/ lib/runners/one.dll notes.txt' 'its exact limits'
	$Many = 'The archive exceeds its admitted entry budget or contains nothing.'
	Assert-Closed { Read-Archive 0 3 } $Many
	Assert-Closed { Read-Archive 9 0 } 'The archive exceeds its admitted expanded byte budget.'
	foreach ($Pair in @(-1, 0), @(0, -1)) { Assert-Closed { Read-Archive $Pair[0] $Pair[1] } 'The captured archive bounds are invalid.' }
	New-Release ([ordered]@{})
	Assert-Closed { Read-Archive } $Many
	$Twice = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
	foreach ($Name in 'ollama.exe', 'Lib/a', 'lib/A') { $Twice.Add($Name, 'x') }
	New-Release $Twice
	Assert-Closed { Read-Archive } 'The archive has colliding native paths.'
	New-Release ([ordered]@{ 'ollama.exe' = 'x'; 'a' = '1'; 'a/b' = '2' })
	Assert-Closed { Read-Archive } 'The archive has a regular-file ancestor collision.'
	foreach ($Entries in ([ordered]@{ 'other.exe' = 'x' }), ([ordered]@{ 'ollama.exe' = '' }), ([ordered]@{ 'ollama.exe/' = '' }), ([ordered]@{ 'bin/ollama.exe' = 'x' })) {
		New-Release $Entries
		Assert-Closed { Read-Archive } 'The complete portable archive lacks one regular CLI.'
	}
	foreach ($Change in @{ sha256 = '0' * 64 }, @{ bytes = 1 }) {
		New-Release -Change $Change
		Assert-Closed { Read-Archive } 'The exact pinned archive bytes or SHA-256 do not match.'
	}
}

Complete-Test
