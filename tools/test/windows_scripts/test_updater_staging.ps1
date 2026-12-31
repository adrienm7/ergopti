# tools/test/windows_scripts/test_updater_staging.ps1

# ==============================================================================
# MODULE: The New Version Before It Is Installed
# DESCRIPTION:
# What ergopti_updater_staging.ps1 accepts as the new version, what it puts beside
# it, and what it answers. A file whose digest is not the trusted one, or that is
# no longer the one the application made, never gets a swap worker beside it.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/staging_worker.ps1')

Test-Case 'the announced file is accepted and the swap worker put beside it' {
	New-Staging
	$Run = Invoke-Staging
	Assert-Equal @($Run.said, $Run.code, $Run.new, $Run.swap) @('READY', 0, $Contents, "swap é`r`n")
	Assert-Equal @($World.Lines) @(
		'download Uri https://release.example/a new.exe 3000 60000 4000 15 policy.json defaults.json [ ''environment'' ] capture:capture'
		'route https://asked.example/ 77 [ ''config'' ] [ ''environment'' ] policy.json defaults.json') 'what was asked'
	Assert-Equal @([Staging]::Leases) @('open out', 'close out') 'the folder is held, then let go'
	Assert-Equal @($World.State.Reason, $World.State.CleanupDebt.Count) @('download', 0)
}

Test-Case 'a folder without its own capture says nothing of one' {
	New-Staging @{ CURL_CAPTURE = $null }
	Assert-Equal (Invoke-Staging).said 'READY'
	Assert-Equal $World.State.ContainsKey('OwnedCaptureDirectory') $false
}

Test-Case 'a name that is not the driver''s own is refused before anything is read' {
	New-Staging
	foreach ($Name in '', 'OTHER_1_2_3', 'ERGOPTI_UPDATER_1_2', 'ergopti_updater_1_2_3', "ERGOPTI_UPDATER_1_2_3`n", 'xERGOPTI_UPDATER_1_2_3') {
		Assert-Refused { Invoke-Staging $Name } 'Staging transport prefix was refused'
	}
}

Test-Case 'an input that is missing is named' {
	foreach ($Name in 'URL', 'NEW_EXE', 'SWAP_PATH', 'SWAP_SOURCE', 'CURRENT', 'MINIMUM', 'TIMEOUT', 'DOWNLOAD_MODULE', 'STAGING_DIRECTORY_ID', 'STAGED_EXECUTABLE_ID', 'SWAP_WORKER_ID') {
		New-Staging @{ $Name = $null }
		Assert-Refused { Invoke-Staging } "Staging input $Name was refused"
	}
}

Test-Case 'a digest that is not the trusted one stops the update' {
	New-Staging
	$World.Bytes = 'the bad version'
	$Run = Invoke-Staging
	Assert-Failed $Run 'verify' 'file_read unknown'
	Assert-Equal $Run.swap '' 'no swap worker'
	foreach ($Trusted in $null, $Digest.ToUpperInvariant(), $Digest.Substring(1), ('g' + $Digest.Substring(1))) {
		New-Staging @{ DIGEST = $Trusted }
		$Run = Invoke-Staging
		Assert-Failed $Run 'verify'
		Assert-Equal $Run.swap '' 'no swap worker'
	}
}

Test-Case 'a file of another length than announced stops the update' {
	New-Staging
	$World.Bytes = 'the new version, longer'
	Assert-Failed (Invoke-Staging) 'download' 'file_read unknown'
	New-Staging @{ MINIMUM = '16' }
	Assert-Failed (Invoke-Staging) 'verify'
}

Test-Case 'a folder or a file that is no longer the application''s own is refused' {
	New-Staging
	[Staging]::Folder = '0000002a:0000000000000002'
	Assert-Failed (Invoke-Staging) 'download' 'file_create unknown'
	Assert-Equal @(@($World.Lines).Count, @([Staging]::Leases)[-1]) @(0, 'close out') 'nothing is asked, and the folder let go'
	foreach ($Identity in '2a:1', '0000002A:0000000000000001', "0000002a:0000000000000001`n") {
		New-Staging @{ STAGING_DIRECTORY_ID = $Identity }
		Assert-Failed (Invoke-Staging) 'download' 'file_create unknown'
		Assert-Equal @([Staging]::Leases) @() "« $Identity » opens nothing"
	}
	New-Staging @{ SWAP_PATH = "$($World.Folder)/elsewhere/swap.ps1" }
	Assert-Failed (Invoke-Staging) 'download' 'file_create unknown'
	Assert-Equal @([Staging]::Leases) @() 'two folders are never held as one'
	New-Staging @{ STAGED_EXECUTABLE_ID = '0000002a:0000000000000008' }
	Assert-Failed (Invoke-Staging) 'download'
	New-Staging @{ SWAP_WORKER_ID = '0000002a:0000000000000008' }
	$Run = Invoke-Staging
	Assert-Failed $Run 'download' 'file_create unknown'
	Assert-Equal @($Run.new, $Run.swap) @($Contents, '') 'both files are left to the application, which made them'
}

Test-Case 'a swap worker replaced while it is written is refused' {
	foreach ($At in 1, 2) {
		New-Staging
		$World.Looks = 0; $World.LostAt = $At; $World.Lengths = ''
		$World.Module = [scriptblock]::Create($World.Module.ToString() + "`n" + 'function Assert-ErgoptiOwnedArtifactOutputCurrent($Owner) { $World.Looks++; $World.Lengths += "$($Owner.stream.Length) "; if ($World.Looks -eq $World.LostAt) { throw ''withdrawn'' } }')
		Assert-Failed (Invoke-Staging) 'download' $(if ($At -eq 1) { 'file_create unknown' } else { 'file_write unknown' })
		Assert-Equal $World.Lengths $(if ($At -eq 1) { '0 ' } else { '0 9 ' }) 'what the file held when it was looked at'
	}
}

Test-Case 'time that ran out stops the update at the next step' {
	New-Staging
	$World.During = { [Staging]::Now = 64000 }
	Assert-Failed (Invoke-Staging) 'deadline' 'file_read unknown'
	New-Staging
	$World.During = { [Staging]::Now = 63999 }
	Assert-Equal (Invoke-Staging).said 'READY' 'the last moment is in time'
}

Test-Case 'something still held is never called ready' {
	foreach ($Owe in { $World.State.NativeCleanupDebt = $true }, { $World.State.CleanupDebt += @{ resource = 'x'; receipt = @{} } }) {
		New-Staging
		$World.During = $Owe
		$Run = Invoke-Staging
		Assert-Failed $Run 'download'
		$Answer = $Run.said | ConvertFrom-Json
		Assert-Equal @($Answer.native_cleanup_debt, @($Answer.cleanup_debt).Count) @([bool]$World.State['NativeCleanupDebt'], $World.State.CleanupDebt.Count) 'the debts are told'
	}
	New-Staging
	[Lease]::Refusal = 'held'
	$Answer = (Invoke-Staging).said | ConvertFrom-Json
	Assert-Equal @($Answer.state, $Answer.cleanup_debt[0].resource) @('failed', 'staging_directory')
}

Test-Case 'a module that does not load is a failure like another' {
	New-Staging @{ DOWNLOAD_MODULE = "$($World.Folder)/absent/ergopti_updater_download.ps1" }
	$Run = Invoke-Staging
	Assert-Failed $Run 'download'
	Assert-Equal ($Run.said | ConvertFrom-Json).receipt ([pscustomobject]@{}) 'no step is invented'
}

Complete-Test
