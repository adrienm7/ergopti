# tools/test/windows_scripts/lib/swap_worker.ps1

# ==============================================================================
# MODULE: The Processes Around the Swap Worker
# DESCRIPTION:
# The application ergopti_updater_swap.ps1 starts, doing what a case asks, and the
# folder it works in. Dot-sourced after world.ps1 and disk.ps1.
# Each started program notes the folder, since what a cut run would find there is
# what brings the application back.
# ==============================================================================

. (Join-Path $PSScriptRoot 'events.ps1')
. (Join-Path $PSScriptRoot 'product.ps1')

Add-Doubles @'
using System;
using System.Collections.Generic;
public class Program {
	public static List<Program> All = new List<Program>();
	public string Path, Content, Folder, Terminal, Doing;
	public long Number;
	public List<string> Calls = new List<string>();
	public IntPtr Handle { get { Calls.Add("handle"); return new IntPtr(Number); } }
	public System.Threading.EventWaitHandle Ended;
	bool ended, seen;
	/// Windows tells whether a process has ended as of its last Refresh.
	public bool HasExited { get { return seen; } }
	public void Refresh() { seen = ended; }
	public void End() { ended = true; Ended.Set(); }
	public void Kill() {
		Calls.Add("kill");
		if (Doing.Contains("immortal")) throw new InvalidOperationException("Access is denied.");
		if (!Doing.Contains("stuck")) End();
	}
	public bool WaitForExit(int limit) { Calls.Add("wait " + limit); return ended; }
}
'@

<#
.SYNOPSIS
Starts the next program of the case: « ready », « ends », « silent », and how it dies.
#>
function Start-Process([string]$FilePath, [switch]$PassThru) {
	if (-not $PassThru) { throw 'A program nobody holds cannot be stopped.' }
	$Started = [Program]::new()
	$Started.Number = 100 + [Program]::All.Count
	$Started.Path = [System.IO.Path]::GetFileName($FilePath) -creplace '[0-9a-f]{32}', '<token>'
	$Started.Content = [System.IO.File]::ReadAllText($FilePath)
	$Started.Folder = Get-Folder
	$Started.Terminal = [string]$env:ERGOPTI_UPDATER_SWAP_TERMINAL
	$Started.Doing = $World.Programs[[Math]::Min([Program]::All.Count, $World.Programs.Count - 1)]
	$Started.Ended = [System.Threading.EventWaitHandle]::new($false, 'ManualReset')
	[Desk]::Ended[$Started.Number] = $Started.Ended
	[Program]::All.Add($Started)
	if ($env:ERGOPTI_UPDATER_BOOT_READY -cnotmatch "^Local\\$AppName\.Updater\.BootReady\.[0-9a-f]{32}`$") { throw "A program cannot say it is ready to « $env:ERGOPTI_UPDATER_BOOT_READY »." }
	if ($Started.Doing -match 'refused') { throw 'The program was blocked.' }
	if ($Started.Doing -match 'ends') { $Started.End() }
	if ($Started.Doing -match 'ready') { [void][Desk]::Named[$env:ERGOPTI_UPDATER_BOOT_READY].Set() }
	return $Started
}

function Start-Sleep([int]$Milliseconds) {
	$World.Slept.Add($Milliseconds)
	if ($Milliseconds -eq 700 -and [Program]::All[-1].Doing -match 'faints') { [Program]::All[-1].End() }
}

<#
.SYNOPSIS
The files of the application's folder with what they hold, their token left out.
#>
function Get-Folder {
	$Clean = { param($Text) $Text.Replace($World.Folder + '/', '') -creplace '[0-9a-f]{32}', '<token>' }
	$Files = [Collections.Generic.SortedDictionary[string, string]]::new([StringComparer]::Ordinal)
	foreach ($File in [System.IO.Directory]::GetFiles($World.Folder)) {
		if ($File -notmatch '/swap\.log$') { $Files.Add((& $Clean $File), (& $Clean ([System.IO.File]::ReadAllText($File)))) }
	}
	$Held = foreach ($Name in $Files.Keys) { $Name + '=' + $Files[$Name] }
	return (@($Held) -join ' ').Replace("`n", '|')
}

<#
.SYNOPSIS
The SHA-256 of a text, as a release gives it.
#>
function Get-Digest([string]$Text) {
	$Hasher = [System.Security.Cryptography.SHA256]::Create()
	try { return [System.BitConverter]::ToString($Hasher.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))).Replace('-', '').ToLowerInvariant() } finally { $Hasher.Dispose() }
}

<#
.SYNOPSIS
A folder with the running application and the new one, and a driver that goes on to its end.
#>
function New-Desk([hashtable]$Files = @{ 'App.exe' = 'old'; 'new.exe' = 'fresh' }) {
	[Disk]::Clear(); [Desk]::Clear(); [Program]::All.Clear()
	foreach ($File in [System.IO.Directory]::GetFiles($World.Folder)) { [System.IO.File]::Delete($File) }
	foreach ($Name in $Files.Keys) { Write-Fixture (Join-Path $World.Folder $Name) $Files[$Name] }
	$World.Digest = Get-Digest ([string]$Files['new.exe'])
	foreach ($Name in 'ready', 'commit', 'ack', 'final') { [Desk]::Create($Name) }
	[Desk]::Ended[41] = [System.Threading.EventWaitHandle]::new($false, 'ManualReset')
	[Desk]::Look = [Func[string]] $World.Look
	$World.Programs = @('ready')
	$World.Slept = [Collections.Generic.List[int]]::new()
	$env:ERGOPTI_UPDATER_BOOT_READY = 'kept'
	$env:ERGOPTI_UPDATER_SWAP_TERMINAL = $null
}
# The driver's thread has no runspace: what it notes is read by a compiled call.
Add-Doubles @'
public static class Glance {
	public static string Folder;
	public static string Names() {
		var names = System.Linq.Enumerable.OrderBy(System.IO.Directory.GetFiles(Folder), name => name, System.StringComparer.Ordinal);
		return string.Join(" ", System.Linq.Enumerable.Select(names, name => System.IO.Path.GetFileName(name)));
	}
}
'@
$World.Look = [Delegate]::CreateDelegate([Func[string]], ('Glance' -as [type]).GetMethod('Names'))

<#
.SYNOPSIS
Runs the worker and gathers what it leaves: status, words, folder, log and programs. It is
told the digest of the new version as a case first wrote it, unless one is given.
#>
function Invoke-Swap([int]$BootReady = 2000, [string]$Digest = $World.Digest) {
	$Announced = $env:ERGOPTI_UPDATER_SWAP_TERMINAL
	[Glance]::Folder = $World.Folder
	$Log = Join-Path $World.Folder 'swap.log'
	$Said = [System.IO.StringWriter]::new()
	$Before = [Console]::Error
	[Console]::SetError($Said)
	# The preference the driver's own command line leaves it.
	$ErrorActionPreference = 'Continue'
	Set-StrictMode -Off
	try {
		$Printed = & (Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_updater_swap.ps1') -ReadyName ready -CommitName commit -AckName ack `
			-FinalExitName final -ParentHandle 41 -NewExe (Join-Path $World.Folder 'new.exe') -CurrentExe (Join-Path $World.Folder 'App.exe') `
			-ProbationMs 700 -BootReadyTimeoutMs $BootReady -RestoreAttempts 3 -RestoreRetryMs 50 -DiagnosticPath $Log -ReplaceAttempts 4 -ReplaceRetryMs 20 -Digest $Digest
	} finally { [Console]::SetError($Before) }
	[Desk]::Finish()
	Assert-Equal @([Disk]::Read | Where-Object { $_.CanRead }) @() 'the files left open'
	Assert-Equal $Printed $null 'what the worker prints'
	Assert-Equal $env:ERGOPTI_UPDATER_BOOT_READY 'kept' 'the name of the event after the run'
	Assert-Equal @([Desk]::Replaced | Where-Object { -not $_.IsClosed }) @() 'the replaced handles left open'
	Assert-Equal $env:ERGOPTI_UPDATER_SWAP_TERMINAL $Announced 'the terminal receipt after the run'
	Assert-Equal ([Desk]::Open) 0 'the events left open'
	$Clean = { param($Text) $Text.Replace($World.Folder + '/', '').Trim() -creplace '[0-9a-f]{32}', '<token>' }
	return @{
		code = $LASTEXITCODE; said = & $Clean $Said.ToString(); folder = Get-Folder
		log = @(if ([System.IO.File]::Exists($Log)) { [System.IO.File]::ReadAllLines($Log) | ForEach-Object { & $Clean $_ } })
		started = @([Program]::All | ForEach-Object { $_.Path + '=' + $_.Content })
	}
}
