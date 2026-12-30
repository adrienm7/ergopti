# tools/test/windows_scripts/lib/ollama_watch.ps1

# ==============================================================================
# MODULE: What the Ollama Scripts Hold, and Why They Refuse
# DESCRIPTION:
# Counts the digests and the readers a script opens and closes, plans the time its
# lookups take, and lets a case act just before a file is read back. Dot-sourced
# after ollama_runtime.ps1.
# ==============================================================================

Add-Doubles @'
using System;
using System.IO;
public static class Held { public static int Digests, Readers; public static long Passed; }
namespace Security.Cryptography {
	public class SHA256 : IDisposable {
		System.Security.Cryptography.SHA256 real = System.Security.Cryptography.SHA256.Create();
		public static SHA256 Create() { Held.Digests++; return new SHA256(); }
		public byte[] ComputeHash(byte[] bytes) { return real.ComputeHash(bytes); }
		public byte[] ComputeHash(Stream stream) { return real.ComputeHash(stream); }
		public void Dispose() { Held.Digests--; real.Dispose(); }
	}
}
namespace IO {
	public class StreamReader : System.IO.StreamReader {
		public StreamReader(Stream stream, System.Text.Encoding encoding, bool detect, int size, bool open) : base(stream, encoding, detect, size, open) { Held.Readers++; }
		protected override void Dispose(bool disposing) { if (disposing) Held.Readers--; base.Dispose(disposing); }
	}
}
namespace Diagnostics {
	/// A clock on which the time a case plans has passed.
	public class Stopwatch { public static Stopwatch StartNew() { return new Stopwatch(); } public long ElapsedMilliseconds { get { return Held.Passed; } } }
}
'@

# Appended to the helper a script is given: what a case does before a file is read back.
$Hooks = @'

function Open-OllamaReadFile([string]$Path, [bool]$Retire = $false) { & $World.BeforeRead $Path $Retire; return [Ergopti.Ollama.ManagedNative]::OpenRegularFile($Path, $Retire) }
function Initialize-OllamaRuntimeObservation([string]$Directory) { $World.Directory = $Directory }
'@

<#
.SYNOPSIS
Gives the helper of a script its hooks; gives its new digest.
#>
function Add-Hooks {
	$World.BeforeRead = { }; $World.Directory = $null
	[System.IO.File]::AppendAllText([Drive]::At('C:\app\ollama_managed_files.ps1'), $Hooks)
	return Get-FileDigest 'C:\app\ollama_managed_files.ps1'
}

<#
.SYNOPSIS
Requires the last run to have been refused for this reason, with its digests and readers closed.
#>
function Assert-Reason([string]$Reason, [string]$What = '') {
	$Said = [string]$World.Why
	if (-not $Said.StartsWith("$Reason ", [System.StringComparison]::Ordinal)) { throw "$What was refused for « $Said » instead of « $Reason »" }
	Assert-Unheld $What
}
function Assert-Unheld([string]$What = '') { Assert-Equal @([Held]::Digests, [Held]::Readers) @(0, 0) "digests and readers still open $What" }
