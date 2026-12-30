# tools/test/windows_scripts/lib/ollama_runtime.ps1

# ==============================================================================
# MODULE: The Processes and the Port Around Ollama
# DESCRIPTION:
# The clock, the job, the child programs, the port and the first answer of a
# server for ollama-runtime-launch.ps1 and ollama-model-pull.ps1. Dot-sourced
# after world.ps1, windows_disk.ps1 and ollama_files.ps1.
# ==============================================================================

Add-Doubles @'
using System;
using System.Collections.Generic;
public static class Scene {
	public static ulong Now;
	/// How many programs the job holds, answer after answer; -1 when Windows cannot say.
	public static Queue<int> Members = new Queue<int>();
	public static List<string> Told = new List<string>();
	public static Func<Diagnostics.ProcessStartInfo, Diagnostics.Process> Starts;
	public static Dictionary<int, Diagnostics.Process> Running = new Dictionary<int, Diagnostics.Process>();
	public static int Status;
	public static string Refusal;
	public static List<Diagnostics.Process> Open = new List<Diagnostics.Process>();
	public static void Clear() { Now = 1000; Members.Clear(); Told.Clear(); Starts = null; Running.Clear(); Status = 200; Refusal = null; Open.Clear(); }
}
namespace Diagnostics {
	public class ProcessStartInfo {
		public string FileName, Arguments;
		public bool UseShellExecute = true, CreateNoWindow, RedirectStandardOutput;
		public System.Collections.Specialized.StringDictionary EnvironmentVariables = new System.Collections.Specialized.StringDictionary();
		public ProcessStartInfo(string file) : this(file, "") { }
		public ProcessStartInfo(string file, string arguments) { FileName = file; Arguments = arguments; EnvironmentVariables["ERGOPTI_PROXY_OVERRIDE"] = "direct"; EnvironmentVariables["KEPT"] = "yes"; }
	}
	public class Module { public string FileName; }
	public class Reader { public string Text; public System.Threading.Tasks.Task<string> ReadToEndAsync() { return System.Threading.Tasks.Task.FromResult(Text); } }
	public class Process {
		public int Id, ExitCode, Lives = int.MaxValue;
		public IntPtr Handle { get { Scene.Told.Add("handle " + Id); return new IntPtr(Id); } }
		public Module MainModule = new Module();
		public Reader StandardOutput = new Reader();
		/// Whether it ends by itself within the time given to it.
		public bool Ends = true;
		public bool HasExited { get { return Lives-- <= 0; } }
		public bool WaitForExit(int limit) { Scene.Told.Add("wait " + Id + " " + limit); return Ends; }
		public void WaitForExit() { Scene.Told.Add("wait " + Id); if (!Ends) throw new InvalidOperationException("It never ends."); }
		public void Kill() { Scene.Told.Add("kill " + Id); Ends = true; }
		public void Dispose() { Scene.Told.Add("dispose " + Id); Scene.Open.Remove(this); }
		public static Process Start(ProcessStartInfo start) {
			Scene.Told.Add("start " + start.FileName + " " + start.Arguments);
			var made = Scene.Starts(start);
			Scene.Open.Add(made);
			return made;
		}
		public static Process GetProcessById(int id) {
			if (!Scene.Running.ContainsKey(id)) throw new ArgumentException("No process " + id + ".");
			Scene.Open.Add(Scene.Running[id]);
			return Scene.Running[id];
		}
	}
}
namespace Net {
	public class HttpWebResponse : IDisposable { public int StatusCode = Scene.Status; public void Dispose() { Scene.Told.Add("answered"); } }
	public class HttpWebRequest {
		string url;
		public object Proxy = "the proxy of Windows";
		public int Timeout, ReadWriteTimeout;
		public static HttpWebRequest Create(string address) { return new HttpWebRequest { url = address }; }
		public HttpWebResponse GetResponse() {
			Scene.Told.Add("get " + url + " " + Timeout + " " + ReadWriteTimeout + (Proxy == null ? "" : " by a proxy"));
			if (!string.IsNullOrEmpty(Scene.Refusal)) throw new InvalidOperationException(Scene.Refusal);
			return new HttpWebResponse();
		}
	}
}
namespace Ergopti.Ollama {
	public static class RuntimeObservation {
		public static ulong GetTickCount64() { return Scene.Now; }
		public static long CreationTime(IntPtr process) { return 1000 + process.ToInt64(); }
		public static uint ActiveProcesses() {
			int count = Scene.Members.Count > 1 ? Scene.Members.Dequeue() : Scene.Members.Count == 1 ? Scene.Members.Peek() : 1;
			if (count < 0) throw new InvalidOperationException("No job.");
			return (uint)count;
		}
	}
}
'@

function Get-NetTCPConnection([string]$State, $ErrorAction) {
	Assert-Equal @($State, [string]$ErrorAction) @('Listen', 'Stop') 'how the ports are asked for'
	if ($World.PortRefusal) { throw $World.PortRefusal }
	$World.Glances++
	return & $World.Port
}
function Get-CimInstance([string]$ClassName, [string]$Filter, $ErrorAction) {
	if ($Filter -cnotmatch '^ProcessId = (\d+)$' -or $ClassName -cne 'Win32_Process') { throw "Windows has no $ClassName where $Filter." }
	return [pscustomobject]@{ ParentProcessId = $World.Parents[[int]$Matches[1]] }
}
function Start-Sleep([int]$Milliseconds) { $World.Slept += "$Milliseconds "; if ($World.Slept.Length -gt 4000) { throw 'It waits for ever.' } }
<#
.SYNOPSIS
Reads JSON as Windows PowerShell 5.1 does, for which a small number is an [int].
#>
function ConvertFrom-Json {
	param([Parameter(ValueFromPipeline = $true)]$InputObject)
	process { return ConvertTo-ShortNumbers (Microsoft.PowerShell.Utility\ConvertFrom-Json $InputObject) }
}
function ConvertTo-ShortNumbers($Value) {
	if ($Value -is [long] -and $Value -ge [int]::MinValue -and $Value -le [int]::MaxValue) { return [int]$Value }
	if ($Value -is [Management.Automation.PSCustomObject]) { foreach ($Property in $Value.PSObject.Properties) { $Property.Value = ConvertTo-ShortNumbers $Property.Value } }
	elseif ($Value -is [array]) { return ,@($Value | ForEach-Object { ConvertTo-ShortNumbers $_ }) }
	return $Value
}
$Launcher = Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama-runtime-launch.ps1'

<#
.SYNOPSIS
A program of the scene.
#>
function New-Program([int]$Id, [string]$File = '') {
	$Made = ('Diagnostics.Process' -as [type])::new()
	$Made.Id = $Id
	$Made.MainModule.FileName = $File
	[Scene]::Running[$Id] = $Made
	return $Made
}

<#
.SYNOPSIS
Copies a shipped script to the disk of the test; gives its digest.
#>
function Copy-Script([string]$Name) {
	Write-WindowsFile "C:\app\$Name" ([System.IO.File]::ReadAllText((Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', $Name)))
	return Get-FileDigest "C:\app\$Name"
}
function Get-FileDigest([string]$Path) { return Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At($Path))) }

<#
.SYNOPSIS
An empty scene over an empty disk.
#>
function New-Scene {
	New-Disk
	[Scene]::Clear()
	$World.Port = { }; $World.PortRefusal = $null; $World.Glances = 0; $World.Slept = ''; $World.Parents = @{}
}
$Listen = { param($Id, $Address = '127.0.0.1', $Port = 11434) [pscustomobject]@{ LocalAddress = $Address; LocalPort = $Port; OwningProcess = $Id } }
