# tools/test/windows_scripts/lib/crash.ps1

# ==============================================================================
# MODULE: A Crash to Report
# DESCRIPTION:
# The shared memory a crash is read from, the output its receipt goes to, a disk
# that refuses what a case plans, and a run of one of the two crash writers.
# ==============================================================================

Add-Doubles @'
using System.Collections.Generic;
public static class Crash {
	public static byte[] Memory; public static int Length, Short; public static string Fault, Told, Os; public static bool Wide; public static List<byte[]> Out = new List<byte[]>(); public static List<string> Files = new List<string>();
	public static void Clear() { Memory = null; Length = 0; Short = 0; Fault = ""; Told = ""; Os = "Windows 11"; Wide = true; Out.Clear(); Files.Clear(); }
}
public static class Environment { public static bool Is64BitOperatingSystem { get { return Crash.Wide; } } public static string NewLine { get { return "\r\n"; } } public static OsSaid OSVersion { get { return new OsSaid(); } } }
public class OsSaid { public string VersionString { get { if (Crash.Os == null) throw new System.Exception("no version"); return Crash.Os; } } }
public static class Console { public static CrashOut OpenStandardOutput() { return new CrashOut(); } }
public class CrashOut {
	public void Write(byte[] bytes, int from, int count) { var part = new byte[count]; System.Array.Copy(bytes, from, part, 0, count); Crash.Out.Add(part); }
	public void Flush() { Crash.Told += "out-flush "; } public void Dispose() { Crash.Told += "out-closed "; }
}
namespace IO {
	public static class File {
		public static CrashFile Open(string path, System.IO.FileMode mode, System.IO.FileAccess access) { Crash.Files.Add(System.IO.Path.GetFileName(path)); return new CrashFile { Real = System.IO.File.Open(path, mode, access) }; }
		public static void Delete(string path) { System.IO.File.Delete(path); }
		public static bool Exists(string path) { return System.IO.File.Exists(path); }
		public static void Move(string from, string to) { if (Crash.Fault == "move") throw new System.IO.IOException("no move"); if (Crash.Fault == "denied") throw new System.UnauthorizedAccessException("denied"); System.IO.File.Move(from, to); }
	}
	public class CrashFile {
		public System.IO.FileStream Real;
		public void Write(byte[] bytes, int from, int count) { if (Crash.Fault == "write") { Real.Write(bytes, 0, 3); throw new System.IO.IOException("disk full"); } Real.Write(bytes, from, count); }
		public void Flush() { Real.Flush(); Crash.Told += "flush "; }
		public void Dispose() { Real.Dispose(); Crash.Told += "closed "; if (Crash.Fault == "close") throw new System.IO.IOException("no close"); }
	}
	namespace MemoryMappedFiles {
		public enum MemoryMappedFileRights { Read = 4 } public enum MemoryMappedFileAccess { Read = 3 }
		public class MemoryMappedFile {
			public static MemoryMappedFile OpenExisting(string name, MemoryMappedFileRights rights) { Crash.Told += "open:" + name + ":" + rights + " "; return new MemoryMappedFile(); }
			public MemoryView CreateViewAccessor(long from, long size, MemoryMappedFileAccess access) { Crash.Told += "view:" + from + ":" + size + ":" + access + " "; return new MemoryView(); }
			public void Dispose() { Crash.Told += "map-closed "; }
		}
		public class MemoryView {
			public int ReadInt32(long at) { if (at != 0) throw new System.Exception("The length is first."); return Crash.Length; }
			public int ReadArray(long at, byte[] into, int from, int count) { if (at != 4) throw new System.Exception("The text follows the length."); System.Array.Copy(Crash.Memory, 0, into, from, count); return count - Crash.Short; }
			public void Dispose() { Crash.Told += "view-closed "; }
		}
	}
}
'@
# PowerShell 7 reads a date out of any text that looks like one; Windows
# PowerShell 5.1, which runs these scripts, leaves it as it is written.
function ConvertFrom-Json([Parameter(ValueFromPipeline)][string]$Text) {
	process {
		$Read = $Text -creplace '"(\d{4}-\d\d-\d\dT[^"]*)"', '"text:$1"' | Microsoft.PowerShell.Utility\ConvertFrom-Json
		foreach ($Field in $Read.PSObject.Properties) { if ($Field.Value -is [string] -and $Field.Value.StartsWith('text:')) { $Field.Value = $Field.Value.Substring(5) } }
		return $Read
	}
}
$World.Reports = $null
$World.At = '2030-01-02T03:04:05Z'
$ReadCrash = 'open:map:Read view:0:0:Read view-closed map-closed '

<#
.SYNOPSIS
Puts a crash in the shared memory: these fields, or exactly this text.
#>
function Set-Crash($Fields) {
	[Crash]::Clear()
	$Text = if ($Fields -is [string]) { $Fields } else { $Fields | ConvertTo-Json -Depth 5 }
	[Crash]::Memory = [System.Text.UTF8Encoding]::new($false).GetBytes($Text)
	[Crash]::Length = [Crash]::Memory.Length
}

<#
.SYNOPSIS
Runs one of the writers with these arguments; gives what it refused with, its files and its receipt.
#>
function Write-Crash([string]$Script, [hashtable]$Arguments = @{}) {
	$Said = ''
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	try { $Loose = & (Get-RepoPath 'ergoptia.windows' 'vendor', "$Script.ps1") -MappingName map @Arguments } catch { $Said = $_.Exception.Message }
	Assert-Equal $Loose $null 'what is printed beside the receipt'
	$Files = [ordered]@{}
	if ([System.IO.Directory]::Exists($World.Reports)) { foreach ($File in ([System.IO.Directory]::GetFiles($World.Reports) | Sort-Object -CaseSensitive)) { $Files[[System.IO.Path]::GetFileName($File)] = [System.IO.File]::ReadAllText($File) } }
	$Receipt = @([Crash]::Out | ForEach-Object { [System.Text.Encoding]::Latin1.GetString($_) }) -join '|'
	return @{ said = $Said; files = $Files; receipt = $Receipt }
}

<#
.SYNOPSIS
Requires a run to be refused with these words, and to leave no report and no receipt.
#>
function Assert-Unwritten($Run, [string]$Said) { Assert-Equal @($Run.said, $Run.files, $Run.receipt) @($Said, [ordered]@{}, '') }

<#
.SYNOPSIS
What both writers share: the memory they read, and one whole file for each report.
#>
function Test-CrashWriter([string]$Script, [hashtable]$Arguments, [string]$Added) {
	Test-Case "$Script writes the report in its order, under its own time" {
		$World.Reports = "$($World.Folder)/new/reports"
		$Crash = [ordered]@{ zeta = "caf$([char]0xe9)"; timestamp = $World.At; _transport_script_dir = '/s'; _transport_reports_dir = $World.Reports; git_hash = 'abc'; deep = @{ a = @{ b = @{ c = @{ d = @{ e = @{ f = 1 } } } } } }; list = @(1) }
		$Text = { $Whole = $Crash | ConvertTo-Json -Depth 9; $Whole }
		Set-Crash (& $Text)
		$Run = Write-Crash $Script $Arguments
		$Head = "{`n  `"zeta`": `"caf$([char]0xe9)`",`n  `"timestamp`": `"$($World.At)`",`n  `"git_hash`": `"abc`",`n  `"deep`": {`"a`":{`"b`":{`"c`":{`"d`":{`"e`":{`"f`":1}}}}}},`n  `"list`": [1]"
		Assert-Equal @($Run.said, @($Run.files.Keys), $Run.receipt) @('', @('2030-01-02T03-04-05Z.json'), "$([char]0xef)$([char]0xbb)$([char]0xbf)OK:$($World.Reports)/2030-01-02T03-04-05Z.json`r`n")
		Assert-Equal $Run.files[0] "$Head$Added`n}"
		Assert-Equal ([Crash]::Told) "${ReadCrash}flush closed out-flush out-closed "
		Assert-Equal @([Crash]::Files | ForEach-Object { $_ -cmatch '^\.2030-01-02T03-04-05Z\.[0-9a-f]{32}\.partial$' }) @($true)
		foreach ($At in 2, 3) { Set-Crash (& $Text); $Run = Write-Crash $Script $Arguments; Assert-Equal @(@($Run.files.Keys).Count, [bool]$Run.receipt.EndsWith("/2030-01-02T03-04-05Z-$At.json`r`n")) @($At, $true) }
		foreach ($Bad in '', 'x2030-01-02T03:04:05Z', '2030-01-02T03:04:05Zx', '../a') { $World.Reports = "$($World.Folder)/bad"; $Crash.timestamp = $Bad; $Crash._transport_reports_dir = $World.Reports; Set-Crash (& $Text); $Run = Write-Crash $Script $Arguments; Assert-Equal @(($Run.said -ne ''), $Run.files.Count, $Run.receipt) @($true, 0, '') $Bad }
		$Crash.timestamp = $World.At
		foreach ($Row in @('write', 'disk full'), @('close', 'no close'), @('move', 'no move'), @('denied', 'denied')) { Set-Crash (& $Text); [Crash]::Fault = $Row[0]; $Run = Write-Crash $Script $Arguments; Assert-Equal @(($Run.said -match "$($Row[1])"), $Run.files.Count, $Run.receipt) @($true, 0, '') $Row[0] }
		foreach ($Folder in $null, '', ' ') { $Crash._transport_reports_dir = $Folder; Set-Crash (& $Text); $Run = Write-Crash $Script $Arguments; Assert-Equal @($Run.said, $Run.receipt) @($World.NoFolder, '') }
	}
}
