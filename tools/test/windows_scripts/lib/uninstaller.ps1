# tools/test/windows_scripts/lib/uninstaller.ps1

# ==============================================================================
# MODULE: The Machine the Uninstaller Works On
# DESCRIPTION:
# File identities, Recycle Bin, shortcuts, message boxes and folders of Windows
# for ergopti_uninstall.ps1. An identity is the inode of the open file, which no
# rename changes and no copy keeps, as the file index of Windows. Dot-sourced
# after world.ps1; Linux only, for that number.
# ==============================================================================

. (Join-Path $PSScriptRoot 'events.ps1')

Add-Doubles @'
#pragma warning disable 0436
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
/// Nothing a script under test asks may be erased or moved outside the folder of its test,
/// whatever a mutant makes of the checks that should have refused it.
public static class Fence {
	static string root;
	public static void Set(string folder) {
		var full = System.IO.Path.GetFullPath(folder);
		if (!full.StartsWith(System.IO.Path.GetTempPath()) || !System.IO.Path.GetFileName(full).StartsWith("ergopti-scripts-")) throw new ArgumentException("No fence around " + folder);
		root = full + "/";
	}
	public static string Inside(string path) {
		var full = System.IO.Path.GetFullPath(path);
		if (root == null || !full.StartsWith(root, StringComparison.Ordinal)) throw new InvalidOperationException("FENCE: " + full + " is outside the folder of the test");
		return path;
	}
}
public static class Machine {
	public static bool Identifies = true;
	public static string Startup, Temp;
	public static int Closed, Reading;
	public static List<string> Loaded = new List<string>(), Boxes = new List<string>(), Recycled = new List<string>(), Opened = new List<string>(), Released = new List<string>();
	/// What the Recycle Bin does with a file: « moves », « copies » (another object), « keeps » or « refuses ».
	public static string Bin = "moves", BinFolder;
	/// A test's own way to the double below: its file was parsed before that one existed.
	public static void Recycle(string path) {
		Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile(path, Microsoft.VisualBasic.FileIO.UIOption.OnlyErrorDialogs,
			Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin, Microsoft.VisualBasic.FileIO.UICancelOption.ThrowException);
	}
	public static void Clear() {
		Identifies = true; Bin = "moves"; Closed = 0; Reading = 0;
		foreach (var list in new[] { Loaded, Boxes, Recycled, Opened, Released }) list.Clear();
	}
}
namespace Management.Automation { public class PSObject { } }
namespace Microsoft.PowerShell.Commands {
	public struct Information { public uint VolumeSerialNumber, FileIndexHigh, FileIndexLow; }
	static class InternalSymbolicLinkLinkCodeMethods {
		[DllImport("libc")] static extern int fstat(int file, byte[] answer);
		internal static bool GetFileInformationByHandle(IntPtr handle, out Information information) {
			var answer = new byte[256];
			information = new Information();
			if (!Machine.Identifies || fstat(handle.ToInt32(), answer) != 0) return false;
			ulong index = BitConverter.ToUInt64(answer, 8);
			information.VolumeSerialNumber = (uint)BitConverter.ToUInt64(answer, 0);
			information.FileIndexHigh = (uint)(index >> 32);
			information.FileIndexLow = (uint)index;
			return true;
		}
	}
}
namespace IO {
	public class FileStream : System.IO.FileStream {
		public FileStream(string path, System.IO.FileMode mode, System.IO.FileAccess access, System.IO.FileShare share) : base(path, mode, access, share) {
			Machine.Opened.Add("pin " + share);
		}
		public FileStream(string path, System.IO.FileMode mode, System.Security.AccessControl.FileSystemRights rights, System.IO.FileShare share, int buffer, System.IO.FileOptions options)
			: base(path, mode, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite | System.IO.FileShare.Delete) {
			Machine.Opened.Add("anchor " + rights + " / " + share);
		}
		protected override void Dispose(bool disposing) { if (disposing) Machine.Closed++; base.Dispose(disposing); }
	}
	public class Reader : System.IO.FileStream {
		public Reader(string path) : base(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.Read) { Machine.Reading++; }
		protected override void Dispose(bool disposing) { if (disposing) Machine.Reading--; base.Dispose(disposing); }
	}
	public static class File {
		public static FileStream Open(string path, System.IO.FileMode mode, System.IO.FileAccess access, System.IO.FileShare share) { return new FileStream(path, mode, access, share); }
		public static System.IO.FileStream OpenRead(string path) { return new Reader(path); }
		public static void Move(string from, string to) { System.IO.File.Move(Fence.Inside(from), Fence.Inside(to)); }
		public static void Delete(string path) {
			// Windows refuses a folder here, a link to one too; Linux takes the link.
			if (System.IO.Directory.Exists(path)) throw new UnauthorizedAccessException(path);
			System.IO.File.Delete(Fence.Inside(path));
		}
		public static bool Exists(string path) { return System.IO.File.Exists(path); }
		public static System.IO.FileAttributes GetAttributes(string path) { return System.IO.File.GetAttributes(path); }
	}
	public static class Directory {
		public static bool Exists(string path) { return System.IO.Directory.Exists(path); }
		public static string[] GetFileSystemEntries(string path) { return System.IO.Directory.GetFileSystemEntries(Fence.Inside(path)); }
		public static void Delete(string path, bool recursive) {
			// The script removes links one by one because Windows would follow them here.
			if (recursive) throw new InvalidOperationException("FENCE: no tree is deleted at once");
			System.IO.Directory.Delete(Fence.Inside(path), false);
		}
	}
}
namespace Security.Principal {
	public class Sid { public string Value = "S-1-5-21-7"; }
	public class WindowsIdentity { public Sid User = new Sid(); public static WindowsIdentity GetCurrent() { return new WindowsIdentity(); } }
}
namespace Reflection { public static class Assembly { public static object Load(string name) { Machine.Loaded.Add(name); return name; } } }
namespace Runtime.InteropServices { public static class Marshal { public static int ReleaseComObject(object held) { Machine.Released.Add(held.GetType().Name); return 0; } } }
namespace Windows.Forms { public static class MessageBox { public static string Show(string text, string title) { Machine.Boxes.Add(title + ": " + text); return "OK"; } } }
namespace Microsoft.VisualBasic.FileIO {
	public enum UIOption { OnlyErrorDialogs = 2, AllDialogs = 3 }
	public enum RecycleOption { DeletePermanently = 2, SendToRecycleBin = 3 }
	public enum UICancelOption { DoNothing = 2, ThrowException = 3 }
	public static class FileSystem {
		public static void DeleteFile(string path, UIOption dialogs, RecycleOption recycle, UICancelOption cancel) {
			Machine.Recycled.Add(dialogs + " " + recycle + " " + cancel);
			if (Machine.Bin == "refuses") throw new OperationCanceledException("The recycle was canceled.");
			if (Machine.Bin == "keeps") return;
			System.IO.Directory.CreateDirectory(Machine.BinFolder);
			var into = System.IO.Path.Combine(Machine.BinFolder, "$RABC123.exe");
			Fence.Inside(path);
			if (Machine.Bin == "copies") { System.IO.File.Copy(path, into); System.IO.File.Delete(path); }
			else System.IO.File.Move(path, into);
		}
	}
}
public class Link {
	public string Arguments = "", Path, Shown;
	public static Dictionary<string, string[]> Written = new Dictionary<string, string[]>();
	// The shell writes a folder it knows under one spelling only.
	public string TargetPath { get { return Shown; } set { Shown = value.Replace("/SHORT~1/", "/short name/"); } }
}
public class Shell {
	public Link CreateShortcut(string path) {
		if (path.Contains("unreadable")) throw new InvalidOperationException("The Shell cannot read it.");
		var link = new Link { Path = path };
		if (Link.Written.ContainsKey(path)) { link.Shown = Link.Written[path][0]; link.Arguments = Link.Written[path][1]; }
		return link;
	}
}
'@
Add-Doubles @'
public static class Environment {
	public static string CurrentDirectory = "/";
	public static string GetFolderPath(string name) { if (name != "Startup") throw new System.ArgumentException(name); return Folders.Startup; }
}
public static class Folders { public static string Startup; }
'@
[Fence]::Set($World.Root)
# The two other ways a script here removes something.
function Remove-Item([string]$LiteralPath, [switch]$Force) {
	Microsoft.PowerShell.Management\Remove-Item -LiteralPath ([Fence]::Inside($LiteralPath)) -Force:$Force
}
function New-Object([string]$TypeName, $ArgumentList, [string]$ComObject) {
	if ($ComObject) { Assert-Equal $ComObject 'WScript.Shell' 'the COM object'; return [Shell]::new() }
	if ($null -eq $ArgumentList) { return Microsoft.PowerShell.Utility\New-Object $TypeName }
	return Microsoft.PowerShell.Utility\New-Object $TypeName -ArgumentList $ArgumentList
}

# The script names these types in full, and this runtime has them, for Windows only.
# A name PowerShell is given for a type comes before any type of that name.
$Named = [System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
foreach ($Type in 'FileSystem', 'UIOption', 'RecycleOption', 'UICancelOption') { $Named::Add("Microsoft.VisualBasic.FileIO.$Type", ('Machine' -as [type]).Assembly.GetType("Microsoft.VisualBasic.FileIO.$Type")) }

$Uninstaller = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_uninstall.ps1'
Set-StrictMode -Off
. $Uninstaller -LibraryOnly

<#
.SYNOPSIS
An application in a fresh folder, and the digest the user confirmed.
#>
function New-Application {
	[Machine]::Clear(); [Desk]::Clear(); [Link]::Written.Clear()
	foreach ($Entry in [System.IO.Directory]::GetFileSystemEntries($World.Folder)) { Microsoft.PowerShell.Management\Remove-Item -LiteralPath ([Fence]::Inside($Entry)) -Recurse -Force }
	[Machine]::BinFolder = "$($World.Folder)/bin"
	$World.Application = "$($World.Folder)/app/App.exe"
	Write-Fixture $World.Application 'application'
	$World.Digest = Get-ErgoptiExecutableHash $World.Application
	[void][System.IO.Directory]::CreateDirectory("$($World.Folder)/Startup")
	[Folders]::Startup = "$($World.Folder)/Startup"
	foreach ($Name in 'ready', 'commit') { [Desk]::Create($Name) }
	[Desk]::Ended[41] = [System.Threading.EventWaitHandle]::new($false, 'ManualReset')
}

<#
.SYNOPSIS
The files under a folder, by their path.
#>
function Get-Files([string]$Folder) {
	[string[]]$Files = @([System.IO.Directory]::GetFiles($Folder, '*', 'AllDirectories') | ForEach-Object { $_.Substring($Folder.Length + 1) -creplace '[0-9a-f]{32}', '<token>' })
	[Array]::Sort($Files, [StringComparer]::Ordinal)
	return ,$Files
}
