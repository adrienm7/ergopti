# tools/test/windows_scripts/test_crash_failures.ps1

# ==============================================================================
# MODULE: A Crash That Cannot Be Reported Whole
# DESCRIPTION:
# The two crash writers where Windows only writes its refusal, where the crash in
# memory cannot be read, and over a value nested deeper than a report shows. Run
# as the app starts them: nobody around them catches what they do not.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/crash.ps1')
$Writers = [ordered]@{ ergopti_crash_worker = @{}; ergopti_crash_fallback_worker = @{ MaxPayloadBytes = 100000 } }
function Get-CimInstance([string]$ClassName) {
	if ($World.Memory -and $ClassName -eq 'Win32_OperatingSystem') { return @{ BuildNumber = 1; TotalVisibleMemorySize = $World.Memory; FreePhysicalMemory = $World.Memory } }
	Write-Error "no $ClassName"
}
$World.Memory = $null

<#
.SYNOPSIS
Starts a writer on its own; gives what ended it, what it wrote beside, and its receipt.
#>
function Start-Alone([string]$Script) {
	$Shell = [powershell]::Create()
	try {
		[void]$Shell.AddCommand((Get-RepoPath 'ergoptia.windows' 'vendor', "$Script.ps1")).AddParameter('MappingName', 'map').AddParameters($Writers[$Script])
		$Ended = ''
		try { [void]$Shell.Invoke() } catch { $Ended = $_.Exception.GetBaseException().Message }
		return @{ ended = $Ended; beside = $Shell.Streams.Error.Count; receipts = [Crash]::Out.Count }
	} finally { $Shell.Dispose() }
}

Test-Case 'what WMI refuses is said in the report, not left empty' {
	$World.Reports = "$($World.Folder)/reports"
	Set-Crash ([ordered]@{ timestamp = $World.At; _transport_reports_dir = $World.Reports; git_hash = 'abc' })
	$Report = (Write-Crash 'ergopti_crash_worker').files[0] | Microsoft.PowerShell.Utility\ConvertFrom-Json -AsHashtable
	Assert-Equal @($Report.enrichment_errors, $Report.ContainsKey('os_build')) @(@('os: no Win32_OperatingSystem', 'cpu: no Win32_Processor'), $false)
}

Test-Case 'the memory of the machine is told to the hundredth of a gigabyte' {
	# Just above 32.005 GB: a unit a hair larger would round it down.
	$World.Memory = 33559676; $World.Reports = "$($World.Folder)/reports"
	Set-Crash ([ordered]@{ timestamp = $World.At; _transport_reports_dir = $World.Reports; git_hash = 'abc' })
	$Report = (Write-Crash 'ergopti_crash_worker').files[0] | Microsoft.PowerShell.Utility\ConvertFrom-Json -AsHashtable
	$World.Memory = $null
	Assert-Equal @($Report.ram_total_gb, $Report.ram_free_gb) @('32.01', '32.01')
}

Test-Case 'the first failure ends the writer, and is the one it says' {
	foreach ($Script in $Writers.Keys) {
		Set-Crash '{"timestamp": '
		$Run = Start-Alone $Script
		Assert-Equal @(($Run.ended -match 'deserializing'), $Run.beside, $Run.receipts) @($true, 0, 0) "$Script, a text cut short: $($Run.ended)"
		Write-Fixture "$($World.Folder)/taken" 'a file'
		Set-Crash ([ordered]@{ timestamp = $World.At; _transport_reports_dir = "$($World.Folder)/taken"; git_hash = 'abc' })
		$Run = Start-Alone $Script
		Assert-Equal @($Run.ended.Contains("$($World.Folder)/taken"), $Run.beside, $Run.receipts) @($true, 0, 0) "$Script, a folder that cannot be made: $($Run.ended)"
	}
}

Test-Case 'a value is shown eight levels deep' {
	foreach ($Script in $Writers.Keys) {
		$World.Reports = "$($World.Folder)/$Script"
		# Written by hand: ConvertTo-Json would cut it before the writer does.
		Set-Crash ('{"timestamp":"' + $World.At + '","git_hash":"abc","_transport_reports_dir":"' + $World.Reports + '","deep":' + ('{"a":' * 10) + '1' + ('}' * 10) + '}')
		$Text = (Write-Crash $Script $Writers[$Script] 3>$null).files[0]
		Assert-Equal @($Text.Contains('"deep": ' + ('{"a":' * 9) + '"'), $Text.Contains('{"a":' * 10)) @($true, $false) "$Script $Text"
	}
}

Complete-Test
