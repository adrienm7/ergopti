# tools/test/windows_scripts/lib/layout_installer.ps1

# ==============================================================================
# MODULE: The Machine the Layout Installer Runs On
# DESCRIPTION:
# System folders, package, account and native call of install_keyboard_layout.ps1,
# and how the tests start it. Dot-sourced after world.ps1 and registry.ps1.
# ==============================================================================

$Layouts = 'HKLM:\SYSTEM\CurrentControlSet\Control\Keyboard Layouts'
$Architecture = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
$Installer = Get-RepoPath 'ergoptia.windows' 'vendor', 'keyboard_layout', 'install_keyboard_layout.ps1'

# The tests steer the doubles through [Machine]: a file names the type it finds when
# it is parsed, and this one is parsed before the doubles exist.
Add-Type -TypeDefinition @'
using System.Collections.Generic;
public static class Machine {
	public static bool System64, Process64, Administrator, Schedules;
	public static string Root;
	public static List<string> Roles = new List<string>(), Deletions = new List<string>();
}
public static class Environment {
	public static bool Is64BitOperatingSystem { get { return Machine.System64; } }
	public static bool Is64BitProcess { get { return Machine.Process64; } }
}
namespace Security.Principal {
	public class WindowsIdentity { public static WindowsIdentity GetCurrent() { return new WindowsIdentity(); } }
	public class WindowsPrincipal {
		public WindowsPrincipal(WindowsIdentity identity) { if (identity == null) throw new System.ArgumentNullException(); }
		public bool IsInRole(System.Security.Principal.WindowsBuiltInRole role) {
			Machine.Roles.Add((int)role + " of the current user");
			return Machine.Administrator;
		}
	}
}
namespace Runtime.InteropServices {
	public static class Marshal { public static int GetLastWin32Error() { return 87; } }
}
namespace ErgoptiLayout {
	public static class Native {
		public static bool MoveFileEx(string existing, System.IntPtr replacement, int flags) {
			if (!System.IO.File.Exists(existing)) throw new System.IO.FileNotFoundException(existing);
			var name = System.Text.RegularExpressions.Regex.Replace(existing.Substring(Machine.Root.Length + 1), "[0-9a-f]{32}\\.old$", "<aside>");
			Machine.Deletions.Add(name + (replacement == System.IntPtr.Zero ? " null " : " other ") + flags);
			return Machine.Schedules;
		}
	}
}
'@

# What the script declares is compiled under another name, to be read and never called.
$World.Declared = $null
function Add-Type([string]$Namespace, [string]$Name, [string]$MemberDefinition) {
	Assert-Equal "$Namespace.$Name" 'ErgoptiLayout.Native' 'the declared type'
	if ($null -eq $World.Declared) {
		$World.Declared = Microsoft.PowerShell.Utility\Add-Type -Namespace Declared -Name Native -MemberDefinition $MemberDefinition -PassThru
	}
}

<#
.SYNOPSIS
A machine with its package beside it, an administrator, and nothing installed.
#>
function New-Machine([string]$Processor = 'AMD64') {
	$Registry.Clear()
	Set-RegistryKey $Architecture @{ PROCESSOR_ARCHITECTURE = $Processor }
	$env:SystemRoot = Join-Path $World.Folder 'Windows'
	foreach ($Folder in 'System32', 'SysWOW64') { [void][IO.Directory]::CreateDirectory((Join-Path $env:SystemRoot $Folder)) }
	foreach ($Build in 'amd64', 'arm64', 'wow64', 'x86') { Write-Fixture (Join-Path $World.Folder "$Build/kbdergop.dll") "$Build build" }
	[Machine]::System64 = $true
	[Machine]::Process64 = $true
	[Machine]::Administrator = $true
	[Machine]::Roles.Clear()
	[Machine]::Schedules = $true
	[Machine]::Root = $env:SystemRoot
	[Machine]::Deletions.Clear()
}

<#
.SYNOPSIS
Runs the installer, over the shipped description of the layout unless told otherwise.
#>
function Invoke-Installer([string]$Action, [string]$Spec = (Get-RepoPath 'ergoptia.shared' 'layouts', 'data', 'windows_system_layout.json')) {
	$Outcome = Join-Path $World.Folder 'outcome.json'
	# The preference install.cmd leaves the installer.
	$ErrorActionPreference = 'Continue'
	Set-StrictMode -Off
	$Printed = & $Installer -Action $Action -SpecPath $Spec `
		-SourceDirectory $World.Folder -ResultPath $Outcome
	Assert-Equal $Printed $null 'what the installer prints'
	$Code = $LASTEXITCODE
	# A byte order mark would reach the package's reader as a character.
	Assert-Equal ([IO.File]::ReadAllBytes($Outcome)[0]) ([byte][char]'{') 'the first byte of the outcome'
	return @{ code = $Code; text = [IO.File]::ReadAllText($Outcome) }
}

<#
.SYNOPSIS
Requires an exit status and the exact text of the outcome.
#>
function Assert-Outcome($Result, [int]$Code, [string]$Text) {
	Assert-Equal $Result.text $Text 'the outcome'
	Assert-Equal $Result.code $Code 'the exit status'
}

<#
.SYNOPSIS
Every file of the system folders with its content, the random part of a name left out.
#>
function Get-Tree {
	$Files = [IO.Directory]::GetFiles($env:SystemRoot, '*', 'AllDirectories') | ForEach-Object {
		($_.Substring($env:SystemRoot.Length + 1) -replace '[0-9a-f]{32}\.old$', '<aside>') + '=' + [IO.File]::ReadAllText($_)
	}
	return ,@($Files | Sort-Object -CaseSensitive)
}
