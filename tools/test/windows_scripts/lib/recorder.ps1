# tools/test/windows_scripts/lib/recorder.ps1

# ==============================================================================
# MODULE: A Machine to Film
# DESCRIPTION:
# Notepad, the keyboard, the clock and the processes the video scripts drive on
# a Windows machine, held in memory. Every path of the video app or of the
# repository the scripts write to is taken into the test's own folder.
# ==============================================================================

Add-Doubles @'
using System; using System.Collections.Generic; using System.Linq;
public class Shown { public string Name, Kind; public int Owner, From; public bool Inside; }
public static class Stage { public static List<string> Told = new List<string>(); public static List<Shown> Elements = new List<Shown>(); public static int Looks; public static Action Discarded; }
namespace ErgoptiDemo { public static class Keys {
	static IntPtr target; public static IntPtr Target { get { return target; } set { target = value; Stage.Told.Add("target " + value); } }
	public static bool ShowWindow(IntPtr window, int how) { Stage.Told.Add("show " + window + " " + how); return true; } public static bool SetForegroundWindow(IntPtr window) { Stage.Told.Add("front " + window); return true; }
	public static void Type(string text, int delay, int seed) { Stage.Told.Add("type " + text + " " + delay + " " + seed); } public static void Key(ushort key, params ushort[] with) { Stage.Told.Add("key " + key + (with.Length > 0 ? " with " + string.Join("+", with) : "")); } public static void AcceptPrediction() { Stage.Told.Add("accept"); }
} }
namespace System.Windows.Automation {
	public enum TreeScope { Children, Descendants } public static class ControlType { public static string MenuItem = "menu"; }
	public class PropertyCondition { public string Property, Value; public PropertyCondition(string property, string value) { Property = property; Value = value; } }
	public static class ExpandCollapsePattern { public static string Pattern = "expand"; } public static class InvokePattern { public static string Pattern = "invoke"; }
	public class Acts { public string Of, By; void Do(string what) { if (what != By) throw new InvalidOperationException(what); Stage.Told.Add(what + " " + Of); if (Of.StartsWith("Ne pas") || Of.StartsWith("Don't")) Stage.Discarded(); } public void Expand() { Do("expand"); } public void Invoke() { Do("invoke"); } }
	public class Facts { public string Name; public int ProcessId; }
	public class AutomationElement {
		public static string ControlTypeProperty = "kind", NameProperty = "name"; public static AutomationElement RootElement { get { return new AutomationElement(); } } public static AutomationElement FromHandle(IntPtr window) { return new AutomationElement { Window = window.ToInt32() }; }
		public int Window; public Shown Of; public Facts Current { get { return new Facts { Name = Of.Name, ProcessId = Of.Owner }; } }
		public AutomationElement[] FindAll(TreeScope scope, PropertyCondition condition) {
			if (scope != TreeScope.Descendants) throw new Exception("too close"); Stage.Looks++;
			return Stage.Elements.Where(e => e.From <= Stage.Looks && (Window == 0 || e.Inside) && (condition.Property == "kind" ? e.Kind : e.Name) == condition.Value).Select(e => new AutomationElement { Of = e }).ToArray();
		}
		public Acts GetCurrentPattern(string pattern) { return new Acts { Of = Of.Name, By = pattern }; }
	}
}
'@
$Recorder = Get-RepoPath 'video' 'src', 'windows'
$World.Repo = Get-RepoRoot
$World.Copy = "$($World.Root)/repo"
$World.Temporary = "$($World.Root)/tmp"
[void][System.IO.Directory]::CreateDirectory($World.Temporary)
$env:TMPDIR = $World.Temporary
$env:LOCALAPPDATA = "$($World.Root)/local"
# A shared file a case replaces, by the end of its path.
$World.Swapped = @{}
$World.Written = Get-RepoRel 'video' 'catalog'
. (Join-Path $PSScriptRoot 'product.ps1')

# What the scripts read of the repository is read there; what they write goes to a copy.
function Join-Path([string]$Path, [string]$ChildPath) {
	$Whole = Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
	foreach ($Ending in $World.Swapped.Keys) { if ($Whole.EndsWith($Ending)) { return $World.Swapped[$Ending] } }
	$Inside = "$($World.Repo)/$($World.Written)"
	if ($Whole.StartsWith($Inside, [System.StringComparison]::Ordinal)) { return $Whole.Replace($World.Repo, $World.Copy) }
	return $Whole
}
function Get-Date([string]$Format) { if ($Format) { return $World.Now.ToString($Format, [System.Globalization.CultureInfo]::InvariantCulture) }; return $World.Now }
function Start-Sleep([int]$Milliseconds) {
	$World.Now = $World.Now.AddMilliseconds($Milliseconds); $World.Naps += "$Milliseconds "
	if ($World.Naps.Length -gt 5000) { throw 'The recorder never ends.' }
	if ($World.Meanwhile) { & $World.Meanwhile $Milliseconds }
}
function Add-Type([string[]]$AssemblyName) { [Stage]::Told.Add("assembly $AssemblyName") }
# Windows ends the lines of a JSON text its own way.
function ConvertTo-Json {
	param([Parameter(ValueFromPipeline)]$InputObject, [int]$Depth = 2, [switch]$Compress)
	process { return ($InputObject | Microsoft.PowerShell.Utility\ConvertTo-Json -Depth $Depth -Compress:$Compress) -replace "`r?`n", "`r`n" }
}
function Write-Host([string]$Text) { $World.Lines.Add($Text) }
function Get-Process([string]$Name) { if ($Name -ne 'notepad') { throw "No $Name." }; $World.Asked++; if ($World.Asked -ge $World.OpensAt) { return $World.Windows } }
function Start-Process([Parameter(Position = 0)][string]$Name, [string]$WindowStyle, [switch]$PassThru, [string[]]$ArgumentList) {
	if ($Name -eq 'notepad') { [Stage]::Told.Add('notepad'); $World.Windows = @($World.Hidden, $World.Notepad) + $World.Others; $World.Asked = 0; return }
	$World.Capture = $ArgumentList
	[Stage]::Told.Add("start $Name $WindowStyle $PassThru")
	$Frames = $ArgumentList[6]; $World.Frames = $Frames
	$Process = [pscustomobject]@{ ExitCode = $World.CaptureCode; Stop = $ArgumentList[8]; Frames = $Frames }
	$Process | Add-Member ScriptMethod WaitForExit { if (-not [System.IO.File]::Exists($this.Stop)) { throw 'The capture is waited for before it is told to stop.' }; [Stage]::Told.Add('captured'); Write-Fixture "$($this.Frames)/capture.json" ($World.Info | ConvertTo-Json) }
	return $Process
}
function node {
	$Said = @($args)
	if ($Said[0] -match 'prettier') { $World.Formatted = $Said -join ' '; $global:LASTEXITCODE = $World.FormatCode; return }
	$World.Encoded = @((Get-Location).Path) + $Said; [Stage]::Told.Add('encoded'); $global:LASTEXITCODE = $World.EncodeCode
}

<#
.SYNOPSIS
Sets the stage: Notepad with its menus, these scenarios, these clips.
#>
function Set-Stage([object[]]$Scenarios, [object[]]$Clips = @()) {
	[Stage]::Told.Clear(); [Stage]::Elements.Clear(); [Stage]::Looks = 0
	$World.Now = [datetime]'2030-01-02T03:04:05'; $World.Naps = ''; $World.Meanwhile = $null; $World.Lines = [System.Collections.Generic.List[string]]::new()
	$World.Windows = $null; $World.Asked = 0; $World.OpensAt = 1; $World.CaptureCode = 0; $World.EncodeCode = 0; $World.FormatCode = 0; $World.Formatted = $null; $World.Encoded = $null; $World.Capture = $null
	$World.Info = @{ frames = 48; fps = 23.96; seconds = 4.504; width = 1280; height = 720 }
	$World.Hidden = [pscustomobject]@{ MainWindowHandle = [IntPtr]0; Id = 30; HasExited = $false }
	$World.Notepad = [pscustomobject]@{ MainWindowHandle = [IntPtr]5; Id = 31; HasExited = $false; Ends = $true }
	$World.Notepad | Add-Member ScriptMethod WaitForExit { param($Limit) [Stage]::Told.Add("ended $Limit"); $World.Windows = $null; return $this.Ends }
	$World.Others = @()
	[Stage]::Discarded = { $World.Notepad.HasExited = $true }
	foreach ($Row in @('Edition', 'menu', 31, 1, $true), @('Fichier', 'menu', 31, 1, $true), @('Fermer l''onglet', 'menu', 99, 1, $false), @('Fermer l''onglet', 'menu', 31, 3, $false), @('Ne pas enregistrer', 'button', 31, 4, $true)) { [Stage]::Elements.Add([Shown]@{ Name = $Row[0]; Kind = $Row[1]; Owner = $Row[2]; From = $Row[3]; Inside = $Row[4] }) }
	$Catalog = "$($World.Copy)/$($World.Written)"
	Write-Fixture "$Catalog/platforms/windows/scenarios.json" (@{ region = @(1, 2, 1280, 720); scenarios = $Scenarios } | ConvertTo-Json -Depth 6)
	$World.Clips = "$Catalog/common/real/clips.json"
	Write-Fixture $World.Clips ([ordered]@{ system = 'Windows 11'; aspect = 1; clips = $Clips } | ConvertTo-Json -Depth 6)
}

<#
.SYNOPSIS
Records; gives what it refused with and the clips it wrote.
#>
function Start-Recorder([string[]]$Only = @()) {
	$Said = ''
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off
	try { $Loose = & "$Recorder/record-screen.ps1" -Only $Only } catch { $Said = $_.Exception.Message }
	if (-not $Said) { Assert-Equal $Loose $null 'what is printed' }
	return @{ said = $Said; told = @([Stage]::Told); text = [System.IO.File]::ReadAllText($World.Clips); clips = [System.IO.File]::ReadAllText($World.Clips) | ConvertFrom-Json -AsHashtable }
}
