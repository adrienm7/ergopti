# tools/test/windows_scripts/test_crash_fallback.ps1

# ==============================================================================
# MODULE: The Report of a Crash, Without Its Details
# DESCRIPTION:
# ergopti_crash_fallback_worker.ps1 run whole over a crash in memory: a report is
# left whole or not at all, and says when the first writer took too long.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/crash.ps1')
$Script = 'ergopti_crash_fallback_worker'
$World.NoFolder = 'no crash reports folder'
Test-CrashWriter $Script @{ MaxPayloadBytes = 1000 } ''
Test-CrashWriter $Script @{ MaxPayloadBytes = 1000; DeadlineExpired = $true } ",`n  `"enrichment_errors`": [`"primary worker deadline exceeded`"]"

Test-Case 'a length out of range is refused before anything is read' {
	$World.Reports = "$($World.Folder)/r"
	$Text = @{ timestamp = $World.At; _transport_reports_dir = $World.Reports } | ConvertTo-Json
	foreach ($Length in 0, -1, 1001) { Set-Crash $Text; [Crash]::Length = $Length; Assert-Unwritten (Write-Crash $Script @{ MaxPayloadBytes = 1000 }) 'invalid payload length' }
	Set-Crash $Text
	Assert-Equal (Write-Crash $Script @{ MaxPayloadBytes = [Crash]::Length }).files.Count 1 'exactly the most allowed'
	Set-Crash '1'; $World.Reports = "$($World.Folder)/none"
	Assert-Unwritten (Write-Crash $Script @{ MaxPayloadBytes = 1 }) 'no crash reports folder'
}

Complete-Test
