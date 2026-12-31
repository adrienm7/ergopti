# tools/test/windows_scripts/test_screen_capture_clock.ps1

# ==============================================================================
# MODULE: The Time of a Frame
# DESCRIPTION:
# Capture.ps1 over a clock the test holds: the exact wait before each frame, the
# exact time each one lasted, and a folder Windows only writes a refusal for.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
namespace System.Windows.Forms { public class Screen { public static Screen PrimaryScreen { get { return new Screen(); } } public System.Drawing.Rectangle WorkingArea { get { return new System.Drawing.Rectangle(0, 0, 8, 6); } } } }
public static class DpiAware { public static bool SetProcessDPIAware() { return true; } }
namespace Timed {
	public class Clock { public static double Now; double from = Now; public static Clock StartNew() { return new Clock(); } public long ElapsedMilliseconds { get { return (long)(Now - from); } } public System.TimeSpan Elapsed { get { return System.TimeSpan.FromMilliseconds(Now - from); } } }
	public class Bitmap { public Bitmap(int width, int height) { } public void Save(string path, Codec codec, Parameters how) { System.IO.File.WriteAllText(path, "frame"); Clock.Now += Graphics.Takes; } }
	public class Graphics { public static double Takes; public static Graphics FromImage(Bitmap on) { return new Graphics(); } public void CopyFromScreen(System.Drawing.Point from, System.Drawing.Point to, System.Drawing.Size size) { } }
	public class Codec { public string MimeType = "image/jpeg"; public static Codec[] GetImageEncoders() { return new[] { new Codec() }; } }
	public class Encoder { public static Encoder Quality = new Encoder(); } public class Parameters { public Parameter[] Param; public Parameters(int count) { Param = new Parameter[count]; } } public class Parameter { public Parameter(Encoder encoder, long value) { } }
}
'@
# A name PowerShell is given for a type comes before any type of that name.
$Named = [System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
foreach ($Row in @('Diagnostics.Stopwatch', 'Clock'), @('Drawing.Bitmap', 'Bitmap'), @('Drawing.Graphics', 'Graphics'), @('Drawing.Imaging.ImageCodecInfo', 'Codec'), @('Drawing.Imaging.Encoder', 'Encoder'), @('Drawing.Imaging.EncoderParameters', 'Parameters'), @('Drawing.Imaging.EncoderParameter', 'Parameter')) { $Named::Add("System.$($Row[0])", ("Timed.$($Row[1])" -as [type])) }
$Clock = 'Timed.Clock' -as [type]; $Graphics = 'Timed.Graphics' -as [type]
$Capture = Get-RepoPath 'video' 'src', 'windows', 'Capture.ps1'
function Add-Type { }
function Start-Sleep([int]$Milliseconds) { $World.Waits += $Milliseconds; $Clock::Now += $Milliseconds; Stop-Film }
function New-Item([string]$ItemType, [switch]$Force, [Parameter(Position = 0)][string]$Path) { if ($World.Refuses) { Write-Error 'No folder there.'; return }; Microsoft.PowerShell.Management\New-Item -ItemType $ItemType -Force:$Force -Path $Path }
function Test-Path([string]$Path) { Stop-Film; return [System.IO.File]::Exists($Path) }
function Stop-Film { if ($Clock::Now -ge $World.Until) { Write-Fixture "$($World.Folder)/stop" '' } }

<#
.SYNOPSIS
Films until this time, each frame taking so long to grab; gives the waits, the list and the account.
#>
function Get-Film([double]$Takes, [double]$Until, [int]$Fps) {
	$World.Waits = @(); $World.Until = $Until; $Clock::Now = 0; $Graphics::Takes = $Takes
	[System.IO.File]::Delete("$($World.Folder)/stop")
	& $Capture -OutDir "$($World.Folder)/out" -StopFile "$($World.Folder)/stop" -Fps $Fps
	return @{ waits = $World.Waits; list = [System.IO.File]::ReadAllText("$($World.Folder)/out/frames.ffconcat"); account = [System.IO.File]::ReadAllText("$($World.Folder)/out/capture.json") }
}

Test-Case 'a quick frame waits for its turn' {
	$World.Refuses = $false
	$Film = Get-Film 30 300 10
	Assert-Equal $Film.waits @(70, 70, 70)
	Assert-Equal $Film.list "ffconcat version 1.0`nfile '00000.jpg'`nduration 0.1`nfile '00001.jpg'`nduration 0.1`nfile '00002.jpg'`nduration 0.1`nfile '00002.jpg'`n"
	Assert-Equal (Get-Film 30 900 1).waits @(970) 'one frame a second'
	Assert-Equal ($Film.account -cmatch '"startedAt": "\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d+[+Z-]') $true 'the start is told to the instant'
}

Test-Case 'a slow frame is followed at once, and lasts what it took' {
	$Film = Get-Film 100 250 10
	Assert-Equal @($Film.waits, $Film.list.Contains("'00000.jpg'`nduration 0.1`n")) @(@(), $true) 'just in time'
	$Film = Get-Film 130 250 10
	Assert-Equal @($Film.waits, $Film.list) @(@(), "ffconcat version 1.0`nfile '00000.jpg'`nduration 0.13`nfile '00001.jpg'`nduration 0.13`nfile '00001.jpg'`n") 'late'
	Assert-Equal (Get-Film 99 150 10).waits @(1, 1) 'a thousandth early is waited for too'
}

Test-Case 'a folder Windows only writes a refusal for ends the capture' {
	$World.Refuses = $true
	Assert-Refused { Get-Film 30 100 10 } 'No folder there.'
}

Complete-Test
