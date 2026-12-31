# tools/test/windows_scripts/test_ollama_download_program.ps1

# ==============================================================================
# MODULE: The Ollama Download Program as the Driver Starts It
# DESCRIPTION:
# ollama_download_archive.ps1 run whole: it loads code only once its digest is the
# captured one, prints one receipt that says what happened and what is owed, and
# closes all it opened. The two scripts of the network are stand-ins.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

$Folder = Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama'
$Program = "$Folder/ollama_download_archive.ps1"
$Names = 'ergopti_updater_download.ps1', 'ergopti_network_routes.ps1', 'ergopti_windows_proxy_config.ps1', 'ergopti_native_proxy_ex.ps1', 'ergopti_network_pac.ps1', 'ergopti_winhttp_transport.ps1'
$Digest = { param($Path) Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At($Path))) }

<#
.SYNOPSIS
The program's folder on the disk of the test, with stand-ins for the network.
#>
function New-Program {
	New-Disk
	foreach ($Name in 'ollama_managed_files.ps1', 'ollama_managed_acquisition.ps1') { Write-WindowsFile "C:\app\$Name" ([System.IO.File]::ReadAllText("$Folder/$Name")) }
	foreach ($Name in $Names) { Write-WindowsFile "C:\app\vendor\$Name" "# $Name`n" }
	Write-WindowsFile 'C:\app\vendor\ergopti_updater_download.ps1' '. $World.Network'
	Write-WindowsFile 'C:\app\vendor\ergopti_network_routes.ps1' '$World.Loaded += "routes "'
	Write-WindowsFile 'C:\app\policy.json' '{}'
	Write-WindowsFile 'C:\app\defaults.json' '{ }'
	$World.Loaded = ''; $World.Looks = 0; $World.ExpiresAt = -1
	$World.Transfer = { param($Path, $Size, $State, $Open) $Owner = & $Open $Path $Size; $Owner.stream.Write($World.Zip, 0, $World.Zip.Length); $Owner.stream.Dispose(); return $Size }
	$World.Network = {
		$World.Loaded += 'download '
		function Get-ErgoptiUpdaterRemainingMilliseconds($Started, $Deadline, $State) { $World.Looks++; if ($World.Looks -eq $World.ExpiresAt) { throw 'expired' }; return 1 }
		function Invoke-ErgoptiUpdaterArtifactDownload($Url, $NewExe, $Connect, $State, $Resolver, $Deadline, $Started, $Size, $Policy, $Defaults, $ReadEnvironment, $Open) {
			$World.Asked = "$Url $Connect $Deadline $Started $Policy $Defaults"
			return & $World.Transfer $NewExe $Size $State $Open
		}
	}
	$World.Vendor = Get-Digest ([System.Text.Encoding]::UTF8.GetBytes((@($Names | ForEach-Object { "$_`n$(& $Digest "C:\app\vendor\$_")`n" }) -join '')))
}

<#
.SYNOPSIS
Runs the program; gives its status, its lines and its warnings.
#>
function Invoke-Program([hashtable]$Change = @{}) {
	[Spoken]::Clear()
	$Given = @{ Action = 'download'; ManagedRoot = $ManagedFolder; CataloguePath = 'C:\app\releases.json'; CatalogueSha256 = $World.Catalogue; AssetId = 'windows-amd64'; ReleaseHost = 'files.example.com'; TicketId = $Ticket
		ManagedHelperPath = 'C:\app\ollama_managed_files.ps1'; ManagedHelperSha256 = (& $Digest 'C:\app\ollama_managed_files.ps1'); AcquisitionHelperPath = 'C:\app\ollama_managed_acquisition.ps1'; AcquisitionHelperSha256 = (& $Digest 'C:\app\ollama_managed_acquisition.ps1')
		VendorDirectory = 'C:\app\vendor'; VendorSha256 = $World.Vendor; ProxyPolicyPath = 'C:\app\policy.json'; ProxyPolicySha256 = (& $Digest 'C:\app\policy.json'); UpdaterDefaultsPath = 'C:\app\defaults.json'; UpdaterDefaultsSha256 = (& $Digest 'C:\app\defaults.json')
		ConnectTimeoutMs = 300; DeadlineMs = 9000; StartedTick = 100; ProgressIntervalMs = 5 }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	# The program starts with nothing loaded: the one function it looks for must not be the test's.
	Remove-Item Function:\Get-OllamaFailureEvidence -ErrorAction Ignore
	$ErrorActionPreference = 'Continue'
	Set-StrictMode -Off
	$Printed = & $Program @Given
	$Code = $LASTEXITCODE
	Assert-Equal @($Printed, @([Drive]::Held)) @($null, @()) 'what leaves by another way, and what stays open'
	$Text = [Spoken]::Out()
	Assert-Equal @($Text[0], $Text.IndexOf([char]0xFEFF, 1)) @([char]0xFEFF, -1) 'one mark first, that says the text is UTF-8'
	return @{ code = $Code; said = [Spoken]::Error().Trim(); lines = @($Text.Substring(1).Trim().Split("`n") | ForEach-Object { $_ | ConvertFrom-Json }) }
}

Test-Case 'the pinned archive is downloaded and its receipt printed last' {
	New-Program
	$Run = Invoke-Program
	Assert-Equal @($Run.code, $Run.said, $Run.lines[-1].phase, $Run.lines[-1].ok, $Run.lines[0].phase) @(0, '', 'downloaded', $true, 'creation-owned')
	Assert-Equal $World.Loaded 'download routes ' 'the scripts of the network'
	Assert-Equal $World.Asked 'https://files.example.com/ollama/ollama/releases/download/v1.2.3/ollama-windows-amd64.zip 300 9000 100 C:\app\policy.json C:\app\defaults.json'
	Assert-Equal ([System.IO.File]::ReadAllBytes([Drive]::At($Run.lines[-1].archive)).Length) $World.Zip.Length
}

Test-Case 'no code runs unless every file is the captured one' {
	$Refused = { param($Run) Assert-Equal @($Run.code, $Run.lines.Count, $Run.lines[0].ok, $Run.lines[0].phase, $Run.lines[0].cleanup_pending, $Run.lines[0].ticket, $Run.lines[0].error, $World.Loaded) @(1, 1, $false, 'refused', $true, $Ticket, 'native_archive_download_refused', '') }
	foreach ($File in 'ollama_managed_files.ps1', 'ollama_managed_acquisition.ps1', 'policy.json', 'defaults.json') {
		New-Program
		$Given = @{ 'ollama_managed_files.ps1' = 'ManagedHelperSha256'; 'ollama_managed_acquisition.ps1' = 'AcquisitionHelperSha256'; 'policy.json' = 'ProxyPolicySha256'; 'defaults.json' = 'UpdaterDefaultsSha256' }[$File]
		$Was = & $Digest "C:\app\$File"
		[System.IO.File]::AppendAllText([Drive]::At("C:\app\$File"), ' ')
		& $Refused (Invoke-Program @{ $Given = $Was })
		foreach ($Wrong in '', 'x', $Was.ToUpperInvariant(), "$Was`n") { if ($Wrong) { & $Refused (Invoke-Program @{ $Given = $Wrong }) } }
	}
	foreach ($Name in $Names) {
		New-Program
		[System.IO.File]::AppendAllText([Drive]::At("C:\app\vendor\$Name"), ' ')
		& $Refused (Invoke-Program)
	}
	New-Program
	foreach ($Change in @{ VendorSha256 = 'x' }, @{ VendorSha256 = "$($World.Vendor)`n" }, @{ VendorDirectory = '\\server\vendor' }, @{ ManagedHelperPath = 'app\ollama_managed_files.ps1' }, @{ DeadlineMs = 0 }, @{ ConnectTimeoutMs = 0 }, @{ StartedTick = 0 }, @{ ProgressIntervalMs = 0 }) { & $Refused (Invoke-Program $Change) }
	foreach ($Name in 'x', "$Ticket`n") { Assert-Equal @((Invoke-Program @{ TicketId = $Name }).code, $World.Loaded) @(1, '') }
	Assert-Equal (Invoke-Program).lines[-1].phase 'downloaded'
}

Test-Case 'a script that cannot be read as one is refused' {
	New-Program
	Write-WindowsFile 'C:\app\ollama_managed_files.ps1' 'if ('
	$Run = Invoke-Program
	Assert-Equal @($Run.code, $Run.lines[0].failure_evidence) @(1, 'stage=source reason=refused System.Management.Automation.RuntimeException') 'nothing of it is there to say more'
	Write-WindowsFile 'C:\app\ollama_managed_files.ps1' ''
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\app\ollama_managed_files.ps1'), [byte[]](0x23, 0xff, 0xfe))
	Assert-Equal (Invoke-Program).code 1 'nor bytes that are no text'
}

Test-Case 'a transfer that fails is told with its step, its receipt and what to clean' {
	New-Program
	$World.Transfer = { param($Path, $Size, $State, $Open) $State.Stage = 'tls'; $State.Receipt = @{ backend = 'winhttp'; stage = 'tls' }; throw [TimeoutException]::new('no answer') }
	$Run = Invoke-Program
	$Said = $Run.lines[-1]
	Assert-Equal @($Run.code, $Said.phase, $Said.exception_type, $Said.network_receipt.stage, $Said.creation_receipt.ticket) @(1, 'refused', 'System.TimeoutException', 'tls', $Ticket)
	Assert-Equal ($Said.failure_evidence -cmatch '^stage=tls reason=download System\.TimeoutException hresult=0x[0-9a-f]{8} no answer$') $true $Said.failure_evidence
	New-Program
	$World.Transfer = { throw 'x' }
	Assert-Equal @((Invoke-Program).lines[-1].PSObject.Properties.Name) @('ok', 'phase', 'cleanup_pending', 'ticket', 'error', 'exception_type', 'failure_evidence', 'creation_receipt') 'no network receipt is invented'
	New-Program
	$Said = (Invoke-Program @{ AssetId = 'linux-amd64' }).lines[-1]
	Assert-Equal @(($Said.failure_evidence -cmatch '^stage=entry reason=download '), $Said.PSObject.Properties.Name.Contains('creation_receipt')) @($true, $false)
}

Test-Case 'time that ran out after the end, or a folder not let go, is no success' {
	New-Program
	[void](Invoke-Program)
	$Last = $World.Looks
	New-Program
	$World.ExpiresAt = $Last
	$Run = Invoke-Program
	Assert-Equal @($Run.code, $Run.said, $Run.lines[-1].error, $Run.lines[-1].phase, $Run.lines[-1].ok, $Run.lines[-1].cleanup_pending, $Run.lines[-1].creation_receipt.phase) @(1, 'Archive entry original deadline expired after exact closure.', 'native_archive_cleanup_pending', 'refused', $false, $true, 'downloaded')
}

Complete-Test
