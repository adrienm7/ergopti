# tools/test/windows_scripts/lib/disk.ps1

# ==============================================================================
# MODULE: A Disk That Can Refuse
# DESCRIPTION:
# Stands before the real file calls: each is noted in [Disk]::Calls, and one can
# be made to fail a number of times, as a file an antivirus holds does. A file
# that is not told to refuse is really written, read and moved.
# ==============================================================================

Add-Doubles @'
using System;
using System.Collections.Generic;
using Real = System.IO.File;
public static class Disk {
	class Refusal { public string Call, Ending, Message; public int Left; }
	static List<Refusal> refusals = new List<Refusal>();
	public static List<string> Calls = new List<string>();
	/// The next « times » calls of this name on a path with this ending fail; -1 for all of them.
	public static void Refuse(string call, string ending, int times, string message) {
		refusals.Add(new Refusal { Call = call, Ending = ending, Left = times, Message = message });
	}
	/// What a file with this ending holds once it was moved there: another program got to it first.
	public static Dictionary<string, string> Damaged = new Dictionary<string, string>();
	/// What another program does once a file was moved to a path.
	public static Action<string> Meanwhile;
	public static List<System.IO.FileStream> Read = new List<System.IO.FileStream>();
	public static void Clear() { refusals.Clear(); Read.Clear(); Calls.Clear(); Damaged.Clear(); Meanwhile = null; }
	public static void Note(string call, string path, string more = "") {
		Calls.Add((call + " " + System.IO.Path.GetFileName(path) + " " + more).Trim());
		foreach (var refusal in refusals) {
			if (refusal.Call != call || refusal.Left == 0 || !path.EndsWith(refusal.Ending)) continue;
			refusal.Left--;
			throw new System.IO.IOException(refusal.Message);
		}
	}
}
namespace IO {
	public static class File {
		public static bool Exists(string path) { return Real.Exists(path); }
		public static void AppendAllText(string path, string text) { Disk.Note("append", path); Real.AppendAllText(path, text); }
		public static void WriteAllText(string path, string text, System.Text.Encoding encoding) {
			Disk.Note("write", path, "mark:" + encoding.GetPreamble().Length);
			Real.WriteAllText(path, text, encoding);
		}
		public static string ReadAllText(string path, System.Text.Encoding encoding) { return Real.ReadAllText(path, encoding); }
		/// What is open now: a file left open could not be replaced nor erased on Windows.
		public static System.IO.FileStream OpenRead(string path) { Disk.Note("read", path); var file = Real.OpenRead(path); Disk.Read.Add(file); return file; }
		public static void Delete(string path) { Disk.Note("delete", path); Real.Delete(path); }
		public static void Move(string from, string to) { 
			Disk.Note("move", from, System.IO.Path.GetFileName(to));
			Real.Move(from, to);
			foreach (var damage in Disk.Damaged) if (to.EndsWith(damage.Key)) Real.WriteAllText(to, damage.Value);
			if (Disk.Meanwhile != null) Disk.Meanwhile(to);
		}
		public static void Copy(string from, string to, bool over) { Disk.Note("copy", from, over ? "over" : "new"); Real.Copy(from, to, over); }
		public static void Replace(string from, string to, string backup, bool lenient) {
			Disk.Note("replace", from, lenient ? "lenient" : "strict");
			Real.Replace(from, to, backup, lenient);
		}
	}
	public static class Directory {
		/// As the .NET of Windows PowerShell, for which « *.exe » is every extension that starts so.
		public static string[] GetFiles(string folder, string pattern) {
			Disk.Note("list", folder);
			return System.IO.Directory.GetFiles(folder, pattern.Contains("*") && pattern.EndsWith(".exe") ? pattern + "*" : pattern);
		}
	}
}
'@
