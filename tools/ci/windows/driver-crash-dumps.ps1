# tools/ci/windows/driver-crash-dumps.ps1
<#
==============================================================================
MODULE: Driver Crash Dumps
DESCRIPTION:
Asks Windows for a memory dump of any driver that crashes on a hosted runner, then
prints where each one was. A driver that dies at its start leaves no log line: its
exit code alone (0xC000041D, compiled, 2026-12-24) names no cause. A driver that no
longer moves leaves none either: -Running prints where each of its threads stands.

FEATURES & RATIONALE:
1. For a hosted runner only: -Keep writes the machine's registry.
2. The benchmarks run on a neutral configuration, so a stack names nothing personal;
	the dumps themselves stay on the runner.

USAGE:
	driver-crash-dumps.ps1 -Keep AutoHotkey64.exe
	driver-crash-dumps.ps1 -Show
	driver-crash-dumps.ps1 -Running 1234
==============================================================================
#>

[CmdletBinding(DefaultParameterSetName = 'Show')]
param(
	# File name of the program whose crashes are kept.
	[Parameter(Mandatory, ParameterSetName = 'Keep')]
	[string]$Keep,
	[Parameter(ParameterSetName = 'Show')]
	[switch]$Show,
	# Process id of a program that no longer moves; it goes on afterwards.
	[Parameter(Mandatory, ParameterSetName = 'Running')]
	[int]$Running
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$FullDump = 2
$MaxStacks = 6
$MaxFrames = 40
$Debugger = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Debuggers\x64\cdb.exe'
$Symbols = 'srv*C:\symbols*https://msdl.microsoft.com/download/symbols'

if ($Running) {
	if (-not (Test-Path $Debugger)) {
		'No debugger on this machine.'
		return
	}
	"Threads of process $Running"
	& $Debugger -pv -p $Running -y $Symbols -c "~*kn $MaxFrames; q" |
		Select-String -Pattern '^[.# ]+\d+ +Id:|^[0-9a-f]{2} '
	return
}

$Dumps = Join-Path $env:RUNNER_TEMP 'dumps'
New-Item -ItemType Directory -Force $Dumps | Out-Null

if ($Keep) {
	$Key = "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\$Keep"
	New-Item -Force $Key | Out-Null
	Set-ItemProperty $Key DumpFolder $Dumps -Type ExpandString
	Set-ItemProperty $Key DumpType $FullDump -Type DWord
	return
}

$Found = @(Get-ChildItem $Dumps -Filter *.dmp)
"$($Found.Count) crash dump(s)"
$Found | ForEach-Object { "$($_.Name) $($_.LastWriteTime.ToUniversalTime().ToString('HH:mm:ss'))" }
foreach ($Dump in $Found | Select-Object -First $MaxStacks) {
	"Stack of $($Dump.Name)"
	if (-not (Test-Path $Debugger)) {
		'No debugger on this machine.'
		continue
	}
	& $Debugger -z $Dump.FullName -y $Symbols -c ".lastevent; .exr -1; .ecxr; kn $MaxFrames; q" |
		Select-String -Pattern '^Last event|^Exception|^\s+Parameter|^[0-9a-f]{2} |^\S+\+0x'
}
