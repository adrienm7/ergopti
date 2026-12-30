# tools/test/windows_scripts/test_ollama_files_program.ps1

# ==============================================================================
# MODULE: The Ollama File Program as the Driver Starts It
# DESCRIPTION:
# ollama_managed_files.ps1 run whole for each of its actions: the bytes it prints,
# its status, and the receipt that lets the driver clean up after a refusal.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

<#
.SYNOPSIS
Runs the program; gives its status and each line it printed, read as JSON.
#>
function Invoke-Files([string]$Action, [hashtable]$Change = @{}) {
	[Spoken]::Clear()
	$Given = @{ Action = $Action; ManagedRoot = $ManagedFolder; CataloguePath = 'C:\app\releases.json'; CatalogueSha256 = $World.Catalogue; AssetId = 'windows-amd64'; ArchivePath = 'C:\Profiles\me\Downloads\archive.zip'; TicketId = $Ticket }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	$ErrorActionPreference = 'Continue'
	Set-StrictMode -Off
	$global:LASTEXITCODE = 0
	$Printed = & $Files @Given
	$Code = $LASTEXITCODE
	Assert-Equal $Printed $null 'what leaves by another way'
	Assert-Equal @([Drive]::Held) @() "what $Action leaves open"
	$Bytes = [Spoken]::Out()
	Assert-Equal $Bytes[0] ([char]0xFEFF) 'the first character, which tells the reader the text is UTF-8'
	Assert-Equal $Bytes.IndexOf([char]0xFEFF, 1) (-1) 'and it comes once'
	return @{ code = $Code; lines = @($Bytes.Substring(1).Trim().Split("`n") | ForEach-Object { $_ | ConvertFrom-Json }) }
}

Test-Case 'a version is prepared, published, found and removed by six runs' {
	New-Disk
	$Run = Invoke-Files 'inspect'
	Assert-Equal @($Run.code, $Run.lines[0].ok, $Run.lines[0].phase) @(0, $true, 'missing')
	Assert-Equal (Get-WindowsTree "$Local\$AppName") @('settings.toml') 'looking makes nothing'
	$Run = Invoke-Files 'prepare'
	Assert-Equal @($Run.code, $Run.lines.Count, $Run.lines[0].phase, $Run.lines[1].phase, $Run.lines[1].ok) @(0, 2, 'creation-owned', 'prepared', $true)
	$Receipt = $Run.lines[1]
	$Run = Invoke-Files 'inspect'
	Assert-Equal @($Run.code, $Run.lines[0].phase) @(0, 'missing') 'a stage is no version'
	$Run = Invoke-Files 'publish' @{ StageIdentity = $Receipt.stage_identity; ManifestSha256 = $Receipt.manifest_sha256 }
	Assert-Equal @($Run.code, $Run.lines[0].phase) @(0, 'published')
	$Run = Invoke-Files 'inspect'
	Assert-Equal @($Run.code, $Run.lines[0].phase, $Run.lines[0].executable) @(0, 'published', "$($Run.lines[0].version_path)\ollama.exe")
	$Run = Invoke-Files 'cleanup_partial' @{ CreationWalIdentity = $Receipt.creation_wal_identity; CreationWalSha256 = $Receipt.creation_wal_sha256 }
	Assert-Equal @($Run.code, $Run.lines[0].phase) @(0, 'retired')
	$Run = Invoke-Files 'retire_versions'
	Assert-Equal @($Run.code, $Run.lines[0].phase, @($Run.lines[0].removed)) @(0, 'versions_retired', @())
	Assert-Equal @((Get-WindowsTree $ManagedFolder) | Where-Object { $_ -notmatch '/' }) @('root-owner.json', 'versions') 'what remains'
}

Test-Case 'a stage nobody wants any more is removed' {
	New-Disk
	$Receipt = (Invoke-Files 'prepare').lines[1]
	$Run = Invoke-Files 'cleanup' @{ StageIdentity = $Receipt.stage_identity; ManifestSha256 = $Receipt.manifest_sha256 }
	Assert-Equal @($Run.code, $Run.lines[0].phase, $Run.lines[0].ticket) @(0, 'retired', $Ticket)
}

Test-Case 'the receipt of a runtime is removed' {
	New-Disk
	$Id = Use-Root { param($Root) $Root.identity }
	$Runtime = 'f' * 32
	$Text = '{"runtime_ticket":"' + $Runtime + '","ticket":"' + $Ticket + '","root_identity":"' + $Id + '","child_created_filetime":7}'
	Write-WindowsFile "$ManagedFolder\.runtime-$Runtime.json" $Text
	$Native = 'Ergopti.Ollama.ManagedNative' -as [type]
	$Stream = $Native::OpenRegularFile("$ManagedFolder\.runtime-$Runtime.json", $false)
	$Seen = $Native::Identity($Stream.SafeFileHandle.DangerousGetHandle()); $Stream.Dispose()
	$Run = Invoke-Files 'retire_runtime' @{ RootIdentity = $Id; RuntimeTicket = $Runtime; ReadyFileIdentity = $Seen; ReadyImageSha256 = Get-Digest ([System.Text.Encoding]::UTF8.GetBytes($Text)) }
	Assert-Equal @($Run.code, $Run.lines[0].phase) @(0, 'retired')
}

Test-Case 'the limits given to it are those it keeps' {
	New-Disk
	foreach ($Change in @{ MaxExpandedBytes = 9 }, @{ MaxEntries = 3 }) { Assert-Equal (Invoke-Files 'prepare' $Change).code 1 (Format-Value $Change) }
	Assert-Equal (Invoke-Files 'prepare' @{ MaxExpandedBytes = 10; MaxEntries = 4 }).code 0
}

Test-Case 'a refusal is one line that says what, where and why' {
	New-Disk
	$Run = Invoke-Files 'publish' @{ StageIdentity = 'x'; ManifestSha256 = 'x' }
	Assert-Equal @($Run.code, $Run.lines.Count) @(1, 1)
	$Said = $Run.lines[0]
	Assert-Equal @($Said.ok, $Said.phase, $Said.cleanup_pending, $Said.ticket, $Said.error) @($false, 'refused', $true, $Ticket, 'Cleanup and publication cannot create a replacement managed root.')
	Assert-Equal ($Said.failure_evidence -cmatch '^stage=publish reason=install System\.Management\.Automation\.RuntimeException hresult=0x[0-9a-f]{8} Cleanup and publication') $true $Said.failure_evidence
	Assert-Equal @($Said.PSObject.Properties.Name) @('ok', 'phase', 'cleanup_pending', 'ticket', 'error', 'failure_evidence') 'no receipt is invented'
	$Run = Invoke-Files ''
	Assert-Equal @($Run.code, $Run.lines[0].error) @(1, 'An explicit native file operation is required.')
}

Test-Case 'what a refused step had already made can be cleaned' {
	New-Disk
	[Drive]::Refuse('write', 'ollama.exe', -1, 112)
	$Run = Invoke-Files 'prepare'
	[Drive]::Allow()
	$Debt = $Run.lines[1].creation_receipt
	Assert-Equal @($Run.code, $Run.lines[1].phase, $Debt.ticket) @(1, 'refused', $Ticket)
	Assert-Equal ($Run.lines[1].failure_evidence -match ' win32=112 ') $true 'a full disk is named'
	Assert-Equal (Invoke-Files 'cleanup_partial' @{ CreationWalIdentity = $Debt.creation_wal_identity; CreationWalSha256 = $Debt.creation_wal_sha256 }).code 0
	$Receipt = (Invoke-Files 'prepare').lines[1]
	$Given = @{ StageIdentity = $Receipt.stage_identity; ManifestSha256 = $Receipt.manifest_sha256 }
	[Drive]::Refuse('rename to', '', 1, 5)
	$Run = Invoke-Files 'publish' $Given
	Assert-Equal @($Run.code, $Run.lines[0].publication_receipt.renamed, $Run.lines[0].publication_receipt.stage_identity) @(1, $false, $Receipt.stage_identity)
}

Test-Case 'a version that could not be removed is told by the status' {
	New-Disk
	[void](New-Version)
	Write-WindowsFile "$ManagedFolder\versions\notes.txt" ''
	$Run = Invoke-Files 'retire_versions'
	Assert-Equal @($Run.code, $Run.lines[0].ok, $Run.lines[0].kept[0].name) @(1, $false, 'notes.txt')
}

Complete-Test
