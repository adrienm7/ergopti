# tools/test/windows_scripts/lib/held_readers.ps1

# ==============================================================================
# MODULE: The Digests and Readers a Script Holds
# DESCRIPTION:
# Counts what a script opens to hash or to read a file and does not close.
# Dot-sourced right after world.ps1: PowerShell keeps the first type it finds for a
# name, so a script that was loaded before would go on with the real ones.
# ==============================================================================

Add-Doubles @'
using System;
using System.IO;
public static class Held { public static int Digests, Readers; }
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
'@

function Assert-Unheld([string]$What = '') { Assert-Equal @([Held]::Digests, [Held]::Readers) @(0, 0) "digests and readers still open $What" }
