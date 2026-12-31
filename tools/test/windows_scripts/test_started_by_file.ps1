# tools/test/windows_scripts/test_started_by_file.ps1

# ==============================================================================
# MODULE: The Scripts as the Driver Starts Them
# DESCRIPTION:
# The driver starts these with -File, where PowerShell checks the preferences a
# script sets. Each is given nothing it can work with: it refuses in its own
# words, and says nothing else.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')

<#
.SYNOPSIS
Starts a script in a process of its own; gives its status and all it said.
#>
function Start-File([string]$File, [string[]]$Given) {
	$Said = & ([System.Environment]::ProcessPath) -NoProfile -NonInteractive -File $File @Given 2>&1 | ForEach-Object { [string]$_ }
	return @{ code = $LASTEXITCODE; said = $Said -join "`n" }
}
$Vendor = Get-RepoPath 'ergoptia.windows' 'vendor'

Test-Case 'each script refuses in its own words alone' {
	$Archive = @{ ManagedRoot = 'x'; CataloguePath = 'x'; CatalogueSha256 = 'x'; AssetId = 'x'; ReleaseHost = 'x'; TicketId = 'x'; ManagedHelperPath = 'x'; ManagedHelperSha256 = 'x'; AcquisitionHelperPath = 'x'; AcquisitionHelperSha256 = 'x'; VendorDirectory = 'x'; VendorSha256 = 'x'; ProxyPolicyPath = 'x'; ProxyPolicySha256 = 'x'; UpdaterDefaultsPath = 'x'; UpdaterDefaultsSha256 = 'x'; ConnectTimeoutMs = 1; DeadlineMs = 1; StartedTick = 1; ProgressIntervalMs = 1 }
	$Queue = @('-QueueDir', $World.Folder, '-ParentPid', '1', '-PollMs', '1')
	# Copied out of the video app: there it finds none of the files it films with, nor any to write.
	$Films = "$($World.Folder)/video/src/windows"
	[void][System.IO.Directory]::CreateDirectory($Films)
	foreach ($Name in 'record-screen.ps1', 'SendInput.ps1') { [System.IO.File]::Copy((Get-RepoPath 'video' 'src', 'windows', $Name), "$Films/$Name") }
	$Model = @{}; foreach ($Name in 'ManagedHelperPath', 'ManagedHelperSha256', 'RuntimeLauncherPath', 'RuntimeLauncherSha256', 'ServeEnvironmentPath', 'ServeEnvironmentSha256', 'ManagedRoot', 'RootIdentity', 'PublishedPath', 'StageIdentity', 'TicketId', 'ManifestSha256', 'RuntimeTicket', 'ReadyFileIdentity', 'ReadyImageSha256', 'Model', 'Port') { $Model[$Name] = '1' }
	$Managed = Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama_managed_files.ps1'
	foreach ($Row in @($Managed, @('-Action', 'inspect', '-ManagedRoot', 'C:\absent\a\b'), 'Managed Ollama files require native Windows.'), @("$Films/record-screen.ps1", @('-Only', 'none'), 'UIAutomationClient'), @((Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama-model-pull.ps1'), @($Model.Keys | ForEach-Object { "-$_"; $Model[$_] }), 'Managed model pull refused: System.Management.Automation.RuntimeException'), @("$Vendor/ergopti_brightness_worker.ps1", @('absent', 'up'), '"status":"refused"'), @("$Vendor/ergopti_crash_worker.ps1", @('absent'), 'OpenExisting'), @("$Vendor/ergopti_crash_fallback_worker.ps1", @('absent', '9'), 'OpenExisting'), @("$Vendor/ergopti_diagnostics.ps1", @('absent'), 'Invalid diagnostic session identity.'), @("$Vendor/ergopti_screen_vision_worker.ps1", $Queue, ''),
		@("$Vendor/ergopti_system_proxy_worker.ps1", @('absent'), '"status":"refused"'), @((Get-RepoPath 'video' 'src', 'windows', 'Capture.ps1'), @('-OutDir', "$($World.Folder)/out", '-StopFile', $PSCommandPath), 'System.Windows.Forms'), @("$Vendor/ergopti_updater_staging.ps1", @('none'), 'Staging transport prefix was refused'), @("$Vendor/ergopti_updater_swap.ps1", @(), 'SWAP_ERROR:'),
		@((Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama_download_archive.ps1'), @($Archive.Keys | ForEach-Object { "-$_"; [string]$Archive[$_] }), 'native_archive_download_refused')) {
		$Run = Start-File $Row[0] $Row[1]
		Assert-Equal @($Run.code, $Run.said.Contains($Row[2]), ($Run.said -match 'Preference')) @(1, $true, $false) $Run.said
	}
}

Complete-Test
