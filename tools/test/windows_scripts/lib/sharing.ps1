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
	public static List<string> Open = new List<string>(), Told = new List<string>();
	/// The end of a path whose reading, or whose closing, Windows refuses, and its number for the first; of one on a disk that is full.
	public static string Unreadable, Unclosed, Unerasable, Full; public static int Number = 32;
	public static void Clear() { Open.Clear(); Told.Clear(); Unreadable = null; Unclosed = null; Unerasable = null; Full = null; }
	public static void Erase(string path) { if (Unerasable != null && System.Text.RegularExpressions.Regex.IsMatch(path, Unerasable)) throw new Unread(5); }
	public static void Free(string path) { if (Open.Contains(path)) throw new IOException("The process cannot access " + System.IO.Path.GetFileName(path) + " because it is being used by another process."); }
}
public class SharedFile : FileStream {
	string path;
	public SharedFile(string path, FileMode mode, FileAccess access, FileShare share) : base(path, mode, access, share) { this.path = path; Shared.Open.Add(path); }
	public override void Write(byte[] bytes, int from, int count) { if (Shared.Full != null && path.EndsWith(Shared.Full)) throw new Unread(112); base.Write(bytes, from, count); }
	public override void Flush(bool toDisk) { if (toDisk) Shared.Told.Add("on disk " + System.IO.Path.GetFileName(path) + " " + Length); base.Flush(toDisk); }
	protected override void Dispose(bool disposing) { var held = path; if (path != null) Shared.Open.Remove(path); path = null; base.Dispose(disposing); if (disposing && held != null && Shared.Unclosed != null && held.EndsWith(Shared.Unclosed)) throw new IOException("no close"); }
}
public class Unread : IOException { public Unread(int number) : base("Windows refuses it.", unchecked((int)0x80070000) | number) { } }
namespace IO { public static class File {
	public static FileStream Open(string path, FileMode mode, FileAccess access, FileShare share) { if (Shared.Unreadable != null && access == FileAccess.Read && path.EndsWith(Shared.Unreadable)) throw new Unread(Shared.Number); if (share == FileShare.None || access != FileAccess.Read) Shared.Free(path); return new SharedFile(path, mode, access, share); }
	public static bool Exists(string path) { return System.IO.File.Exists(path); }
	public static string ReadAllText(string path) { return System.IO.File.ReadAllText(path); }
	public static string ReadAllText(string path, System.Text.Encoding encoding) { return System.IO.File.ReadAllText(path, encoding); }
	public static byte[] ReadAllBytes(string path) { return System.IO.File.ReadAllBytes(path); }
	public static void WriteAllText(string path, string text) { Shared.Free(path); System.IO.File.WriteAllText(path, text); }
	public static void WriteAllText(string path, string text, System.Text.Encoding encoding) { Shared.Free(path); System.IO.File.WriteAllText(path, text, encoding); }
	public static void WriteAllBytes(string path, byte[] bytes) { Shared.Free(path); System.IO.File.WriteAllBytes(path, bytes); }
	public static void Delete(string path) { Shared.Erase(path); Shared.Free(path); System.IO.File.Delete(path); }
}
public static class Directory {
	public static object CreateDirectory(string path) { return System.IO.Directory.CreateDirectory(path); }
	public static bool Exists(string path) { return System.IO.Directory.Exists(path); }
	public static void Delete(string path, bool all) { Shared.Erase(path); System.IO.Directory.Delete(path, all); }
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
