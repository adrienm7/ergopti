# tools/test/windows_scripts/lib/sharing.ps1

# ==============================================================================
# MODULE: Files Windows Does Not Share
# DESCRIPTION:
# Linux lets a program write a file another handle holds. Windows refuses it, so
# a handle a script forgets to close breaks its next step there and nothing here.
# The files a script opens by [IO.File] are counted, and refused, as Windows would.
# ==============================================================================

Add-Doubles @'
using System.Collections.Generic; using System.IO;
public static class Shared {
	public static List<string> Open = new List<string>();
	public static void Free(string path) { if (Open.Contains(path)) throw new IOException("The process cannot access " + System.IO.Path.GetFileName(path) + " because it is being used by another process."); }
}
public class SharedFile : FileStream {
	string path;
	public SharedFile(string path, FileMode mode, FileAccess access, FileShare share) : base(path, mode, access, share) { this.path = path; Shared.Open.Add(path); }
	protected override void Dispose(bool disposing) { if (path != null) Shared.Open.Remove(path); path = null; base.Dispose(disposing); }
}
namespace IO { public static class File {
	public static FileStream Open(string path, FileMode mode, FileAccess access, FileShare share) { if (share == FileShare.None || access != FileAccess.Read) Shared.Free(path); return new SharedFile(path, mode, access, share); }
	public static bool Exists(string path) { return System.IO.File.Exists(path); }
	public static void WriteAllBytes(string path, byte[] bytes) { Shared.Free(path); System.IO.File.WriteAllBytes(path, bytes); }
	public static void Delete(string path) { Shared.Free(path); System.IO.File.Delete(path); }
} }
/// A file its owner handed over, that says how it was treated.
public class OwnedFile : FileStream {
	public static List<string> Told = new List<string>(); public static string Fault;
	public OwnedFile(string path) : base(path, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.None) { Told.Clear(); }
	public override void Flush(bool toDisk) { Told.Add("flush " + toDisk); if (Fault == "flush") throw new IOException("no flush"); base.Flush(toDisk); }
	public override void SetLength(long length) { Told.Add("length " + length); if (Fault == "length") throw new IOException("no length"); base.SetLength(length); }
	protected override void Dispose(bool disposing) { base.Dispose(disposing); if (disposing && Fault == "close") { Fault = ""; throw new IOException("no close"); } }
}
'@
