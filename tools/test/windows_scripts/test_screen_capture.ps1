# tools/test/windows_scripts/test_screen_capture.ps1

# ==============================================================================
# MODULE: The Frames of a Clip
# DESCRIPTION:
# Capture.ps1 run whole over a screen in memory until it is told to stop: which
# region it takes, how long it waits between two frames, and the list that gives
# each frame the time it really lasted.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
using System; using System.Collections.Generic;
public static class Film { public static List<string> Told = new List<string>() ; }
namespace System.Windows.Forms { public class Screen { public static Screen PrimaryScreen { get { return new Screen(); } } public System.Drawing.Rectangle WorkingArea { get { return new System.Drawing.Rectangle(0, 0, 800, 560); } } } }
namespace Filmed {
	using System.Drawing;
	// Only a frame (5 ms) and a wait make this clock go on, so a slow machine changes nothing.
	public class Stopwatch {
		public static long Milliseconds;
		private long started = Milliseconds;
		public static Stopwatch StartNew() { return new Stopwatch(); }
		public long ElapsedMilliseconds { get { return Milliseconds - started; } }
		public System.TimeSpan Elapsed { get { return System.TimeSpan.FromMilliseconds(ElapsedMilliseconds); } }
	}
	public class Bitmap { public string Of; public Bitmap(int width, int height) { Of = width + "x" + height; } public void Save(string path, Imaging.ImageCodecInfo codec, Imaging.EncoderParameters how) { System.IO.File.WriteAllText(path, "frame"); Film.Told.Add("save " + System.IO.Path.GetFileName(path) + " " + Of + " " + codec.MimeType + " " + how.Param.Length + " " + how.Param[0].Of); } }
	public class Graphics { public static Graphics FromImage(Bitmap on) { return new Graphics(); } public void CopyFromScreen(Point from, Point to, Size size) { Stopwatch.Milliseconds += 5; Film.Told.Add("copy " + from.X + "," + from.Y + " " + to.X + "," + to.Y + " " + size.Width + "x" + size.Height); } }
	namespace Imaging {
		public class ImageCodecInfo { public string MimeType; public static ImageCodecInfo[] GetImageEncoders() { return new[] { new ImageCodecInfo { MimeType = "image/png" }, new ImageCodecInfo { MimeType = "image/jpeg" } }; } }
		public class Encoder { public string Name; public static Encoder Quality = new Encoder { Name = "quality" }; }
		public class EncoderParameters { public EncoderParameter[] Param; public EncoderParameters(int count) { Param = new EncoderParameter[count]; } }
		public class EncoderParameter { public string Of; public EncoderParameter(Encoder encoder, long value) { Of = encoder.Name + " " + value; } }
	}
}
'@
# This runtime has a System.Drawing of its own, which only works on Windows. A
# name PowerShell is given for a type comes before any type of that name.
$Named = [System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
foreach ($Type in 'Bitmap', 'Graphics', 'Imaging.ImageCodecInfo', 'Imaging.Encoder', 'Imaging.EncoderParameters', 'Imaging.EncoderParameter') { $Named::Add("System.Drawing.$Type", ("Filmed.$Type" -as [type])) }
$Named::Add('System.Diagnostics.Stopwatch', [Filmed.Stopwatch])
$Capture = Get-RepoPath 'video' 'src', 'windows', 'Capture.ps1'
# The one native call the script declares, answered here instead of by Windows.
function Add-Type([string[]]$AssemblyName, [Parameter(Position = 0)][string]$TypeDefinition) {
	if ($AssemblyName) { $World.Assemblies = $AssemblyName -join ' '; return }
	if ($World.Declared) { return }
	$World.Declared = $true
	Microsoft.PowerShell.Utility\Add-Type -IgnoreWarnings -TypeDefinition ($TypeDefinition -creplace '\[DllImport\("user32\.dll"\)\] public static extern bool (\w+)\(\);', 'public static bool Told; public static bool $1() { return Told = true; }')
}
$World.Declared = $false
function Start-Sleep([int]$Milliseconds) { $World.Waits += $Milliseconds; [Filmed.Stopwatch]::Milliseconds += $Milliseconds; if ($World.Waits.Count -ge $World.Frames) { Write-Fixture "$($World.Folder)/stop" '' } }

<#
.SYNOPSIS
Captures this many frames; gives what it refused with, its list and its account.
#>
function Get-Film([int]$Frames, [hashtable]$Arguments = @{}) {
	[Film]::Told.Clear(); $World.Waits = @(); $World.Frames = $Frames
	[System.IO.File]::Delete("$($World.Folder)/stop")
	if ($Frames -eq 0) { Write-Fixture "$($World.Folder)/stop" '' }
	$Out = "$($World.Folder)/new/out"; $Said = ''
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off
	$Clock = [Filmed.Stopwatch]::StartNew(); $World.Before = [datetime]::Now
	try { $Loose = & $Capture -OutDir $Out -StopFile "$($World.Folder)/stop" @Arguments } catch { $Said = $_.Exception.Message }
	$World.Took = $Clock.Elapsed.TotalMilliseconds; $World.After = [datetime]::Now
	if ($Said) { return @{ said = $Said; files = @(); list = ''; account = @{} } }
	Assert-Equal $Loose $null
	return @{ said = ''; list = [System.IO.File]::ReadAllText("$Out/frames.ffconcat"); account = [System.IO.File]::ReadAllText("$Out/capture.json") | ConvertFrom-Json -AsHashtable; files = @([System.IO.Directory]::GetFiles($Out) | ForEach-Object { [System.IO.Path]::GetFileName($_) } | Sort-Object) }
}

Test-Case 'the working area is filmed until it is told to stop' {
	$Film = Get-Film 3
	Assert-Equal @($Film.said, $Film.files, $World.Assemblies, ('DpiAware' -as [type])::Told) @('', @('00000.jpg', '00001.jpg', '00002.jpg', 'capture.json', 'frames.ffconcat'), 'System.Windows.Forms System.Drawing', $true)
	Assert-Equal @([Film]::Told) @(0..2 | ForEach-Object { 'copy 0,0 0,0 800x560'; "save 0000$_.jpg 800x560 image/jpeg 1 quality 92" })
	Assert-Equal @($Film.account.frames, $Film.account.width, $Film.account.height, ($Film.account.keys | Sort-Object)) @(3, 800, 560, @('fps', 'frames', 'height', 'seconds', 'startedAt', 'width'))
	Assert-Equal ([Math]::Abs($Film.account.fps * $Film.account.seconds - 3) -lt 0.0001) $true
	Assert-Equal @(($Film.account.startedAt -ge $World.Before), ($Film.account.startedAt -le $World.After)) @($true, $true)
}

Test-Case 'each frame lasts as long as it did' {
	$Film = Get-Film 3
	$Lines = $Film.list -split "`n"
	Assert-Equal @($Lines | ForEach-Object { $_ -replace '^duration \d+(?:\.\d{1,6})?$', 'duration' }) @('ffconcat version 1.0', "file '00000.jpg'", 'duration', "file '00001.jpg'", 'duration', "file '00002.jpg'", 'duration', "file '00002.jpg'", '') 'the last one is named twice'
	$Lasts = @($Lines | Where-Object { $_ -match '^duration (.+)$' } | ForEach-Object { [double]::Parse($Matches[1], [System.Globalization.CultureInfo]::InvariantCulture) })
	Assert-Equal @($Lasts | Where-Object { $_ -lt 0 }) @()
	$Sum = ($Lasts | Measure-Object -Sum).Sum
	Assert-Equal @(($Sum -le $Film.account.seconds + 0.00001), ($Sum -ge $Film.account.seconds - $World.Took / 1000), ($Film.account.seconds * 1000 -le $World.Took)) @($true, $true, $true)
}

Test-Case 'the wait before the next frame makes up for the time a frame took' {
	foreach ($Rate in @{}, @{ Fps = 1 }) {
		[void](Get-Film 3 $Rate)
		$Each = 1000 / $(if ($Rate.Count) { 1 } else { 24 })
		Assert-Equal $World.Waits.Count 3
		for ($At = 0; $At -lt 3; $At++) { $Most = ($At + 1) * $Each; Assert-Equal @(($World.Waits[$At] -le [Math]::Ceiling($Most)), ($World.Waits[$At] -ge [Math]::Floor($Most - $World.Took))) @($true, $true) "$($World.Waits[$At]) of $Most" }
	}
}

Test-Case 'a region is filmed when it is asked for' {
	$Film = Get-Film 1 @{ Region = '10,20,30,40' }
	Assert-Equal @([Film]::Told[0], [Film]::Told[1], $Film.account.width, $Film.account.height) @('copy 10,20 0,0 30x40', 'save 00000.jpg 30x40 image/jpeg 1 quality 92', 30, 40)
	foreach ($Region in '10,20,30', '1,2,3,4,5') { Assert-Equal (Get-Film 1 @{ Region = $Region }).said "Region must be x,y,width,height: $Region" }
	Assert-Equal (Get-Film 0).said 'No frame was captured'
}

Complete-Test
