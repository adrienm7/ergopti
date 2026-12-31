# tools/test/windows_scripts/test_updater_swap.ps1

# ==============================================================================
# MODULE: The Update That Replaces the Application
# DESCRIPTION:
# What ergopti_updater_swap.ps1 does when all goes well: when it starts, what a
# cut would leave at each step, and what remains once the new version runs.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/disk.ps1')
. (Join-Path $PSScriptRoot 'lib/swap_worker.ps1')

Test-Case 'the new version takes the place of the old one' {
	New-Desk
	$Run = Invoke-Swap
	Assert-Equal $Run.said '' 'what the worker says'
	Assert-Equal $Run.code 0 'the exit status'
	Assert-Equal $Run.started @('App.exe=fresh') 'the started programs'
	Assert-Equal $Run.folder 'App.exe=fresh' 'the folder'
	Assert-Equal $Run.log @() 'the log'
	Assert-Equal ([Desk]::Told) @('ready', 'ack') 'the signals to the driver'
	Assert-Equal ([Desk]::Seen) 'App.exe new.exe' 'the folder when the driver ended'
	Assert-Equal $World.Slept @(700) 'the trial of the new version'
	Assert-Equal ([Desk]::Owned) @('41 owned', '100 borrowed') 'who closes each process handle'
}

Test-Case 'while the new version starts, everything is there to bring the old one back' {
	New-Desk
	[void](Invoke-Swap)
	Assert-Equal ([Program]::All[0].Folder) ('App.exe=fresh App.exe.<token>.recovery.exe=old ' +
		'App.exe.<token>.recovery.exe.claim=App.exe|App.exe.<token>.republish.exe ' +
		'App.exe.<token>.republish.exe=old App.exe.bak=old') 'the folder'
	Assert-Equal ([Program]::All[0].Terminal) '' 'no failure is announced to it'
	$Calls = [Disk]::Calls | ForEach-Object { $_ -creplace '[0-9a-f]{32}', '<token>' }
	Assert-Equal (@($Calls | Where-Object { $_ -match '^(?:copy|move|replace|write)' }) -join "`n") (@(
			'copy new.exe new'
			'move App.exe.<token>.candidate.exe.tmp App.exe.<token>.candidate.exe'
			'copy App.exe new'
			'move App.exe.<token>.recovery.exe.tmp App.exe.<token>.recovery.exe'
			'copy App.exe new'
			'move App.exe.<token>.republish.exe.tmp App.exe.<token>.republish.exe'
			'write App.exe.<token>.recovery.exe.claim.tmp mark:0'
			'move App.exe.<token>.recovery.exe.claim.tmp App.exe.<token>.recovery.exe.claim'
			'replace App.exe.<token>.candidate.exe lenient'
		) -join "`n") 'the order of the steps'
}

Test-Case 'what an earlier update left does not stop this one' {
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = 'fresh'; 'App.exe.bak' = 'older'; 'swap.log.terminal' = 'SWAP_ERROR:x'; 'swap.log.attempts' = 'attempt 1' }
	$Run = Invoke-Swap
	Assert-Equal $Run.code 0 'the exit status'
	Assert-Equal $Run.folder 'App.exe=fresh' 'the folder'
	Assert-Equal ([Program]::All[0].Folder -match 'App\.exe\.bak=old(?: |$)') $true 'the backup is the last version'
}

Test-Case 'a folder without the application receives it' {
	New-Desk @{ 'new.exe' = 'fresh' }
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.folder, $Run.said) @(0, 'App.exe=fresh', '')
	Assert-Equal ([Program]::All[0].Folder) 'App.exe=fresh' 'nothing to bring back'
}

Test-Case 'an application only its backup is left of can still come back' {
	New-Desk @{ 'new.exe' = 'fresh'; 'App.exe.bak' = 'old' }
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.folder, $Run.said) @(0, 'App.exe=fresh', '')
	Assert-Equal ([Program]::All[0].Folder) ('App.exe=fresh App.exe.<token>.recovery.exe=old ' +
		'App.exe.<token>.recovery.exe.claim=App.exe|App.exe.<token>.republish.exe ' +
		'App.exe.<token>.republish.exe=old App.exe.bak=old') 'the folder'
}

Test-Case 'a driver that ends without asking for the update changes nothing' {
	New-Desk
	[Desk]::Driver = ''
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.folder, $Run.said) @(20, 'App.exe=old new.exe=fresh', '')
	Assert-Equal ([Desk]::Told) @('ready') 'the signals to the driver'
}

Test-Case 'a driver that ends between its two words changes nothing' {
	New-Desk
	[Desk]::Driver = 'commit'
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.folder, $Run.said) @(21, 'App.exe=old new.exe=fresh', '')
	Assert-Equal $Run.started @() 'the started programs'
}

Test-Case 'a signal Windows refuses stops the update before it starts' {
	foreach ($Pair in @('ready', 'Ready'), @('ack', 'Ack')) {
		New-Desk
		[Desk]::Driver = "commit final end deaf-$($Pair[0])"
		$Run = Invoke-Swap
		Assert-Equal @($Run.code, $Run.folder, $Run.said) @(1, 'App.exe=old new.exe=fresh', "SWAP_ERROR:$($Pair[1]) signal failed")
		Assert-Equal $Run.log @("SWAP_ERROR:$($Pair[1]) signal failed") 'the log'
	}
}

Test-Case 'a missing event is an error that is written down' {
	foreach ($Name in 'ready', 'commit', 'ack', 'final') {
		New-Desk
		[void][Desk]::Named.Remove($Name)
		[Desk]::Open = @('ready', 'commit', 'ack', 'final').IndexOf($Name)
		$Run = Invoke-Swap
		Assert-Equal $Run.code 1 'the exit status'
		Assert-Equal ($Run.said -cmatch "^SWAP_ERROR:.*No event is named $Name\.") $true "what the worker says of $Name"
		Assert-Equal $Run.log @($Run.said) 'the log'
	}
}

Complete-Test
