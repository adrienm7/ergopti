# tools/test/windows_scripts/lib/world.ps1

# ==============================================================================
# MODULE: A Windows for the Shipped PowerShell Scripts
# DESCRIPTION:
# Dot-sourced by the tests of this folder: what they assert with, a private
# folder, and the doubles of what only Windows has. The scripts under test are
# run from their own files, unchanged.
#
# FEATURES & RATIONALE:
# 1. A script names a .NET type without « System. »: PowerShell then looks for
#    that literal name first, so a type compiled under it stands in for one that
#    only works on Windows. A function does the same for a cmdlet.
# 2. The first failed assertion ends the test with status 1: the mutation lane
#    runs these files thousands of times.
# 3. Not on a real Windows: a call a double missed would change the machine. The runner
#    says which few tests may, those of rules that ask Windows for nothing.
# ==============================================================================

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ([System.Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT -and $env:ERGOPTI_SCRIPT_TEST_ASKS_NOTHING -cne '1') {
	throw 'These doubles stand for a Windows: on a real one a missed call would change it.'
}

# The proxy of this host is no part of a test.
foreach ($Name in 'http_proxy', 'https_proxy', 'all_proxy', 'no_proxy') {
	foreach ($Case in $Name, $Name.ToUpperInvariant()) { [System.Environment]::SetEnvironmentVariable($Case, $null) }
}
Import-Module (Join-Path $PSScriptRoot '../../../lib/RepoPaths.psm1')
$World = @{ Root = Join-Path ([System.IO.Path]::GetTempPath()) ('ergopti-scripts-' + [Guid]::NewGuid().ToString('N')); Case = '' }
[void][System.IO.Directory]::CreateDirectory($World.Root)

<#
.SYNOPSIS
Loads the C# of some doubles. Compiling it costs more than most tests: where the
run names a folder for it, each source is compiled once for all of them.
#>
function Add-Doubles([string]$Source) {
	$Folder = $env:ERGOPTI_COMPILED_DOUBLES
	if (-not $Folder) { Add-Type -IgnoreWarnings -TypeDefinition $Source; return }
	$Bytes = [System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Source))
	$File = "$Folder/$([BitConverter]::ToString($Bytes).Replace('-', '')).dll"
	if (-not [System.IO.File]::Exists($File)) {
		# Whole or not at all, though another test compiles the same one meanwhile. A
		# process has the number of another one when each has processes of its own.
		$Made = "$File.$([Guid]::NewGuid().ToString('N'))"
		Add-Type -IgnoreWarnings -TypeDefinition $Source -OutputAssembly $Made
		[System.IO.File]::Move($Made, $File, $true)
	}
	Add-Type -Path $File
}

<#
.SYNOPSIS
Runs one case in a fresh folder; a failure names it and ends the test.
#>
function Test-Case([string]$Name, [scriptblock]$Body) {
	$World.Case = $Name
	$World.Folder = Join-Path $World.Root ([Guid]::NewGuid().ToString('N'))
	[void][System.IO.Directory]::CreateDirectory($World.Folder)
	try { & $Body }
	catch {
		[System.Console]::Error.WriteLine("FAILED: ${Name}: $($_.Exception.Message)`n$($_.ScriptStackTrace)")
		[System.IO.Directory]::Delete($World.Root, $true)
		exit 1
	}
}

<#
.SYNOPSIS
Ends a test whose cases all passed.
#>
function Complete-Test {
	[System.IO.Directory]::Delete($World.Root, $true)
	if ($World.Case -eq '') { throw 'The test ran no case.' }
	[System.Console]::Out.WriteLine('PASS')
	exit 0
}

<#
.SYNOPSIS
A value as text that tells apart its type, its case and each element.
#>
function Format-Value($Value) {
	if ($null -eq $Value) { return 'null' }
	if ($Value -is [string]) { return "'$Value'" }
	if ($Value -is [Collections.IDictionary]) {
		# A plain hashtable has no order of its own.
		$Keys = if ($Value -is [hashtable]) { $Value.Keys | Sort-Object -CaseSensitive } else { $Value.Keys }
		return '{' + (@($Keys | ForEach-Object { "${_}: " + (Format-Value $Value[$_]) }) -join ', ') + '}'
	}
	if ($Value -is [Collections.IEnumerable]) { return '[' + (@($Value | ForEach-Object { Format-Value $_ }) -join ', ') + ']' }
	return [Convert]::ToString($Value, [Globalization.CultureInfo]::InvariantCulture)
}

<#
.SYNOPSIS
Requires two values to be the same, type, case and order included.
#>
function Assert-Equal($Actual, $Expected, [string]$What = 'value') {
	$Is = Format-Value $Actual
	$Wanted = Format-Value $Expected
	# « -cne » passes over the letters a culture ignores, such as a mark before a text.
	if (-not [string]::Equals($Is, $Wanted, [System.StringComparison]::Ordinal)) { throw "$What is $Is instead of $Wanted" }
}

<#
.SYNOPSIS
Requires a block to refuse with exactly this message.
#>
function Assert-Refused([scriptblock]$Body, [string]$Message) {
	$Said = $null
	try { [void](& $Body) } catch { $Said = $_.Exception.Message }
	Assert-Equal $Said $Message 'the refusal'
}

<#
.SYNOPSIS
Writes a file, with its folders.
#>
function Write-Fixture([string]$Path, [string]$Text) {
	[void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($Path))
	[System.IO.File]::WriteAllText($Path, $Text)
}
