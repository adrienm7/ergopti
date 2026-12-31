# tools/test/windows_scripts/test_diagnostics_full_disk.ps1

# ==============================================================================
# MODULE: A Diagnostic on a Full Disk
# DESCRIPTION:
# ergopti_diagnostics.ps1 when the disk is full: as it first writes a file, which must
# not stop the later ones, and as it writes one again, once it has emptied it. The
# failure is said, and nothing of a half written result is left to be read. On its
# own, since a script keeps the types it was first read with.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
Add-Doubles @'
using System.IO;
public class FullFile : FileStream { public FullFile(string path, FileMode mode, FileAccess access, FileShare share) : base(path, mode, access, share) { } public override void Write(byte[] bytes, int from, int count) { throw new IOException("disk full"); } }
public static class FullDisk {
	/// Whether a file that exists can be written again; the name whose next first write fails; the one that cannot be erased.
	public static bool Again; public static string First, Kept;
	public static FileStream Open(string path, FileMode mode, FileAccess access, FileShare share) {
		bool first = mode == FileMode.CreateNew && Path.GetFileName(path) == First;
		if (first) First = null;
		return first || !Again && mode == FileMode.Open && access == FileAccess.ReadWrite ? new FullFile(path, mode, access, share) : new FileStream(path, mode, access, share);
	}
	public static void Delete(string path) { if (Path.GetFileName(path) == Kept) throw new IOException("held"); File.Delete(path); }
	public static void Move(string from, string to) { File.Move(from, to); }
}
'@
# A name PowerShell is given for a type comes before any type of that name.
[System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')::Add('IO.File', ('FullDisk' -as [type]))

Test-Case 'a result that cannot be written again leaves an empty file, never a piece of one' {
	New-Session; [FullDisk]::Again = $false
	$Run = Start-Collector
	Assert-Equal @(($Run.said -ne ''), $Run.files['progress.json'], $Run.zip.Count) @($true, '', 0)
}

Test-Case 'a result whose first writing failed can be written later, and the archive is made' {
	[FullDisk]::Again = $true
	foreach ($Name in 'progress.json', 'manifest.json') {
		New-Session; [FullDisk]::First = "$Name.tmp"
		$Run = Start-Collector
		Assert-Equal @($Run.said, $Run.code, [FullDisk]::First) @('', 1, $null) $Name
		Assert-Equal @($Run.files.Keys | Where-Object { $_.EndsWith('.tmp') }) @() 'what was half written'
		Assert-Equal ($Run.files[$Name].Length -gt 2) $true "$Name was written since"
		Assert-Equal (Read-Json $Run.zip['failure.json']).reason 'collector_error' 'the archive tells the failure'
	}
}

Test-Case 'a half written file that cannot be erased is told, and does not hide why it is one' {
	[FullDisk]::Again = $true
	$Held = { param($Name) New-Session; [FullDisk]::First = "$Name.tmp"; [FullDisk]::Kept = "$Name.tmp"; try { Start-Collector } finally { [FullDisk]::Kept = $null } }
	$Cleanup = (& $Held 'uia-target.json').rows.cleanup
	Assert-Equal @($Cleanup.status, @($Cleanup.receipt.errors.operation)) @('FAIL', @('half_written_file_retirement'))
	Assert-Equal ($Cleanup.receipt.errors[0].error_code -is [long]) $true 'with its number'
	$Run = & $Held 'summary.md'
	Assert-Equal ($Run.said -match 'disk full') $true $Run.said
}

Complete-Test
