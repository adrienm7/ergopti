# tools/test/windows_scripts/test_crash_worker.ps1

# ==============================================================================
# MODULE: The Report of a Crash
# DESCRIPTION:
# ergopti_crash_worker.ps1 run whole over a crash in memory: what it adds about
# the machine, and that nothing it fails to learn keeps the report from the user.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/crash.ps1')
$Script = 'ergopti_crash_worker'
$World.NoFolder = 'Crash-report transport has no destination directory'
$World.Processors = @(@{ Name = 'Core A'; NumberOfLogicalProcessors = 8 }, @{ Name = 'Core B'; NumberOfLogicalProcessors = 4 })
$World.System = @{ BuildNumber = 26100; TotalVisibleMemorySize = 16650000; FreePhysicalMemory = 5250000 }
function Get-CimInstance([string]$ClassName) {
	if ($ClassName -eq 'Win32_OperatingSystem') { if ($World.System) { return $World.System }; throw 'no WMI' }
	if ($ClassName -ne 'Win32_Processor') { throw "No $ClassName." }
	return $World.Processors
}
function git { $World.Git = $args -join ' '; $global:LASTEXITCODE = $World.GitStatus; return $World.Hash }
function Start-Sleep([int]$Milliseconds) { $World.Slept = $Milliseconds }
$World.GitStatus = 0; $World.Hash = " 1a2b `n"; $World.Git = $null; $World.Slept = $null
[System.Globalization.CultureInfo]::CurrentCulture = [System.Globalization.CultureInfo]'en-GB'
$Known = ",`n  `"os_version`": `"Windows 11`",`n  `"os_arch`": `"64 bits`",`n  `"locale`": `"en-GB`",`n  `"os_build`": `"26100`",`n  `"ram_total_gb`": `"15.88`",`n  `"ram_free_gb`": `"5.01`",`n  `"cpu_name`": `"Core A`",`n  `"cpu_cores`": `"12`",`n  `"enrichment_errors`": []"
Test-CrashWriter $Script @{} $Known

<#
.SYNOPSIS
Reports a crash with these fields; gives the fields of the report.
#>
function Get-Report([hashtable]$Fields = @{}, [hashtable]$Arguments = @{}, [scriptblock]$Before = { }) {
	$World.Reports = "$($World.Folder)/$([System.Guid]::NewGuid().ToString('N'))"
	$Crash = [ordered]@{ timestamp = $World.At; _transport_script_dir = '/s'; _transport_reports_dir = $World.Reports; git_hash = 'abc' }
	foreach ($Key in $Fields.Keys) { $Crash[$Key] = $Fields[$Key] }
	Set-Crash $Crash
	& $Before
	$Run = Write-Crash $Script $Arguments
	Assert-Equal @($Run.said, $Run.files.Count) @('', 1)
	return $Run.files[0] | Microsoft.PowerShell.Utility\ConvertFrom-Json -AsHashtable
}

Test-Case 'a build that names its commit is believed; a checkout is asked' {
	Assert-Equal @((Get-Report).git_hash, $World.Git) @('abc', $null)
	foreach ($None in $null, '', ' ') { $Report = Get-Report @{ git_hash = $None }; Assert-Equal @($Report.git_hash, $Report.commit_source, $World.Git, $Report.enrichment_errors) @('1a2b', 'git', '-C /s rev-parse --short HEAD', @()) }
	$World.GitStatus = 128
	$Report = Get-Report @{ git_hash = '' }
	Assert-Equal @($Report.git_hash, $Report.ContainsKey('commit_source'), $Report.enrichment_errors) @('unknown', $false, @('git: Git enrichment exited with code 128.'))
	$World.GitStatus = 0
}

Test-Case 'a field that is already there is replaced in its place' {
	$Report = Get-Report @{ os_version = 'old'; cpu_cores = 'old' }
	Assert-Equal @($Report.os_version, $Report.cpu_cores) @('Windows 11', '12')
	Assert-Equal (Get-Report @{} @{} { [Crash]::Wide = $false }).os_arch '32 bits'
}

Test-Case 'what cannot be learnt is said, and the rest is kept' {
	$Report = Get-Report @{ git_hash = '' } @{ Faults = 'environment,architecture,locale,os,cpu,git' }
	Assert-Equal $Report.enrichment_errors @('environment: Injected environment fault', 'architecture: Injected architecture fault', 'locale: Injected locale fault', 'os: Injected operating-system CIM fault', 'cpu: Injected processor CIM fault', 'git: Injected git fault')
	Assert-Equal @($Report.Keys | Sort-Object) @('enrichment_errors', 'git_hash', 'timestamp')
	Assert-Equal (Get-Report @{} @{ Faults = 'cpu' }).enrichment_errors @('cpu: Injected processor CIM fault')
	$System = $World.System; $World.System = $null
	Assert-Equal (Get-Report).enrichment_errors @('os: no WMI')
	$World.System = $System
	foreach ($Row in @(@(), 'No processor instance was returned'), @(@(@{ Name = 'x'; NumberOfLogicalProcessors = 1 }, @{ Name = 'y'; NumberOfLogicalProcessors = 0 }), 'Processor instance has no logical processor count')) { $World.Processors = $Row[0]; $Report = Get-Report; Assert-Equal @($Report.enrichment_errors, $Report.ContainsKey('cpu_name')) @(@("cpu: $($Row[1])"), $false) }
	$World.Processors = @(@{ Name = 'x'; NumberOfLogicalProcessors = 1 })
	Assert-Equal @((Get-Report).cpu_cores, (Get-Report).enrichment_errors) @('1', @())
}

Test-Case 'a wait that is asked for has a limit' {
	[void](Get-Report); Assert-Equal $World.Slept $null
	foreach ($Row in @(1, 1), @(2000, 2000), @(9000, 2000)) { [void](Get-Report @{} @{ DelayMs = $Row[0] }); Assert-Equal $World.Slept $Row[1] }
}

Test-Case 'a crash that is not whole in memory is refused, and its memory let go' {
	$World.Reports = "$($World.Folder)/r"
	$Fields = @{ timestamp = $World.At; _transport_reports_dir = $World.Reports; git_hash = 'a' }
	foreach ($Length in 0, -1, 1048577) { Set-Crash $Fields; [Crash]::Length = $Length; Assert-Unwritten (Write-Crash $Script) "Invalid crash payload length: $Length"; Assert-Equal ([Crash]::Told) $ReadCrash }
	Set-Crash $Fields; [Crash]::Short = 1
	Assert-Unwritten (Write-Crash $Script) "Crash payload was truncated: $([Crash]::Length - 1)/$([Crash]::Length)"
	Set-Crash '1'
	Assert-Unwritten (Write-Crash $Script) $World.NoFolder
	Set-Crash (($Fields | ConvertTo-Json -Compress).PadRight(1048576))
	Assert-Equal (Write-Crash $Script).files.Count 1 'exactly the most allowed'
}

Test-Case 'memory is told in gigabytes, however much there is' {
	$System = $World.System
	$World.System = @{ BuildNumber = 1; TotalVisibleMemorySize = 1000000000000; FreePhysicalMemory = 2000000000000 }
	try { $Report = Get-Report } finally { $World.System = $System }
	Assert-Equal @($Report.ram_total_gb, $Report.ram_free_gb) @('953674.32', '1907348.63')
}

Complete-Test
