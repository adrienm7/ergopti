# tools/test/windows_scripts/lib/ollama_files.ps1

# ==============================================================================
# MODULE: A Managed Ollama on the Windows Disk of a Test
# DESCRIPTION:
# The pinned release, its archive and the managed folder ollama_managed_files.ps1
# works in, each as the shipped code makes them. Dot-sourced after world.ps1 and
# windows_disk.ps1.
# ==============================================================================

. (Microsoft.PowerShell.Management\Join-Path $PSScriptRoot 'product.ps1')
$Local = 'C:\Profiles\me\AppData\Local'
$ManagedFolder = "$Local\$AppName\ollama"
$Sid = 'S-1-5-21-7'
$Private = "O:${Sid}D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;${Sid})"
$Ticket = '0123456789abcdef0123456789abcdef'
$Files = Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama_managed_files.ps1'
. $Files

function Get-Digest([byte[]]$Bytes) { return [BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash($Bytes)).Replace('-', '').ToLowerInvariant() }

<#
.SYNOPSIS
An archive of these entries, a folder's name ending with « / », and the release that pins it.
#>
function New-Release([Collections.IDictionary]$Entries = [ordered]@{ 'ollama.exe' = 'program'; 'lib/' = ''; 'lib/runners/one.dll' = 'one'; 'notes.txt' = '' }, [hashtable]$Change = @{}, [string]$Version = '1.2.3', [hashtable]$Attributes = @{}) {
	$Memory = [System.IO.MemoryStream]::new()
	$Zip = [System.IO.Compression.ZipArchive]::new($Memory, [System.IO.Compression.ZipArchiveMode]::Create, $true)
	foreach ($Name in $Entries.Keys) {
		$Entry = $Zip.CreateEntry($Name)
		$Entry.ExternalAttributes = [int]$Attributes[$Name]
		# The time of an entry is in its bytes: a digest must not change with the clock.
		$Entry.LastWriteTime = [System.DateTimeOffset]::new(2030, 1, 2, 3, 4, 6, [System.TimeSpan]::Zero)
		$Stream = $Entry.Open(); $Bytes = [System.Text.Encoding]::UTF8.GetBytes($Entries[$Name]); $Stream.Write($Bytes, 0, $Bytes.Length); $Stream.Dispose()
	}
	$Zip.Dispose()
	$World.Zip = $Memory.ToArray()
	$Pin = [ordered]@{ filename = 'ollama-windows-amd64.zip'; sha256 = Get-Digest $World.Zip; bytes = $World.Zip.Length }
	$Catalogue = [ordered]@{ schema_version = 1; version = $Version; assets = [ordered]@{ 'windows-amd64' = $Pin } }
	foreach ($Key in $Change.Keys) { if ($Pin.Contains($Key)) { $Pin[$Key] = $Change[$Key] } else { $Catalogue[$Key] = $Change[$Key] } }
	$Text = $Catalogue | ConvertTo-Json -Depth 5
	Write-WindowsFile 'C:\app\releases.json' $Text
	Write-WindowsFile 'C:\Profiles\me\Downloads\archive.zip' ''
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\Profiles\me\Downloads\archive.zip'), $World.Zip)
	$World.Catalogue = Get-Digest ([System.Text.Encoding]::UTF8.GetBytes($Text))
}

<#
.SYNOPSIS
An empty disk with the user's folders, whose parent folder of the managed one is theirs.
#>
function New-Disk {
	[Drive]::Clear($World.Folder); [Spoken]::Clear()
	foreach ($Entry in [System.IO.Directory]::GetFileSystemEntries($World.Folder)) {
		if ([System.IO.File]::Exists($Entry)) { [System.IO.File]::Delete($Entry) } else { [System.IO.Directory]::Delete($Entry, $true) }
	}
	Write-WindowsFile "$Local\$AppName\settings.toml" ''
	[Drive]::SetList("$Local\$AppName", "O:${Sid}D:(A;OICIID;FA;;;SY)(A;OICIID;FA;;;BA)(A;OICIID;FA;;;${Sid})")
	New-Release
}

<#
.SYNOPSIS
Runs a body over the managed folder, held open as the script holds it.
#>
function Use-Root([scriptblock]$Body, [bool]$Create = $true) {
	$Root = Open-OllamaManagedRoot $ManagedFolder $Create
	try { return & $Body $Root } finally { Close-OllamaManagedRoot $Root }
}

<#
.SYNOPSIS
Prepares the pinned archive as a stage; gives its receipt.
#>
function New-Stage([string]$Name = $Ticket, [bool]$Told = $false, [scriptblock]$After = $null) {
	return Use-Root {
		param($Root)
		$Archive = Read-OllamaPinnedArchive 'C:\app\releases.json' $World.Catalogue 'windows-amd64' 'C:\Profiles\me\Downloads\archive.zip' 0 0
		try { return Prepare-OllamaManagedStage $Root $Archive $Name $Told $After } finally { Close-OllamaPinnedArchive $Archive }
	}
}

<#
.SYNOPSIS
Prepares and publishes the pinned archive; gives the receipt of the stage.
#>
function New-Version([string]$Name = $Ticket) {
	$Receipt = New-Stage $Name
	$World.Published = Use-Root {
		param($Root)
		$Stage = Open-OllamaPreparedStage $Root $Name $Receipt.stage_identity $Receipt.manifest_sha256
		try { return Publish-OllamaPreparedStage $Root $Stage } finally { Close-OllamaPreparedStage $Stage }
	}
	return $Receipt
}

<#
.SYNOPSIS
Requires a body to refuse with these words and to leave nothing open.
#>
function Assert-Closed([scriptblock]$Body, [string]$Words) {
	Assert-Refused $Body $Words
	Assert-Equal @([Drive]::Held) @() "what stays open after « $Words »"
}
