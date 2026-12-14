# tools/test/install-ci-ergopti-altgr-layout.ps1
<#
==============================================================================
MODULE: CI Ergopti AltGr Layout Installation (layout matrix)
DESCRIPTION:
Builds the repository's AltGr-based Ergopti keyboard layout DLL (codegen from
the registry .keylayout, tools/build/build_windows_keyboard_layout.ps1) and
installs it on an ephemeral GitHub Actions runner through the installer the
release package starts, then records its KLID in ERGOPTI_TEST_ERGOPTI_ALTGR_KLID
for the layout matrix (class ergopti_altgr of
_shared/tests/fixtures/layout_matrix/os_layout_classes.json). The layout is
never added to the session's languages: the matrix activates it only on its
own receiving window.
==============================================================================
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
if ($env:GITHUB_ACTIONS -cne "true" -or -not $env:RUNNER_TEMP -or -not $env:GITHUB_ENV) {
	throw "The Ergopti layout install writes System32 and HKLM: it only runs on an ephemeral GitHub Actions runner."
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$SpecPath = Join-Path $RepoRoot "static\ergopti_plus\_shared\layouts\data\windows_system_layout.json"
$VendorDirectory = Join-Path $RepoRoot "static\ergopti_plus\windows\vendor\keyboard_layout"
$ResultPath = Join-Path $env:RUNNER_TEMP "ergopti-altgr-layout-install.json"

& (Join-Path $RepoRoot "tools\build\build_windows_keyboard_layout.ps1")
if (-not $?) { throw "The Ergopti layout DLL build failed." }

Remove-Item -LiteralPath $ResultPath -Force -ErrorAction Ignore
& (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe") -NoProfile -ExecutionPolicy Bypass `
	-File (Join-Path $VendorDirectory "install_keyboard_layout.ps1") `
	-Action install -SpecPath $SpecPath -SourceDirectory $VendorDirectory -ResultPath $ResultPath
$code = $LASTEXITCODE
if (-not (Test-Path -LiteralPath $ResultPath)) { throw "The installer wrote no outcome (exit $code)." }
$outcome = Get-Content -Raw -LiteralPath $ResultPath | ConvertFrom-Json
if ($code -ne 0) { throw "The installer failed: $($outcome.message)" }
$klid = [string]$outcome.klid
if ($klid -notmatch '^[0-9A-Fa-f]{8}$') { throw "The installer answered no KLID: '$klid'." }
[IO.File]::AppendAllText($env:GITHUB_ENV, "ERGOPTI_TEST_ERGOPTI_ALTGR_KLID=$klid`n", [Text.UTF8Encoding]::new($false))
Write-Host "[layout-matrix] Ergopti AltGr layout installed as $klid."
