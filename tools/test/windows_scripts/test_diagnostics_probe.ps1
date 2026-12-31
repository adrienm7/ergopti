# tools/test/windows_scripts/test_diagnostics_probe.ps1

# ==============================================================================
# MODULE: The Window Read From Outside
# DESCRIPTION:
# ergopti_diagnostics.ps1 as the other process it starts: it reads the text of the
# one window it was told of, of the one process that owns it, and nothing else.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
$Text = 'Ergopti 247 abc XYZ 123'

<#
.SYNOPSIS
Reads the window; gives the status and what the process says.
#>
function Read-Window([scriptblock]$Before = { }) {
	New-Session
	[Host]::Value = $Text
	Write-Fixture "$($World.Session)/uia-target.json" (@{ hwnd = 77; owner_pid = 42; created_filetime = $HostStarted } | ConvertTo-Json)
	& $Before
	$Run = Start-Collector -UiaChild
	Assert-Equal @($Run.said, $Run.zip.Count, $Run.files.Count) @('', 0, $(if ([System.IO.File]::Exists("$($World.Session)/uia-target.json")) { 3 } else { 2 })) 'it writes nothing'
	return @{ code = $Run.code; said = Read-Json $Run.out }
}
$Refused = { param($Stage, $Type = 'System.Management.Automation.RuntimeException', $Code = -2146233087) @{ code = 1; said = @{ ok = $false; reason = 'uia_probe_refused'; stage = $Stage; error_code = $Code; exception_type = $Type } } }

Test-Case 'the text of the window is read by the way it offers' {
	Assert-Equal (Read-Window) @{ code = 0; said = @{ ok = $true; owner_pid = 42; pattern_id = 10002; value_matches_fixture = $true } }
	Assert-Equal @([Host]::Told) @('load System.Windows.Forms, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089', 'from /net/WPF/UIAutomationClient.dll', 'from /net/WPF/UIAutomationTypes.dll', 'from /net/WPF/UIAutomationClientsideProviders.dll', "from $([System.IO.Path]::GetDirectoryName($Collector))/ergopti_diagnostics_uia_proxy.dll", 'registered providers', 'element 77')
	Assert-Equal (Read-Window { [Host]::Patterns = 7, 10014 }) @{ code = 0; said = @{ ok = $true; owner_pid = 42; pattern_id = 10014; value_matches_fixture = $true } }
	Assert-Equal ([Host]::Told.Contains("text of $($Text.Length + 2)")) $true
}

Test-Case 'another text is no success' {
	foreach ($Other in 'x', $Text.ToLowerInvariant(), '') { foreach ($Pattern in 10002, 10014) { $World.Pattern = $Pattern; $World.Other = $Other; Assert-Equal (Read-Window { [Host]::Value = $World.Other; [Host]::Patterns = @($World.Pattern) }) @{ code = 1; said = @{ ok = $false; owner_pid = 42; pattern_id = $Pattern; value_matches_fixture = $false } } } }
	Assert-Equal (Read-Window { [Host]::Leaves = $true }).code 1 'nor one read from a process that ended'
}

Test-Case 'only the window of the process that asked is read' {
	Assert-Equal (Read-Window { [Host]::Gone = $true }) (& $Refused 'owner_binding')
	Assert-Equal (Read-Window { [Host]::Started = [Host]::Started.AddMilliseconds(1) }) (& $Refused 'owner_binding')
	Assert-Equal (Read-Window { [Host]::Id = 43 }) (& $Refused 'owner_binding' 'System.Management.Automation.MethodInvocationException')
	Assert-Equal (Read-Window { [Host]::Owner = 43 }) (& $Refused 'receiver_binding')
	Assert-Equal (Read-Window { [Host]::Password = $true }) (& $Refused 'receiver_binding') 'and never a password'
	Assert-Equal @((Read-Window { [Host]::Patterns = @(7) }).said.stage, (Read-Window { [Host]::Fault = 'load' }).said.stage) @('text_pattern', 'assemblies')
	Assert-Equal (Read-Window { [System.IO.File]::Delete("$($World.Session)/uia-target.json") }).said.stage 'target_receipt'
}

Test-Case 'a provider Windows does not take is told as such' {
	Assert-Equal (Read-Window { [Host]::Fault = 'register' }).said.stage 'proxy_registration'
}

Complete-Test
