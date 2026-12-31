# tools/test/windows_scripts/lib/vision.ps1

# ==============================================================================
# MODULE: A Screen to Look At
# DESCRIPTION:
# The capture, the image search and the text recognition of a Windows in memory,
# and a session of ergopti_screen_vision_worker.ps1 over its private folder.
# The assemblies Windows has under a strong name answer with one of this runtime
# that has the same key: only the types matter, and they are the doubles.
# ==============================================================================

Add-Doubles @'
using System; using System.Collections.Generic; using System.IO; using System.Reflection; using System.Threading.Tasks;
public static class See {
	public static List<string> Told = new List<string>(); public static string Missing, Fault, Lines; public static bool Engine, NoFrame; public static int Side; public static Dictionary<string, double[]> Seen = new Dictionary<string, double[]>();
	public static void Clear() { Told.Clear(); Missing = ""; Fault = ""; Lines = "Hello,1.4,2.6,30.5,9.6 there,40,2,20,9|Bye,1,20,10,9"; Engine = true; NoFrame = false; Side = 10; Seen.Clear(); }
	public static void Fail(string at) { if (Fault == at) throw new Exception(at); }
	static bool set;
	public static void Assemblies() {
		if (set) return; set = true;
		AppDomain.CurrentDomain.AssemblyResolve += (sender, asked) => {
			var name = new AssemblyName(asked.Name); Told.Add("assembly " + name.Name);
			if (name.Name == Missing) return null;
			if (asked.Name.StartsWith("Windows.")) return typeof(See).Assembly;
			if (asked.Name.EndsWith("31bf3856ad364e35")) return typeof(System.Management.Automation.PSObject).Assembly;
			if (asked.Name.EndsWith("b77a5c561934e089")) return Assembly.Load("System, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089");
			return null;
		};
	}
}
namespace Ergopti.ScreenVision {
	public class Frame { public int X, Y, Width, Height; }
	public class Gray { public string Path; public int Width, Height; }
	public class Hit { public int X = 1, Y = 2, Width = 3, Height = 4; public double Score, Scale = 1.5; }
	public class Picture : IDisposable { public Frame Of; public void Dispose() { See.Told.Add("released"); } }
	public class Source { public int PixelWidth = 7, PixelHeight = 8; }
	public class MatchOptions { public double Threshold, CoarseMargin, CaptureScale = -1, DisplayScale = -1; public double[] Scales, DisplayScales; public int CoarseMinPx, CoarseCandidates; }
	public static class Capture {
		public static bool DeclareDpiAware() { See.Told.Add("dpi"); return true; }
		public static Frame WindowFrame(long window) { See.Told.Add("window " + window); return See.NoFrame ? null : new Frame { X = 10, Y = 20, Width = 30, Height = 40 }; }
		public static Picture Screen(Frame frame) { See.Told.Add("screen " + frame.X + "," + frame.Y + "," + frame.Width + "," + frame.Height); return new Picture { Of = frame }; }
		public static double DisplayScaleAt(int x, int y) { See.Told.Add("scale at " + x + "," + y); return 1.25; }
		public static Gray LoadGray(string path) { See.Told.Add("gray " + path); if (path.StartsWith("broken")) throw new Exception("unreadable"); return new Gray { Path = path, Width = 5, Height = 6 }; }
		public static Gray ToGray(Picture picture) { return new Gray { Path = "screen", Width = picture.Of.Width, Height = picture.Of.Height }; }
		public static void WriteBitmapPng(Picture picture, string path) { See.Fail("png"); File.WriteAllText(path, "png"); See.Told.Add("png " + System.IO.Path.GetFileName(path)); }
		public static Source Decode(string path) { if (path.StartsWith("text")) throw new Exception("no image"); return new Source(); }
		public static void WritePng(Source source, string path) { See.Fail("import"); See.Told.Add("import " + path); }
	}
	public static class Matcher {
		public static bool IsUniform(Gray gray) { return gray.Path.Contains("plain"); }
		public static Hit Find(Gray gray, Gray template, MatchOptions options, ref bool uniform) {
			See.Told.Add("find " + template.Path + " in " + gray.Path + " " + options.Threshold + " " + string.Join("/", options.Scales) + " " + string.Join("/", options.DisplayScales) + " " + options.CoarseMinPx + " " + options.CoarseMargin + " " + options.CoarseCandidates + " " + options.CaptureScale + " " + options.DisplayScale);
			uniform = IsUniform(template); return uniform || template.Path.Contains("absent") ? null : new Hit { Score = options.Threshold };
		}
	}
}
namespace Windows.Foundation { public class Rect { public double X, Y, Width, Height; } public interface IAsyncAction { } public interface IAsyncOperation<T> { T Get(); } public class Later<T> : IAsyncOperation<T> { public Func<T> Make; public T Get() { return Make(); } } }
namespace System {
	using global::Windows.Foundation;
	public static class WindowsRuntimeSystemExtensions {
		public static Task AsTask(IAsyncAction action) { throw new Exception("not this one"); }
		public static Task<T> AsTask<T>(IAsyncOperation<T> operation, int more) { throw new Exception("not this one"); }
		public static Task<T> AsyncTask<T>(IAsyncOperation<T> operation) { throw new Exception("not this one"); }
		public static Task<T> AsTask<T>(IAsyncOperation<T> operation) { return Task.Run(() => { System.Threading.Thread.Sleep(5); return operation.Get(); }); }
	}
}
namespace Windows.Globalization { public class Language { public string Tag; public Language(string tag) { if (tag == "") throw new Exception("no language"); Tag = tag; } } }
namespace Windows.Storage {
	using Windows.Foundation;
	public enum FileAccessMode { Read, ReadWrite }
	public class StorageFile { public string Path; public static IAsyncOperation<StorageFile> GetFileFromPathAsync(string path) { return new Later<StorageFile> { Make = () => { See.Told.Add("read " + System.IO.Path.GetFileName(path)); return new StorageFile { Path = path }; } }; } public IAsyncOperation<Streams.IRandomAccessStream> OpenAsync(FileAccessMode mode) { return new Later<Streams.IRandomAccessStream> { Make = () => { See.Told.Add("open " + mode); return new Streams.Opened(); } }; } }
	namespace Streams { public interface IRandomAccessStream : IDisposable { } public class Opened : IRandomAccessStream { public void Dispose() { See.Told.Add("stream closed"); } } }
}
namespace Windows.Graphics.Imaging {
	using Windows.Foundation;
	public class SoftwareBitmap { public int PixelWidth, PixelHeight; }
	public class BitmapDecoder { public static IAsyncOperation<BitmapDecoder> CreateAsync(Windows.Storage.Streams.IRandomAccessStream stream) { return new Later<BitmapDecoder> { Make = () => { See.Fail("decode"); return new BitmapDecoder(); } }; } public IAsyncOperation<SoftwareBitmap> GetSoftwareBitmapAsync() { return new Later<SoftwareBitmap> { Make = () => new SoftwareBitmap { PixelWidth = See.Side / 1000, PixelHeight = See.Side % 1000 } }; } }
}
namespace Windows.Media.Ocr {
	using Windows.Foundation; using Windows.Globalization;
	public class OcrWord { public string Text; public Rect BoundingRect; } public class OcrLine { public List<OcrWord> Words = new List<OcrWord>(); } public class OcrResult { public List<OcrLine> Lines = new List<OcrLine>(); }
	public class OcrEngine {
		public string Of; public static uint MaxImageDimension { get { return 100; } }
		public static OcrEngine TryCreateFromUserProfileLanguages() { See.Fail("engine"); return See.Engine ? new OcrEngine { Of = "user" } : null; }
		public static bool IsLanguageSupported(Language language) { return language.Tag.StartsWith("fr") || language.Tag.StartsWith("en"); }
		public static OcrEngine TryCreateFromLanguage(Language language) { return new OcrEngine { Of = language.Tag }; }
		public IAsyncOperation<OcrResult> RecognizeAsync(Windows.Graphics.Imaging.SoftwareBitmap bitmap) {
			See.Told.Add("text by " + Of); var result = new OcrResult();
			foreach (var line in See.Lines.Split(new[] { '|' }, StringSplitOptions.RemoveEmptyEntries)) { var made = new OcrLine(); foreach (var word in line.Split(' ')) { var part = word.Split(','); Func<int, double> at = i => double.Parse(part[i], System.Globalization.CultureInfo.InvariantCulture); made.Words.Add(new OcrWord { Text = part[0], BoundingRect = new Rect { X = at(1), Y = at(2), Width = at(3), Height = at(4) } }); } result.Lines.Add(made); }
			return new Later<OcrResult> { Make = () => { See.Fail("text"); return result; } };
		}
	}
}
'@
[See]::Assemblies()
$Worker = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_screen_vision_worker.ps1'
$World.NoLibrary = $false
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_screen_vision.dll' -and -not $World.NoLibrary) { return [System.Management.Automation.PSObject].Assembly.Location }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}
function Get-Process([int]$Id) { if ($Id -ne 77) { throw "No process $Id." }; $World.Looked++; if ($World.Looked -le $World.Lives) { return 'the parent' } }
# An answer is there whole or not at all: it takes its name once it is written.
function Move-Item([string]$LiteralPath, [string]$Destination, [switch]$Force) {
	$World.Early = $World.Early -or [System.IO.File]::Exists($Destination)
	Microsoft.PowerShell.Management\Move-Item @PSBoundParameters
}
function Start-Sleep([int]$Milliseconds) {
	Assert-Equal $Milliseconds 25
	$World.Naps++
	if ($World.Naps -gt 9) { throw 'The worker never ends.' }
	& $World.Meanwhile
}

<#
.SYNOPSIS
Runs a whole session over these requests, by name; gives its answers, by file.
#>
function Start-Session([Collections.IDictionary]$Requests = @{}, [int]$Lives = 1, [scriptblock]$Meanwhile = { }) {
	$World.Queue = "$($World.Folder)/$([System.Guid]::NewGuid().ToString('N'))"
	[void][System.IO.Directory]::CreateDirectory($World.Queue)
	foreach ($Name in $Requests.Keys) { Write-Fixture "$($World.Queue)/$Name" $(if ($Requests[$Name] -is [string]) { $Requests[$Name] } else { $Requests[$Name] | ConvertTo-Json -Depth 6 }) }
	$World.Looked = 0; $World.Early = $false; $World.Lives = $Lives; $World.Naps = 0; $World.Meanwhile = $Meanwhile
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	$Loose = & $Worker -QueueDir $World.Queue -ParentPid 77 -PollMs 25
	Assert-Equal @($Loose, $World.Naps) @($null, [Math]::Min($Lives, $World.Naps))
	$World.Status = $LASTEXITCODE
	Assert-Equal $World.Early $false 'an answer that is seen before it is whole'
	$Files = @{}
	foreach ($File in [System.IO.Directory]::GetFiles($World.Queue)) { $Files[[System.IO.Path]::GetFileName($File)] = [System.IO.File]::ReadAllText($File) }
	return $Files
}

<#
.SYNOPSIS
Sends one request; gives its answer. Nothing else may be left but what the worker says at its start.
#>
function Ask-Worker($Request) {
	$Files = Start-Session @{ 'one.req.json' = $Request }
	Assert-Equal @($Files.Keys | Sort-Object) @('one.res.json', 'ready.json') 'the files that stay'
	$World.Answer = $Files['one.res.json']
	Assert-Equal ([System.IO.File]::ReadAllBytes("$($World.Queue)/one.res.json")[0]) ([byte]123) 'the first byte of an answer'
	return $World.Answer | ConvertFrom-Json -AsHashtable
}
