# tools/test/windows_scripts/lib/staging_worker.ps1

# ==============================================================================
# MODULE: The Inputs of the Staging Worker
# DESCRIPTION:
# What the driver gives ergopti_updater_staging.ps1 in its environment, and a
# download module that writes what a case plans instead of asking the network.
# The rules beside the download (time left, receipts, ownership) are the shipped
# ones. Dot-sourced after world.ps1.
# ==============================================================================

Add-Doubles @'
using System;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;
public static class Staging {
	public static ulong Now;
	/// The look at the clock at which the time is over; 0 for never.
	public static int Late, Looks;
	public static string Folder, File;
	public static List<string> Leases = new List<string>();
}
public class Lease : IDisposable {
	string path;
	public static string Refusal;
	public Lease(string opened) { path = opened; Staging.Leases.Add("open " + System.IO.Path.GetFileName(path)); }
	public void Dispose() { Staging.Leases.Add("close " + System.IO.Path.GetFileName(path)); if (!string.IsNullOrEmpty(Refusal)) throw new System.IO.IOException(Refusal); }
}
public static class ErgoptiUpdaterMonotonicClock {
	public static ulong GetTickCount64() { Staging.Looks++; return Staging.Late > 0 && Staging.Looks >= Staging.Late ? 9000000 : Staging.Now; }
	public static Lease OpenStagingDirectory(string path) { return new Lease(path); }
	public static string StagingIdentity(object handle, bool directory) {
		if ((handle is Lease) != directory) throw new InvalidOperationException("Staged file kind was refused.");
		return directory ? Staging.Folder : Staging.File;
	}
}
'@

$Prefix = 'ERGOPTI_UPDATER_12_345_6'
$Contents = 'the new version'
$Digest = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($Contents))).Replace('-', '').ToLowerInvariant()

<#
.SYNOPSIS
A folder where the driver made the two files, and the inputs it then gives.
#>
function New-Staging([hashtable]$Change = @{}) {
	[Staging]::Now = 5000; [Staging]::Late = 0; [Staging]::Looks = 0; [Staging]::Folder = '0000002a:0000000000000001'; [Staging]::File = '0000002a:0000000000000007'; [Staging]::Leases.Clear()
	[Lease]::Refusal = $null
	$World.Lines = [Collections.Generic.List[string]]::new()
	$World.Bytes = $Contents
	$World.During = { }
	$Out = "$($World.Folder)/out"
	if ([IO.Directory]::Exists($Out)) { [IO.Directory]::Delete($Out, $true) }
	Write-Fixture "$Out/new.exe" ''
	Write-Fixture "$Out/swap.ps1" ''
	Write-Fixture "$($World.Folder)/source.ps1" "swap é`r`n"
	$Shipped = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_updater_download.ps1'
	Write-Fixture "$($World.Folder)/module/ergopti_updater_download.ps1" (". '$Shipped'`n" + '. $World.Module')
	Write-Fixture "$($World.Folder)/module/ergopti_network_routes.ps1" '. $World.Routes'
	$World.Routes = {
		function Resolve-ErgoptiNativeNetworkRoutes($Destination, $Budget, $ReadConfig, $ReadEnvironment, $PolicyPath, $DefaultsPath) {
			$World.Lines.Add("route $Destination $Budget [$ReadConfig] [$ReadEnvironment] $PolicyPath $DefaultsPath")
		}
	}
	$World.Module = {
		function Invoke-ErgoptiUpdaterArtifactDownload($Destination, $NewExe, $TimeoutMs, $State, $Resolver, $DeadlineMs, $StartedTick, $Size, $Policy, $Defaults, $ReadEnvironment, $Open) {
			$World.Lines.Add("download $($Destination.GetType().Name) $Destination $([IO.Path]::GetFileName($NewExe)) $TimeoutMs $DeadlineMs $StartedTick $Size $Policy $Defaults [$ReadEnvironment] capture:$($State.OwnedCaptureDirectory)")
			$World.State = $State
			& $Resolver 'https://asked.example/' 77
			$Owner = & $Open $NewExe $Size
			$Bytes = [Text.Encoding]::UTF8.GetBytes($World.Bytes)
			$Owner.stream.Write($Bytes, 0, $Bytes.Length); $Owner.stream.Dispose()
			& $World.During
			return $Size
		}
		function Invoke-ErgoptiUpdaterDownload($Request, $NewExe, $TimeoutMs, $State, $Resolver, $DeadlineMs, $StartedTick) {
			$World.Lines.Add("former $($Request.RequestUri) $($Request.ReadWriteTimeout) $([IO.Path]::GetFileName($NewExe)) $TimeoutMs $DeadlineMs $StartedTick")
			$World.State = $State
			[IO.File]::WriteAllText($NewExe, $World.Bytes)
			& $World.During
			return $World.Announced
		}
	}
	$World.Announced = -1
	$Inputs = @{ URL = 'https://release.example/a'; DIGEST = $Digest; NEW_EXE = "$Out/new.exe"; SWAP_PATH = "$Out/swap.ps1"; SWAP_SOURCE = "$($World.Folder)/source.ps1"
		CURRENT = '/app/App.exe'; MINIMUM = '15'; TIMEOUT = '3000'; DOWNLOAD_MODULE = "$($World.Folder)/module/ergopti_updater_download.ps1"; DEADLINE = '60000'
		STARTED_TICK = '4000'; PROXY_POLICY = 'policy.json'; UPDATER_DEFAULTS = 'defaults.json'; AUTHENTICATED_SIZE = '15'; CURL_CAPTURE = 'capture'
		STAGING_DIRECTORY_ID = '0000002a:0000000000000001'; STAGED_EXECUTABLE_ID = '0000002a:0000000000000007'; SWAP_WORKER_ID = '0000002a:0000000000000007' }
	foreach ($Key in $Change.Keys) { $Inputs[$Key] = $Change[$Key] }
	foreach ($Key in $Inputs.Keys) { [Environment]::SetEnvironmentVariable($Prefix + '_' + $Key, $Inputs[$Key]) }
}

<#
.SYNOPSIS
Runs the worker; gives its status, its words and the two files.
#>
function Invoke-Staging([string]$Given = $Prefix) {
	$ErrorActionPreference = 'Continue'
	Set-StrictMode -Off
	$Said = & (Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_updater_staging.ps1') $Given { 'config' } { 'environment' }
	$Read = { param($Name) if ([IO.File]::Exists("$($World.Folder)/out/$Name")) { [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes("$($World.Folder)/out/$Name")) } }
	return @{ code = $LASTEXITCODE; said = $Said; new = & $Read 'new.exe'; swap = & $Read 'swap.ps1' }
}

<#
.SYNOPSIS
Requires the worker to fail with this receipt.
#>
function Assert-Failed($Run, [string]$Reason, $Receipt = $null) {
	Assert-Equal $Run.code 1 'the exit status'
	$Answer = $Run.said | ConvertFrom-Json
	Assert-Equal @($Answer.schema_version, $Answer.state, $Answer.operation, $Answer.reason) @([int64]1, 'failed', 'download', $Reason) 'the failure'
	if ($null -ne $Receipt) { Assert-Equal ($Answer.receipt.stage + ' ' + $Answer.receipt.failure_provenance) $Receipt 'the step' }
}
