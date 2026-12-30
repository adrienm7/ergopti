# tools/test/windows_scripts/lib/ollama_download.ps1

# ==============================================================================
# MODULE: A Run of the Ollama Download Program
# DESCRIPTION:
# The folder of ollama_download_archive.ps1 on the disk of a test, stand-ins for
# the two scripts of the network, and the run itself, whose first bytes and open
# files are checked each time. Dot-sourced after ollama_files.ps1.
# ==============================================================================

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

$World.Abandons = $false
<#
.SYNOPSIS
What the driver gives the program.
#>
function Get-Given {
	return @{ Action = 'download'; ManagedRoot = $ManagedFolder; CataloguePath = 'C:\app\releases.json'; CatalogueSha256 = $World.Catalogue; AssetId = 'windows-amd64'; ReleaseHost = 'files.example.com'; TicketId = $Ticket
		ManagedHelperPath = 'C:\app\ollama_managed_files.ps1'; ManagedHelperSha256 = (& $Digest 'C:\app\ollama_managed_files.ps1'); AcquisitionHelperPath = 'C:\app\ollama_managed_acquisition.ps1'; AcquisitionHelperSha256 = (& $Digest 'C:\app\ollama_managed_acquisition.ps1')
		VendorDirectory = 'C:\app\vendor'; VendorSha256 = $World.Vendor; ProxyPolicyPath = 'C:\app\policy.json'; ProxyPolicySha256 = (& $Digest 'C:\app\policy.json'); UpdaterDefaultsPath = 'C:\app\defaults.json'; UpdaterDefaultsSha256 = (& $Digest 'C:\app\defaults.json')
		ConnectTimeoutMs = 300; DeadlineMs = 9000; StartedTick = 100; ProgressIntervalMs = 5 }
}

<#
.SYNOPSIS
Runs the program; gives its status, its lines and its warnings.
#>
function Invoke-Program([hashtable]$Change = @{}) {
	[Spoken]::Clear()
	$Given = Get-Given
	foreach ($Key in $Change.Keys) { if ($null -eq $Change[$Key]) { $Given.Remove($Key) } else { $Given[$Key] = $Change[$Key] } }
	# The program starts with nothing loaded: the one function it looks for must not be the test's.
	Remove-Item Function:\Get-OllamaFailureEvidence -ErrorAction Ignore
	$ErrorActionPreference = 'Continue'
	Set-StrictMode -Off
	$Printed = & $Program @Given
	$Code = $LASTEXITCODE
	if ($World.Abandons) { [Drive]::Held.Clear() }
	Assert-Equal @($Printed, @([Drive]::Held)) @($null, @()) 'what leaves by another way, and what stays open'
	$Text = [Spoken]::Out()
	Assert-Equal @($Text[0], $Text.IndexOf([char]0xFEFF, 1)) @([char]0xFEFF, -1) 'one mark first, that says the text is UTF-8'
	return @{ code = $Code; said = [Spoken]::Error().Trim(); lines = @($Text.Substring(1).Trim().Split("`n") | ForEach-Object { $_ | ConvertFrom-Json }) }
}

