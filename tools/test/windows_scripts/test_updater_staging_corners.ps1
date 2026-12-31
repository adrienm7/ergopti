# tools/test/windows_scripts/test_updater_staging_corners.ps1

# ==============================================================================
# MODULE: The Steps of the Staging Worker
# DESCRIPTION:
# ergopti_updater_staging.ps1 without the size the driver announces, which it
# still accepts, with a size of one byte, and what it says of a failure at each
# of its steps, over files that Windows does not share.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/sharing.ps1')
. (Join-Path $PSScriptRoot 'lib/staging_worker.ps1')
$Former = @{ AUTHENTICATED_SIZE = $null; STAGING_DIRECTORY_ID = $null; STAGED_EXECUTABLE_ID = $null; SWAP_WORKER_ID = $null; CURL_CAPTURE = $null }
$With = { param($Change) $All = $Former.Clone(); foreach ($Key in $Change.Keys) { $All[$Key] = $Change[$Key] }; $All }
$One = @{ AUTHENTICATED_SIZE = '1'; MINIMUM = '1'; DIGEST = '2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881' }

<#
.SYNOPSIS
The step a failed run tells, and why.
#>
function Get-Step($Run) { $Answer = $Run.said | ConvertFrom-Json; return "$($Answer.reason) $($Answer.receipt.stage) $($Answer.receipt.failure_provenance)" }

Test-Case 'without an announced size, the two files are the worker''s own' {
	New-Staging $Former
	$Run = Invoke-Staging
	Assert-Equal @($Run.said, $Run.new, $Run.swap) @('READY', $Contents, "swap é`r`n")
	Assert-Equal @(@($World.Lines), @([Staging]::Leases)) @(@('former https://release.example/a 3000 new.exe 3000 60000 4000'), @())
	New-Staging $Former
	$World.Bytes = 'the bad version'
	$Run = Invoke-Staging
	Assert-Failed $Run 'verify' 'file_read unknown'
	Assert-Equal @($Run.new, $Run.swap) @($null, $null) 'neither is left'
	New-Staging (& $With @{ PROXY_POLICY = $null; UPDATER_DEFAULTS = $null })
	Assert-Equal (Invoke-Staging).said 'READY' 'what only the other way needs may be missing'
	foreach ($Name in 'DEADLINE', 'STARTED_TICK') { New-Staging (& $With @{ $Name = $null }); Assert-Failed (Invoke-Staging) 'download' 'file_read unknown' }
}

Test-Case 'a link in the place of the swap worker is removed, never written through' {
	New-Staging $Former
	Write-Fixture "$($World.Folder)/theirs" 'theirs'
	[System.IO.File]::Delete("$($World.Folder)/out/swap.ps1")
	[void][System.IO.File]::CreateSymbolicLink("$($World.Folder)/out/swap.ps1", "$($World.Folder)/theirs")
	Assert-Equal @((Invoke-Staging).said, [System.IO.File]::ReadAllText("$($World.Folder)/theirs")) @('READY', 'theirs')
}

Test-Case 'a length the server gave is compared, one it did not is not' {
	foreach ($Row in @(-1, 0), @(0, 0), @(15, 0), @(1, 1), @(16, 1)) { New-Staging $Former; $World.Announced = $Row[0]; $Run = Invoke-Staging; Assert-Equal $Run.code $Row[1] "announced $($Row[0])"; if ($Row[1]) { Assert-Equal (Get-Step $Run) 'download file_read unknown' } }
}

Test-Case 'a size of one byte is an announced size' {
	New-Staging $One; $World.Bytes = 'x'
	[Shared]::Clear(); $Run = Invoke-Staging
	Assert-Equal @($Run.said, $Run.new, [Staging]::Leases.Count, ($World.Lines[0] -match '^download '), [Shared]::Told) @('READY', 'x', 2, $true, @('on disk swap.ps1 9'))
	New-Staging $One; $World.Bytes = 'y'
	$Run = Invoke-Staging
	Assert-Equal @((Get-Step $Run), $Run.new, $Run.swap) @('verify file_read unknown', 'y', '') 'both files stay the application''s'
	foreach ($Name in 'STAGING_DIRECTORY_ID', 'STAGED_EXECUTABLE_ID', 'SWAP_WORKER_ID') { $Less = $One.Clone(); $Less[$Name] = $null; New-Staging $Less; Assert-Refused { Invoke-Staging } "Staging input $Name was refused" }
}

Test-Case 'a failure is told at its step' {
	New-Staging; $World.Routes = { throw 'unreadable' }
	Assert-Equal (Get-Step (Invoke-Staging)) 'download proxy_resolve unknown'
	New-Staging; $World.During = { [System.IO.File]::Delete("$($World.Folder)/out/new.exe") }
	Assert-Equal (Get-Step (Invoke-Staging)) 'download file_read unknown' 'a file that is gone is not one that is too small'
	New-Staging; [Shared]::Unreadable = 'new.exe'
	$Run = Invoke-Staging; [Shared]::Clear()
	Assert-Equal @((Get-Step $Run), ($Run.said | ConvertFrom-Json).receipt.native_errno) @('download file_read verified', '32') 'with the number of Windows'
	New-Staging; [Lease]::Refusal = 'held'; $World.Bytes = 'the bad version'
	$Debt = ((Invoke-Staging).said | ConvertFrom-Json).cleanup_debt
	Assert-Equal @($Debt.Count, $Debt[0].resource, $Debt[0].receipt.stage) @(1, 'staging_directory', 'file_create')
	New-Staging; [Shared]::Unclosed = 'swap.ps1'
	$Run = Invoke-Staging; [Shared]::Clear()
	$Debt = ($Run.said | ConvertFrom-Json).cleanup_debt
	Assert-Equal @($Run.code, $Debt.Count, $Debt[0].resource, $Debt[0].receipt.stage) @(1, 1, 'swap_worker', 'file_write')
}

Test-Case 'the swap worker reaches the disk, and nothing it read stays held' {
	New-Staging
	[Shared]::Clear()
	Assert-Equal (Invoke-Staging).said 'READY'
	Assert-Equal @([Shared]::Told, [Shared]::Open.Count) @(@('on disk swap.ps1 9'), 0)
}

Test-Case 'time is looked at before each step that writes' {
	New-Staging
	Assert-Equal @((Invoke-Staging).said, [Staging]::Looks) @('READY', 3)
	foreach ($Row in @(1, 'deadline file_read unknown', ''), @(2, 'deadline file_write unknown', ''), @(3, 'deadline file_write unknown', "swap é`r`n")) { New-Staging; [Staging]::Late = $Row[0]; $Run = Invoke-Staging; Assert-Equal @((Get-Step $Run), $Run.swap) @($Row[1], $Row[2]) "look $($Row[0])" }
}

Test-Case 'a file of its own that it cannot erase is owed, by its name' {
	foreach ($Row in @($null, 'verified 5'), @("$($World.Folder)/absent/ergopti_updater_download.ps1", 'unknown ')) {
		New-Staging $(if ($Row[0]) { & $With @{ DOWNLOAD_MODULE = $Row[0] } } else { $Former })
		$World.Bytes = 'the bad version'
		[Shared]::Unerasable = 'new\.exe$|swap\.ps1$'
		try { $Run = Invoke-Staging } finally { [Shared]::Clear() }
		$Debts = ($Run.said | ConvertFrom-Json).cleanup_debt
		Assert-Equal @($Debts | ForEach-Object { "$($_.resource) $($_.receipt.backend) $($_.receipt.stage) $($_.receipt.failure_provenance) $(if ($_.receipt.PSObject.Properties['native_errno']) { $_.receipt.native_errno })" }) @("staged_executable dotnet file_remove $($Row[1])", "swap_worker dotnet file_remove $($Row[1])")
	}
}

Test-Case 'a former swap worker that cannot be erased stops the update, at that step' {
	New-Staging $Former; [Shared]::Unerasable = 'swap\.ps1$'
	try { $Run = Invoke-Staging } finally { [Shared]::Clear() }
	Assert-Equal (Get-Step $Run) 'download file_remove verified'
}

Test-Case 'without a trusted digest, the file is not even read' {
	New-Staging @{ DIGEST = $null }; [Shared]::Unreadable = 'new.exe'
	try { $Run = Invoke-Staging } finally { [Shared]::Clear() }
	Assert-Equal (Get-Step $Run) 'verify file_read unknown'
}

Complete-Test
