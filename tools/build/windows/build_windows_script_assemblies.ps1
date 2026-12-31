# tools/build/windows/build_windows_script_assemblies.ps1
<#
==============================================================================
MODULE: Windows Script Assemblies Builder
DESCRIPTION:
Compiles the C# the shipped PowerShell workers once compiled at run time with
Add-Type (apps/ergoptia/src/windows/platform/script_native/script_assemblies, listed by its
assemblies.json) into one assembly each, beside the script that loads it. The
Windows CI jobs run it with the screen vision build, before the AHK suites and
the static bundle; a source run on Windows runs it once after a checkout or a
change to those sources.

FEATURES & RATIONALE:
1. Build time, not run time: a script that compiles C# when it starts is a
	loader technique antivirus engines score (tools/ci/security/windows-exe-av-surface.json
	inline_csharp_compile, tools/ci/security/shipped-av-surface.json).
2. Same compiler as before: the .NET Framework 4 csc.exe Windows PowerShell 5.1
	compiled these sources with, so the language level (C# 5) stays the same.
3. Explicit references: /noconfig and the framework assemblies by path, so the
	compiler's default response file cannot add one the script does not load.
4. Fail fast: a missing compiler or input, a compile error or an absent output
	throws, every stale assembly is removed before the compiles so none survives
	a failure, and each built assembly is loaded in a child Windows PowerShell,
	the scripts' host, to prove its declared type binds.
==============================================================================
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Import-Module (Join-Path $PSScriptRoot "..\..\lib\RepoPaths.psm1")
$RepoRoot = Get-RepoRoot
$SourceDir = Get-RepoPath -Id "ergoptia.windows" -Child "platform\script_native\script_assemblies"
$Manifest = Get-Content -LiteralPath (Join-Path $SourceDir "assemblies.json") -Raw -Encoding UTF8 | ConvertFrom-Json
if ($Manifest.schema -ne 1 -or @($Manifest.assemblies).Count -eq 0) { throw "assemblies.json must declare schema 1 and assemblies." }

$FrameworkDir = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319"
$Compiler = Join-Path $FrameworkDir "csc.exe"
if (-not (Test-Path -LiteralPath $Compiler -PathType Leaf)) { throw "The .NET Framework 4 compiler is missing at $Compiler." }
$PowerShell = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe"

$Builds = foreach ($Entry in $Manifest.assemblies) {
	$Source = Join-Path $SourceDir $Entry.source
	$Output = Join-Path $RepoRoot ((Expand-RepoPath $Entry.output) -replace "/", "\")
	$References = @("mscorlib.dll") + @($Entry.references) | ForEach-Object { Join-Path $FrameworkDir ($_ -replace "/", "\") }
	foreach ($Path in @($Source) + $References) {
		if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "A script assembly build input is missing: $Path." }
	}
	[pscustomobject]@{ Source = $Source; Output = $Output; References = $References; Type = $Entry.type }
}

# Every stale output goes first: a failed compile can then leave none behind.
foreach ($Build in $Builds) {
	if (Test-Path -LiteralPath $Build.Output) { Remove-Item -LiteralPath $Build.Output -Force }
}

foreach ($Build in $Builds) {
	$Arguments = @("/nologo", "/noconfig", "/nostdlib+", "/target:library", "/optimize+", "/langversion:5",
		"/out:$($Build.Output)") + ($Build.References | ForEach-Object { "/reference:$_" }) + @($Build.Source)
	Write-Host "[script-assemblies] Compiling $(Split-Path $Build.Source -Leaf)."
	& $Compiler @Arguments
	if ($LASTEXITCODE -ne 0) { throw "$($Build.Source) failed to compile (exit $LASTEXITCODE)." }
	if (-not (Test-Path -LiteralPath $Build.Output -PathType Leaf)) { throw "The compiler wrote no $($Build.Output)." }
	# Resolve every type in a child Windows PowerShell, the scripts' host, so a
	# reference the framework cannot bind fails here instead of on a user's PC.
	$Check = "`$ErrorActionPreference = 'Stop'; `$a = [Reflection.Assembly]::LoadFrom('$($Build.Output -replace "'", "''")'); " +
		"`$null = `$a.GetTypes(); `$null = `$a.GetType('$($Build.Type)', `$true)"
	& $PowerShell -NoProfile -NonInteractive -Command $Check
	if ($LASTEXITCODE -ne 0) { throw "The built $($Build.Output) does not load (exit $LASTEXITCODE)." }
}
Write-Host "[script-assemblies] Built and loaded $(@($Builds).Count) assemblies."
