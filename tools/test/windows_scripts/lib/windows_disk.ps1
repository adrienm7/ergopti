# tools/test/windows_scripts/lib/windows_disk.ps1

# ==============================================================================
# MODULE: A Disk Named As Windows Names Its Own
# DESCRIPTION:
# Real files in the private folder of a test, which the script under test knows as
# C:\...: the rules of Windows for a path, access lists, file identities, and the
# native calls of ergopti_ollama_managed_native.dll. Dot-sourced after world.ps1;
# Linux only, for the numbers of its files.
#
# FEATURES & RATIONALE:
# 1. Nothing outside that folder can be opened, moved or erased: a path that is
#    not under C:\ has no place on the disk, and a deletion is checked once more
#    on the real file its handle holds.
# 2. [Drive]::Held lists what is open: a script that leaves something open shows it.
# 3. An identity is the inode of the open file, which a rename keeps and a copy
#    does not, as the file index of Windows.
# ==============================================================================

Add-Doubles @'
#pragma warning disable 0108, 0114
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Runtime.InteropServices;
using Real = System.IO;
public static class Drive {
	class Refusal { public string Call, Ending; public int Left, Error, Skipped; }
	static List<Refusal> refusals = new List<Refusal>();
	public static string Root;
	public static long Free;
	public static List<string> Held = new List<string>(), Calls = new List<string>();
	/// The access list of each folder, by the number of its file.
	public static Dictionary<ulong, string> Lists = new Dictionary<ulong, string>();
	[DllImport("libc")] static extern int fstat(int file, byte[] answer);
	[DllImport("libc")] static extern int open(string path, int flags);
	[DllImport("libc")] static extern int close(int file);
	public static void Clear(string root) {
		if (!Real.Path.GetFileName(Real.Path.GetDirectoryName(root)).StartsWith("ergopti-scripts-")) throw new ArgumentException("No disk in " + root);
		Root = root; Free = 1L << 40; Held.Clear(); Calls.Clear(); refusals.Clear(); Lists.Clear(); Before = null; marked.Clear();
	}
	/// The next « times » calls of this name on a path with this ending fail with a number of Windows; -1 for all.
	public static void Refuse(string call, string ending, int times, int error) { Refuse(call, ending, times, error, 0); }
	/// The same, once so many of them went well.
	public static void Refuse(string call, string ending, int times, int error, int skipped) { refusals.Add(new Refusal { Call = call, Ending = ending, Left = times, Error = error, Skipped = skipped }); }
	public static void Allow() { refusals.Clear(); }
	public static bool Refuses(string call, string path) {
		foreach (var refusal in refusals) {
			if (refusal.Call != call || refusal.Left == 0 || !path.EndsWith(refusal.Ending)) continue;
			if (refusal.Skipped-- > 0) continue;
			refusal.Left--;
			Marshal.SetLastPInvokeError(refusal.Error);
			return true;
		}
		return false;
	}
	/// What another program does as a script makes a call, once.
	public static Action Meanwhile; public static string Before;
	public static void Note(string call, string path) {
		if (Before == call + " " + path) { Before = null; Meanwhile(); }
		Calls.Add(call + " " + path);
		if (Refuses(call, path)) throw new Win32Exception(Marshal.GetLastPInvokeError());
	}
	/// Where a file of Windows really is.
	public static string At(string path) {
		var full = Windows.Full(path);
		if (!full.StartsWith("C:\\", StringComparison.OrdinalIgnoreCase)) throw new Win32Exception(3);
		return (Root + "/" + full.Substring(3).Replace('\\', '/')).TrimEnd('/');
	}
	public static string Name(string real) {
		if (real != Root && !real.StartsWith(Root + "/")) throw new InvalidOperationException("FENCE: " + real + " is outside the folder of the test");
		return "C:\\" + real.Substring(Root.Length).TrimStart('/').Replace('/', '\\');
	}
	public static string Behind(IntPtr handle) { return Real.File.ResolveLinkTarget("/proc/self/fd/" + handle, false).FullName; }
	public static bool IsLink(string real) { return new Real.FileInfo(real).LinkTarget != null; }
	public static bool Exists(string real) { return IsLink(real) || Real.File.Exists(real) || Real.Directory.Exists(real); }
	public static byte[] Stat(IntPtr handle) {
		var answer = new byte[256];
		if (fstat(handle.ToInt32(), answer) != 0) throw new Win32Exception(6);
		return answer;
	}
	public static ulong Number(IntPtr handle) { return BitConverter.ToUInt64(Stat(handle), 8); }
	public static IntPtr OpenFolder(string path, string how) {
		Note(how, path);
		var real = At(path);
		if (!Exists(real)) throw new Win32Exception(2);
		if (IsLink(real) || !Real.Directory.Exists(real)) throw new Win32Exception(4390, "Untrusted managed directory shape.");
		int file = open(real, 0);
		if (file < 0) throw new Win32Exception(5);
		Held.Add(how + " " + file);
		return new IntPtr(file);
	}
	/// The folders marked to be erased, which Windows does once their handle is closed.
	static HashSet<long> marked = new HashSet<long>();
	public static bool Close(IntPtr handle) {
		var path = Name(Behind(handle).Replace(" (deleted)", ""));
		Calls.Add("close " + path);
		if (Refuses("close", path)) return false;
		Held.RemoveAll(held => held.EndsWith(" " + handle));
		if (marked.Remove(handle.ToInt64())) Real.Directory.Delete(At(path), false);
		var closed = close(handle.ToInt32()) == 0;
		if (Before == "close " + path) { Before = null; Meanwhile(); }
		return closed;
	}
	public static void Erase(IntPtr handle) {
		var real = Behind(handle);
		var name = Name(real);
		Note("erase", name);
		// Only a handle opened to erase may.
		if (!Held.Contains("lease folder " + handle) && !Held.Contains("lease " + name)) throw new Win32Exception(5);
		if (!Real.Directory.Exists(real)) { Real.File.Delete(real); return; }
		if (Real.Directory.EnumerateFileSystemEntries(real).Any()) throw new Win32Exception(145);
		marked.Add(handle.ToInt64());
	}
	public static string List(string path) {
		var file = open(At(path), 0);
		try { string found; return Lists.TryGetValue(Number(new IntPtr(file)), out found) ? found : null; } finally { close(file); }
	}
	public static void SetList(string path, string list) {
		var file = open(At(path), 0);
		try { Lists[Number(new IntPtr(file))] = list; } finally { close(file); }
	}
}
/// A stream that says when it is closed, and can be too full to write.
public class Watched : Real.FileStream {
	string name; int file; bool gone;
	public Watched(string path, Real.FileMode mode, Real.FileAccess access, string how) : base(Drive.At(path), mode, access, Real.FileShare.ReadWrite | Real.FileShare.Delete) {
		name = path; file = SafeFileHandle.DangerousGetHandle().ToInt32();
		Drive.Held.Add(how + " " + path);
		tag = how + " " + path;
	}
	string tag;
	public override void Write(byte[] bytes, int offset, int count) { Drive.Note("write", name); base.Write(bytes, offset, count); }
	public override void Flush(bool disk) { if (disk) Drive.Calls.Add("keep " + name); base.Flush(disk); }
	/// As in the .NET of Windows PowerShell, which refuses it once the stream is closed.
	public override Microsoft.Win32.SafeHandles.SafeFileHandle SafeFileHandle { get { if (gone) throw new ObjectDisposedException(name); return base.SafeFileHandle; } }
	public override int Read(byte[] bytes, int offset, int count) { if (Drive.Refuses("digest", name)) throw new Real.IOException("It cannot be read."); return base.Read(bytes, offset, count); }
	protected override void Dispose(bool disposing) {
		if (disposing && !gone && Drive.Refuses("break", name)) { gone = true; Drive.Held.Remove(tag); base.Dispose(true); throw new Real.IOException("It broke while it was closed."); }
		// A file Windows does not close stays open with its handle.
		if (disposing && !gone && Drive.Refuses("close", name)) { Drive.Held.Remove(tag); return; }
		if (disposing && !gone) { gone = true; Drive.Held.Remove(tag); }
		base.Dispose(disposing);
	}
}
/// The rules of Windows for a path, whatever system the test runs on.
public static class Windows {
	public static string Full(string path) {
		if (path.IndexOf('\0') >= 0) throw new ArgumentException("Illegal characters in path.");
		path = path.Replace('/', '\\');
		if (path.Length < 3 || path[1] != ':' || path[2] != '\\') return "C:\\current\\" + path;
		var parts = new List<string>();
		foreach (var part in path.Substring(3).Split('\\')) {
			if (part == "" || part == ".") continue;
			if (part == "..") { if (parts.Count > 0) parts.RemoveAt(parts.Count - 1); } else parts.Add(part);
		}
		return path.Substring(0, 3) + string.Join("\\", parts);
	}
}
namespace IO {
	public static class Path {
		public static string Combine(string left, string right) {
			// The .NET of Windows PowerShell refuses these here.
			if ((left + right).IndexOfAny(new[] { '"', '<', '>', '|' }) >= 0) throw new ArgumentException("Illegal characters in path.");
			return right.Length > 1 && right[1] == ':' || right.StartsWith("\\") ? right : left == "" ? right : left.EndsWith("\\") ? left + right : right == "" ? left : left + "\\" + right;
		}
		public static string GetFullPath(string path) { return Windows.Full(path); }
		public static string GetFileName(string path) { return path.Substring(path.LastIndexOfAny(new[] { '\\', '/' }) + 1); }
		public static string GetPathRoot(string path) { return path.Substring(0, 3); }
		public static string GetDirectoryName(string path) {
			if (path == null || path.Length <= 3) return null;
			var parent = path.Substring(0, path.LastIndexOf('\\'));
			return parent.Length == 2 ? parent + "\\" : parent;
		}
		public static char[] GetInvalidFileNameChars() { return Enumerable.Range(0, 32).Select(code => (char)code).Concat("\"<>|:*?\\/").ToArray(); }
	}
	public static class Directory {
		public static bool Exists(string path) { return Real.Directory.Exists(Drive.At(path)); }
		public static object CreateDirectory(string path) { Drive.Note("make", path); return Real.Directory.CreateDirectory(Drive.At(path)); }
	}
	public static class File {
		public static byte[] ReadAllBytes(string path) { Drive.Note("load", path); return Real.File.ReadAllBytes(Drive.At(path)); }
		public static Real.FileStream Open(string path, Real.FileMode mode, Real.FileAccess access, Real.FileShare share) {
			Drive.Note("open " + mode + " " + access + " " + share, path);
			return new Watched(path, mode, access, "stream");
		}
	}
	public class FileInfo {
		Real.FileInfo real;
		public FileInfo(string path) { real = new Real.FileInfo(Drive.At(path)); }
		public bool Exists { get { return real.Exists; } }
		public long Length { get { return real.Length; } }
	}
	public class DirectoryInfo {
		public string FullName;
		public DirectoryInfo(string path) { FullName = path; }
		public DirectoryInfo Parent { get { var parent = Path.GetDirectoryName(FullName); return parent == null ? null : new DirectoryInfo(parent); } }
	}
	public class DriveInfo {
		public DriveInfo(string root) { if (root != "C:\\") throw new ArgumentException(root); }
		public long AvailableFreeSpace { get { return Drive.Free; } }
	}
}
namespace Ergopti.Ollama {
	public static class ManagedNative {
		public static bool PathIsAbsent(string path) { Drive.Note("look", path); return !Drive.Exists(Drive.At(path)); }
		public static void DeleteExactDirectory(IntPtr handle) { Drive.Erase(handle); }
		static Real.FileStream File(string path, string how) {
			Drive.Note(how, path);
			var real = Drive.At(path);
			if (!Drive.Exists(real)) throw new Win32Exception(2);
			if (Drive.IsLink(real) || !Real.File.Exists(real)) throw new Win32Exception(4390, "Source is not a regular non-reparse file.");
			return new Watched(path, Real.FileMode.Open, Real.FileAccess.Read, how);
		}
		public static Real.FileStream OpenRegularFile(string path, bool retire) { return File(path, retire ? "lease" : "read"); }
		public static Real.FileStream OpenObservedFile(string path) { return File(path, "observe"); }
		public static IntPtr OpenObservedDirectory(string path) { return Drive.OpenFolder(path, "observe folder"); }
		public static IntPtr OpenDirectory(string path, bool rename) { return Drive.OpenFolder(path, rename ? "lease folder" : "hold folder"); }
		public static bool CloseHandle(IntPtr handle) { return Drive.Close(handle); }
		public static string Identity(IntPtr handle) {
			var answer = Drive.Stat(handle);
			ulong index = BitConverter.ToUInt64(answer, 8);
			return ((uint)BitConverter.ToUInt64(answer, 0)).ToString("x8") + ":" + index.ToString("x16");
		}
		public static Real.FileStream CreateOwnedFile(string path) {
			Drive.Note("create", path);
			if (Drive.Exists(Drive.At(path))) throw new Win32Exception(80);
			return new Watched(path, Real.FileMode.CreateNew, Real.FileAccess.ReadWrite, "create");
		}
		public static void CreateProtectedDirectory(string path, byte[] descriptor) {
			Drive.Note("make protected", path);
			if (Drive.Exists(Drive.At(path))) throw new Win32Exception(183);
			Real.Directory.CreateDirectory(Drive.At(path));
			Drive.SetList(path, System.Text.Encoding.UTF8.GetString(descriptor));
		}
		public static void RenameCreate(IntPtr source, string destination) {
			var from = Drive.Behind(source);
			Drive.Note("rename to", destination);
			if (!Drive.Held.Contains("lease folder " + source)) throw new Win32Exception(5);
			if (Drive.Held.Any(held => held.Contains(Drive.Name(from) + "\\"))) throw new Win32Exception(5);
			if (Drive.Exists(Drive.At(destination))) throw new Win32Exception(183);
			Real.Directory.Move(from, Drive.At(destination));
		}
	}
}
namespace Security.Principal {
	public class Sid { public string Value; public Sid(string value) { Value = value; } }
	public class WindowsIdentity { public Sid User = new Sid("S-1-5-21-7"); public static WindowsIdentity GetCurrent() { return new WindowsIdentity(); } }
}
namespace Security.AccessControl {
	public class DirectorySecurity {
		string text;
		public void SetSecurityDescriptorSddlForm(string given) { text = given; }
		public byte[] GetSecurityDescriptorBinaryForm() { return System.Text.Encoding.UTF8.GetBytes(text); }
	}
	public class Rule {
		public bool IsInherited;
		public System.Security.AccessControl.AccessControlType AccessControlType;
		public System.Security.AccessControl.FileSystemRights FileSystemRights;
		public System.Security.AccessControl.InheritanceFlags InheritanceFlags;
		public System.Security.AccessControl.PropagationFlags PropagationFlags;
		public Security.Principal.Sid IdentityReference;
	}
	/// What Windows reads back from « O:<owner>D:P(type;flags;rights;;;who)... »; « ! » marks a list out of order.
	public class Written {
		string owner; List<Rule> rules = new List<Rule>();
		public bool AreAccessRulesProtected, AreAccessRulesCanonical;
		static string Who(string name) { return name == "SY" ? "S-1-5-18" : name == "BA" ? "S-1-5-32-544" : name == "CO" ? "S-1-3-0" : name; }
		public Written(string text) {
			var parts = text.Split(new[] { "D:" }, 2, StringSplitOptions.None);
			owner = Who(parts[0].Substring(2));
			AreAccessRulesCanonical = !text.EndsWith("!");
			AreAccessRulesProtected = parts[1].StartsWith("P");
			foreach (System.Text.RegularExpressions.Match match in System.Text.RegularExpressions.Regex.Matches(parts[1], "\\((\\w);(\\w*);(\\w+);;;([\\w-]+)\\)")) {
				string flags = match.Groups[2].Value, rights = match.Groups[3].Value;
				var rule = new Rule { IdentityReference = new Security.Principal.Sid(Who(match.Groups[4].Value)), IsInherited = flags.Contains("ID") };
				rule.AccessControlType = match.Groups[1].Value == "A" ? 0 : (System.Security.AccessControl.AccessControlType)1;
				rule.FileSystemRights = (System.Security.AccessControl.FileSystemRights)(rights == "FA" ? 0x1f01ff : Convert.ToInt32(rights, 16));
				rule.InheritanceFlags = (System.Security.AccessControl.InheritanceFlags)((flags.Contains("CI") ? 1 : 0) | (flags.Contains("OI") ? 2 : 0));
				rule.PropagationFlags = (System.Security.AccessControl.PropagationFlags)((flags.Contains("NP") ? 1 : 0) | (flags.Contains("IO") ? 2 : 0));
				rules.Add(rule);
			}
		}
		public Security.Principal.Sid GetOwner(Type kind) { return new Security.Principal.Sid(owner); }
		public Rule[] GetAccessRules(bool written, bool inherited, Type kind) { return rules.Where(rule => rule.IsInherited ? inherited : written).ToArray(); }
	}
}
/// What the script prints, its first bytes included, kept from the test's own output.
public static class Console {
	public static Real.MemoryStream Bytes = new Real.MemoryStream();
	public static Real.StringWriter Error = new Real.StringWriter();
	public static object OutputEncoding;
	static Real.StreamWriter writer = new Real.StreamWriter(Bytes, new System.Text.UTF8Encoding(false)) { AutoFlush = true };
	public static Real.TextWriter Out { get { return writer; } }
	public static Real.Stream OpenStandardOutput() { return Bytes; }
}
public static class Spoken {
	public static string Out() { return System.Text.Encoding.UTF8.GetString(Console.Bytes.ToArray()); }
	public static string Error() { return Console.Error.ToString(); }
	public static void Clear() { Console.Bytes.SetLength(0); Console.Error.GetStringBuilder().Clear(); }
}
public class Machine { public PlatformID Platform; }
public static class Environment {
	public enum SpecialFolder { LocalApplicationData = 28 }
	public static Machine OSVersion { get { return new Machine { Platform = Host.Platform }; } }
	public static string NewLine { get { return "\r\n"; } }
	public static string GetEnvironmentVariable(string name, string target) { return target == "Process" ? System.Environment.GetEnvironmentVariable(name) : null; }
	public static string GetFolderPath(SpecialFolder folder) { return "C:\\Profiles\\me\\AppData\\Local"; }
}
public static class Host { public static PlatformID Platform = PlatformID.Win32NT; }
'@

function Get-Acl([string]$LiteralPath) {
	$Written = [Drive]::List($LiteralPath)
	if ($null -eq $Written) { throw "No access list was given to $LiteralPath." }
	return ('Security.AccessControl.Written' -as [type])::new($Written)
}

function Get-ChildItem([string]$LiteralPath, [switch]$Force, [string]$Filter = '*') {
	if (-not $Force) { throw 'A hidden file would be missed.' }
	foreach ($Real in [System.IO.Directory]::GetFileSystemEntries([Drive]::At($LiteralPath), $Filter) | Sort-Object -CaseSensitive) {
		$Attributes = [System.IO.File]::GetAttributes($Real)
		[pscustomobject]@{ Name = [System.IO.Path]::GetFileName($Real); FullName = [Drive]::Name($Real); Attributes = $Attributes; PSIsContainer = ($Attributes -band [System.IO.FileAttributes]::Directory) -ne 0 }
	}
}

<#
.SYNOPSIS
Writes a file of the Windows disk, with its folders.
#>
function Write-WindowsFile([string]$Path, [string]$Text) { Write-Fixture ([Drive]::At($Path)) $Text }

<#
.SYNOPSIS
The files and folders under a folder of the Windows disk, by their path.
#>
function Get-WindowsTree([string]$Path) {
	$Real = [Drive]::At($Path)
	[string[]]$Names = @([System.IO.Directory]::GetFileSystemEntries($Real, '*', 'AllDirectories') | ForEach-Object { $_.Substring($Real.Length + 1) })
	[Array]::Sort($Names, [StringComparer]::Ordinal)
	return ,$Names
}
