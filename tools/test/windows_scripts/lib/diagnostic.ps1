# tools/test/windows_scripts/lib/diagnostic.ps1

# ==============================================================================
# MODULE: A Diagnostic Session
# DESCRIPTION:
# The window, the other process and the clock ergopti_diagnostics.ps1 asks of
# Windows, held in memory; a session folder as the app prepares it; and a run of
# the script, read back from its archive as the maintainer would.
# ==============================================================================

. (Join-Path $PSScriptRoot 'windows_json.ps1')
$World.Identity = "$($World.Root)/identity.dll"
$World.Native = @'
namespace ErgoptiDiagnosticPrivate { public class Identity { public long VolumeSerialNumber, FileIndexHigh, FileIndexLow; } public static class FileIdentityV1 { public static System.Func<string, long[]> Of; public static Identity Capture(System.IO.FileStream stream) { var at = Of(stream.Name); return new Identity { VolumeSerialNumber = at[0], FileIndexHigh = at[1], FileIndexLow = at[2] }; } } }
'@
Add-Doubles @'
using System; using System.Collections.Generic; using System.Threading.Tasks;
public static class Host {
	public static long Now; public static List<string> Told = new List<string>(), Made = new List<string>(); public static string Fault, Library, Output, Errors, Value, Busy, Taken; public static int Exit, ExitsAfter, Owner, Id, BusyFor, BusyCode, Files; public static bool Password, Retires, Gone, Leaves; public static int[] Patterns; public static DateTime Started; public static Diagnostics.ProcessStartInfo Info; public static Dictionary<string, long[]> Identities = new Dictionary<string, long[]>();
	public static void Clear() { Now = 0; Told.Clear(); Made.Clear(); Fault = ""; Output = "{\"ok\":true,\"pattern_id\":10002}"; Errors = ""; Value = ""; Busy = ""; Taken = ""; BusyFor = 0; Files = 0; BusyCode = 32; Exit = 0; ExitsAfter = 2; Owner = 42; Id = 42; Password = false; Retires = true; Gone = false; Leaves = false; Patterns = new[] { 10014, 10002 }; Started = new DateTime(2030, 1, 1, 0, 0, 0, DateTimeKind.Utc); Info = null; Identities.Clear(); }
	public static void Fail(string at) { if (Fault == at) throw new InvalidOperationException(at); }
	public static long[] Of(string path) { long[] at; if (!Identities.TryGetValue(System.IO.Path.GetFileName(path), out at)) at = new long[] { 1, 2, 3 }; return at; }
}
public static class ErgoptiDiagnosticUiaProxy { public static void Register(object name) { Host.Fail("register"); Host.Told.Add("registered " + name); } }
public class ProxyLibrary { public string GetName() { return "providers"; } }
namespace Reflection { public static class Assembly {
	public static object Load(string name) { Host.Told.Add("load " + name); Host.Fail("load"); if (name.StartsWith("System.Windows.Forms")) Host.Fail("forms"); return null; }
	public static object LoadFrom(string path) { Host.Told.Add("from " + path); if (path.EndsWith("ergopti_diagnostics_file_identity.dll")) { System.Reflection.Assembly.LoadFrom(Host.Library).GetType("ErgoptiDiagnosticPrivate.FileIdentityV1").GetField("Of").SetValue(null, new Func<string, long[]>(Host.Of)); return null; } return new ProxyLibrary(); }
} }
namespace IO { public static class File {
	public static System.IO.FileStream Open(string path, System.IO.FileMode mode, System.IO.FileAccess access, System.IO.FileShare share) {
		var name = System.IO.Path.GetFileName(path); if (name == Host.Busy && access == System.IO.FileAccess.ReadWrite && mode == System.IO.FileMode.Open && Host.BusyFor-- > 0) { Host.Told.Add("busy"); throw new Held(Host.BusyCode); }
		return new Tracked(path, mode, access, share);
	}
	public static void Move(string from, string to) { Host.Made.Add(System.IO.Path.GetFileName(to)); if (System.IO.Path.GetFileName(to) == Host.Taken) System.IO.File.WriteAllText(to, "foreign"); System.IO.File.Move(from, to); }
} /// A file that says how many like it are open.
public class Tracked : System.IO.FileStream { bool gone; public Tracked(string path, System.IO.FileMode mode, System.IO.FileAccess access, System.IO.FileShare share) : base(path, mode, access, share) { Host.Files++; } protected override void Dispose(bool disposing) { if (disposing && !gone) { gone = true; Host.Files--; } base.Dispose(disposing); } }
public class Held : System.IO.IOException { public Held(int code) : base("held", unchecked((int)0x80070000) | code) { } } }
namespace Runtime.InteropServices { public static class RuntimeEnvironment { public static string GetRuntimeDirectory() { return "/net"; } } }
namespace Diagnostics {
	public class Stopwatch { long from = Host.Now; public static Stopwatch StartNew() { return new Stopwatch(); } public long ElapsedMilliseconds { get { return Host.Now - from; } } }
	public class ProcessStartInfo { public string FileName, Arguments; public bool UseShellExecute = true, CreateNoWindow, RedirectStandardOutput, RedirectStandardError; }
	public class Text { public string Of; public Task<string> ReadToEndAsync() { return Task.FromResult(Of); } }
	public class Process {
		public string Name; public int Id = 9; public IntPtr Handle { get { Host.Told.Add(Name + " held"); return new IntPtr(5); } } public int Looks; bool killed;
		public Text StandardOutput { get { return new Text { Of = Host.Output }; } } public Text StandardError { get { return new Text { Of = Host.Errors }; } } public int ExitCode { get { return Host.Exit; } }
		public bool HasExited { get { if (Name == "child") return killed && Host.Retires || Looks++ >= Host.ExitsAfter; Looks++; return Host.Gone || Host.Leaves && Looks > 1; } }
		public DateTime StartTime { get { return Name == "me" ? new DateTime(2030, 1, 2, 0, 0, 0, DateTimeKind.Utc) : Host.Started.ToLocalTime(); } }
		public static Process Start(ProcessStartInfo info) { Host.Info = info; Host.Fail("start"); return new Process { Name = "child" }; }
		public static Process GetCurrentProcess() { return new Process { Name = "me" }; }
		public static Process GetProcessById(int id) { if (id != Host.Id) throw new ArgumentException("no process"); return new Process { Name = "host" }; }
		public void Kill() { Host.Told.Add(Name + " killed"); killed = true; Host.Fail("kill"); }
		public bool WaitForExit(int limit) { Host.Told.Add(Name + " waited " + limit); return Host.Retires; }
		public void Dispose() { Host.Told.Add(Name + " let go"); }
	}
}
namespace Drawing {
	public class Size { public int W, H; public Size(int w, int h) { W = w; H = h; } }
	public class Rectangle { public string Of; public Rectangle(int x, int y, int w, int h) { Of = x + "," + y + "," + w + "," + h; } }
	public class Bitmap : IDisposable { public string Of; public Bitmap(int w, int h) { Of = w + "x" + h; } public void Save(System.IO.Stream to, string format) { Host.Fail("save"); var bytes = System.Text.Encoding.ASCII.GetBytes(format + " " + Of); to.Write(bytes, 0, bytes.Length); } public void Dispose() { Host.Told.Add("picture let go"); } }
	public class Graphics : IDisposable { public float DpiX { get { return 144; } } public void Dispose() { Host.Told.Add("graphics let go"); } }
	namespace Imaging { public static class ImageFormat { public static string Png = "png", Jpeg = "jpeg"; } }
}
namespace Windows.Forms {
	public enum DockStyle { None, Fill } public static class Application { public static void DoEvents() { Host.Told.Add("events"); } }
	public class TextBox { public bool Multiline, ReadOnly; public DockStyle Dock; public string Text; public IntPtr Handle { get { return new IntPtr(77); } } }
	public class Controls { public void Add(TextBox box) { Host.Told.Add("box " + box.Multiline + " " + box.ReadOnly + " " + box.Dock + " " + box.Text); } }
	public class Form : IDisposable { public string Text; public Drawing.Size Size; public Controls Controls = new Controls(); public int Width { get { return Size.W; } } public int Height { get { return Size.H; } }
		public void Show() { Host.Told.Add("window " + Text); Host.Fail("show"); } public void DrawToBitmap(Drawing.Bitmap on, Drawing.Rectangle at) { Host.Told.Add("drawn " + on.Of + " " + at.Of); on.Of += "!"; } public Drawing.Graphics CreateGraphics() { return new Drawing.Graphics(); } public void Dispose() { Host.Told.Add("window let go"); } }
}
namespace Windows.Automation {
	public class AutomationPattern { public int Id; } public class Known { public int ProcessId; public bool IsPassword; public string Value; }
	public class ValuePattern { public static AutomationPattern Pattern = new AutomationPattern { Id = 10002 }; public Known Current { get { return new Known { Value = Host.Value }; } } }
	public class Range { public string GetText(int most) { Host.Told.Add("text of " + most); return Host.Value + "\r\n"; } }
	public class TextPattern { public static AutomationPattern Pattern = new AutomationPattern { Id = 10014 }; public Range DocumentRange = new Range(); }
	public class AutomationElement {
		public static AutomationElement FromHandle(IntPtr window) { Host.Told.Add("element " + window); return new AutomationElement(); } public Known Current { get { return new Known { ProcessId = Host.Owner, IsPassword = Host.Password }; } }
		public AutomationPattern[] GetSupportedPatterns() { return Array.ConvertAll(Host.Patterns, id => new AutomationPattern { Id = id }); }
		public object GetCurrentPattern(AutomationPattern pattern) { return pattern.Id == 10002 ? new ValuePattern() : (object)new TextPattern(); }
	}
}
'@
$Collector = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_diagnostics.ps1'
$SharedContract = Get-Content (Get-RepoPath 'ergoptia.shared' 'diagnostics', 'data', 'collection.json') -Raw
Add-Type -TypeDefinition $World.Native -OutputAssembly $World.Identity
$env:SystemRoot = '/windows'
$HostStarted = [System.DateTime]::new(2030, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc).ToFileTimeUtc()

function Start-Sleep([int]$Milliseconds) {
	[Host]::Now += $Milliseconds
	$World.Naps++
	if ($World.Naps -gt 3000) { throw 'The collector never ends.' }
	if ($World.Meanwhile) { & $World.Meanwhile $Milliseconds }
}
# The type of a file's identity comes with its assembly, on the first file written.
function Remove-Item([string]$LiteralPath) {
	if ([System.IO.Path]::GetFileName($LiteralPath) -ceq $World.Stuck) { throw 'It is in use.' }
	Microsoft.PowerShell.Management\Remove-Item -LiteralPath $LiteralPath
}

<#
.SYNOPSIS
Prepares a session folder as the app does, with what a case changes of its request and of its contract.
#>
function New-Session([hashtable]$Change = @{}, [hashtable]$Contract = @{}, [string]$Id = ('ergopti-diagnostic-' + ('0a' * 16))) {
	[Host]::Clear()
	[Host]::Library = $World.Identity
	$World.Naps = 0; $World.Meanwhile = $null; $World.Stuck = $null; $World.Id = $Id
	$World.Session = "$($World.Folder)/$([System.Guid]::NewGuid().ToString('N'))/$Id"
	$World.Archive = "$($World.Session).zip"
	$Rules = $SharedContract | Microsoft.PowerShell.Utility\ConvertFrom-Json -AsHashtable
	foreach ($Key in $Contract.Keys) { $Rules[$Key] = $Contract[$Key] }
	$World.Rules = $Rules
	$Parts = "$($World.Session)-parts"
	Write-Fixture "$Parts/contract.json" ($Rules | ConvertTo-Json -Depth 6)
	foreach ($Name in $Rules.component_ids) { Write-Fixture "$Parts/$Name" "the $Name" }
	$World.Hash = { param($Path) (Get-FileHash -LiteralPath $Path).Hash }
	Write-Fixture "$Parts/native_manifest" (@{ schema_version = 1; dll_sha256 = (& $World.Hash "$Parts/native_owner"); source_fingerprint_sha256 = 'AB' * 32 } | ConvertTo-Json)
	$World.Parts = $Parts
	$World.Request = [ordered]@{ schema_version = 1; contract_path = "$Parts/contract.json"; redaction_verified = $true; compiled = 1; evidence_origin = 'resident_driver'; version = '1.2.3'; source_sha = 'abcdef0'; architecture = 'x64'; runtime = '2.0.19'
		components = @($Rules.component_ids | ForEach-Object { @{ id = $_; path = "$Parts/$_" } }) }
	foreach ($Key in $Change.Keys) { $World.Request[$Key] = $Change[$Key] }
	Write-Fixture "$($World.Session)/request.json" ($World.Request | ConvertTo-Json -Depth 8)
	Write-Fixture "$($World.Session)/physical.json" (@{ session_id = $Id; physical_text = 'PASS'; physical_display = 'FAIL' } | ConvertTo-Json)
}

<#
.SYNOPSIS
Runs the script over the prepared session; gives its status, what it printed, its files and its archive.
#>
function Start-Collector([switch]$UiaChild) {
	$Said = ''; $Out = $null
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	try { $Out = & $Collector -SessionDirectory $World.Session -UiaChild:$UiaChild } catch { $Said = $_.Exception.Message }
	$Run = @{ code = $global:LASTEXITCODE; said = $Said; out = $Out; files = @{}; zip = [ordered]@{}; rows = [ordered]@{}; phase = $null }
	if ([System.IO.Directory]::Exists($World.Session)) { foreach ($File in [System.IO.Directory]::GetFiles($World.Session)) { $Run.files[[System.IO.Path]::GetFileName($File)] = [System.IO.File]::ReadAllText($File) } }
	if ([System.IO.File]::Exists($World.Archive)) {
		$Zip = [System.IO.Compression.ZipFile]::OpenRead($World.Archive)
		try { foreach ($Entry in $Zip.Entries) { $Reader = [System.IO.StreamReader]::new($Entry.Open()); $Run.zip[$Entry.FullName] = $Reader.ReadToEnd(); $Reader.Dispose() } } finally { $Zip.Dispose() }
	}
	if ($Run.files.ContainsKey('progress.json') -and $Run.files['progress.json'].StartsWith('{')) {
		$Run.progress = Read-Json $Run.files['progress.json']
		foreach ($Row in $Run.progress.results) { $Run.rows[$Row.id] = $Row }
	}
	return $Run
}

<#
.SYNOPSIS
A JSON text as dictionaries.
#>
function Read-Json([string]$Text) { return $Text -creplace '"(\d{4}-\d\d-\d\dT[^"]*)"', '"at $1"' | Microsoft.PowerShell.Utility\ConvertFrom-Json -AsHashtable }

<#
.SYNOPSIS
What a run says of some checks: status, kind of proof and reason.
#>
function Get-Says($Run, [string[]]$Ids) { return @($Ids | ForEach-Object { $Row = $Run.rows[$_]; if ($Row) { "$($Row.status) $($Row.evidence_class) $($Row.reason)" } else { 'absent' } }) }
