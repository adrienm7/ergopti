# tools/test/windows_scripts/test_diagnostics_full_disk.ps1

# ==============================================================================
# MODULE: A Diagnostic on a Full Disk
# DESCRIPTION:
# ergopti_diagnostics.ps1 when a file it wrote can be emptied but not written again:
# the failure is said, and nothing of a half written result is left to be read. On
# its own, since a script keeps the types it was first read with.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
Add-Doubles @'
using System.IO;
public class FullFile : FileStream { public FullFile(string path, FileMode mode, FileAccess access, FileShare share) : base(path, mode, access, share) { } public override void Write(byte[] bytes, int from, int count) { throw new IOException("disk full"); } }
public static class FullDisk {
	public static FileStream Open(string path, FileMode mode, FileAccess access, FileShare share) { return mode == FileMode.Open && access == FileAccess.ReadWrite ? new FullFile(path, mode, access, share) : new FileStream(path, mode, access, share); }
	public static void Move(string from, string to) { File.Move(from, to); }
}
'@
# A name PowerShell is given for a type comes before any type of that name.
[System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')::Add('IO.File', ('FullDisk' -as [type]))

Test-Case 'a result that cannot be written again leaves an empty file, never a piece of one' {
	New-Session
	$Run = Start-Collector
	Assert-Equal @(($Run.said -ne ''), $Run.files['progress.json'], $Run.zip.Count) @($true, '', 0)
}

Complete-Test
