# tools/test/windows_scripts/test_updater_swap_corners.ps1

# ==============================================================================
# MODULE: An Update Among Other Programs
# DESCRIPTION:
# What ergopti_updater_swap.ps1 does when something else is at work in the same
# folder: names already taken, a file changed between two steps, a version an
# antivirus removes, leftovers that cannot be erased, each named in the log.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/disk.ps1')
. (Join-Path $PSScriptRoot 'lib/swap_worker.ps1')

$Held = ':Exception calling "Delete" with "1" argument(s): "held"'

<#
.SYNOPSIS
The lines of a run's log that start with one of these labels.
#>
function Select-Log($Run, [string[]]$Labels) { return ,@($Run.log | Where-Object { $Line = $_; @($Labels | Where-Object { $Line.StartsWith("${_}:") }).Count -gt 0 }) }

<#
.SYNOPSIS
Has another program write files once the first copy shows the token of their names.
#>
function Set-Taken([hashtable]$Files) {
	$World.Taken = $Files
	[Disk]::Meanwhile = {
		param($Path)
		if ($Path -cnotmatch '\.(?<token>[0-9a-f]{32})\.candidate\.exe$') { return }
		foreach ($Ending in $World.Taken.Keys) { [System.IO.File]::WriteAllText("$($World.Folder)/App.exe.$($Matches.token)$Ending", $World.Taken[$Ending]) }
	}
}

<#
.SYNOPSIS
Runs a body as another program does, each time the worker starts one.
#>
function Invoke-Beside([scriptblock]$Body, [string[]]$Programs) {
	$World.Programs = $Programs
	$Real = ${function:Start-Process}
	${function:Start-Process} = { param([string]$FilePath, [switch]$PassThru) $Started = & $Real $FilePath -PassThru:$PassThru; & $Body; $Started }
	try { return Invoke-Swap } finally { ${function:Start-Process} = $Real }
}

Test-Case 'a new version of one byte is still a file' {
	New-Desk @{ 'App.exe' = 'o'; 'new.exe' = 'f' }
	Assert-Equal @((Invoke-Swap).code, (Get-Folder)) @(0, 'App.exe=f')
}

Test-Case 'a copy that another program changed is never installed' {
	New-Desk
	[Disk]::Damaged['.candidate.exe'] = 'another'
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.said, $Run.started) @(1, 'SWAP_ERROR:Published copy size mismatch', @('App.exe=old'))
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = '' }
	[Disk]::Refuse('delete', '.candidate.exe.tmp', -1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @($Run.said, $Run.log[0]) @('SWAP_ERROR:Pre-copy size mismatch', "precopy-temp-cleanup$Held") 'its temporary copy is named'
}

Test-Case 'a copy of the right size with other bytes is never installed' {
	New-Desk
	[Disk]::Damaged['.candidate.exe'] = 'freSh'
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.said, $Run.started) @(1, 'SWAP_ERROR:Published copy digest mismatch', @('App.exe=old'))
	Assert-Equal $Run.folder 'App.exe=old new.exe=fresh swap.log.terminal=SWAP_ERROR:Published copy digest mismatch' 'nothing of it stays'
	Assert-Equal @([Disk]::Calls | Where-Object { $_ -match '^replace' }) @() 'the application was not touched'
	# The file was verified, then changed before the driver left: its copy is a faithful one.
	New-Desk
	[System.IO.File]::WriteAllText("$($World.Folder)/new.exe", 'freSh')
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.said, $Run.started) @(1, 'SWAP_ERROR:Published copy digest mismatch', @('App.exe=old'))
	New-Desk
	Assert-Equal (Invoke-Swap -Digest '').said 'SWAP_ERROR:Published copy digest mismatch' 'a digest nobody gave'
}

Test-Case 'a copy that cannot be read is not installed either' {
	New-Desk
	[Disk]::Refuse('read', '.candidate.exe', -1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.said, $Run.started) @(1, 'SWAP_ERROR:Exception calling "OpenRead" with "1" argument(s): "held"', @('App.exe=old'))
}

Test-Case 'a name that is already taken is not written over' {
	New-Desk
	Set-Taken @{ '.recovery.exe' = 'theirs' }
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.said, $Run.started) @(1, 'SWAP_ERROR:Unique publish destination already exists', @('App.exe=old'))
}

Test-Case 'leftovers of the same name are cleared first, or named' {
	New-Desk
	Set-Taken @{ '.recovery.exe.tmp' = 'left'; '.recovery.exe.claim.tmp' = 'left' }
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.folder) @(0, 'App.exe=fresh') 'both are gone'
	New-Desk
	Set-Taken @{ '.recovery.exe.tmp' = 'left' }
	[Disk]::Refuse('delete', '.recovery.exe.tmp', 1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @($Run.log[0], $Run.code) @("precopy-temp$Held", 1)
	New-Desk
	Set-Taken @{ '.recovery.exe.claim.tmp' = 'left' }
	[Disk]::Refuse('delete', '.claim.tmp', 1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @($Run.log, $Run.code) @(@("claim-temp$Held"), 0)
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = 'fresh'; 'App.exe.bak' = 'older' }
	[Disk]::Refuse('delete', '.bak', 1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @($Run.log, $Run.code) @(@("stale-bak$Held"), 0) 'an old backup'
}

Test-Case 'a promise that cannot be written stops the update before it starts' {
	New-Desk
	[Disk]::Refuse('move', '.claim.tmp', -1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.started, ($Run.folder -match 'claim')) @(1, @('App.exe=old'), $false) 'no half-written promise stays'
	New-Desk
	[Disk]::Refuse('move', '.claim.tmp', -1, 'held'); [Disk]::Refuse('delete', '.claim.tmp', -1, 'held')
	Assert-Equal (Invoke-Swap).log[0] "claim-temp-cleanup$Held"
}

Test-Case 'the words of a failure reach the next start in every case' {
	$Terminal = { [System.IO.File]::ReadAllText("$($World.Folder)/swap.log.terminal") }
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = ''; 'swap.log.terminal' = 'earlier'; 'swap.log.terminal.tmp' = 'left' }
	[Disk]::Refuse('delete', '.terminal', 1, 'held'); [Disk]::Refuse('delete', '.terminal.tmp', 1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @((& $Terminal), $Run.log[0], $Run.log[1]) @('SWAP_ERROR:Pre-copy size mismatch', "terminal-stale$Held", "terminal-temp$Held")
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = ''; 'swap.log.terminal' = 'earlier' }
	[Disk]::Refuse('delete', '.terminal', -1, 'held'); [Disk]::Refuse('delete', '.terminal.tmp', -1, 'held')
	$Run = Invoke-Swap
	Assert-Equal @($Run.log)[0, 1] @("terminal-stale$Held", "terminal-stale$Held")
	Assert-Equal @($Run.log)[2] "terminal-temp-cleanup$Held"
	Assert-Equal ($Run.log[3] -match '^terminal-write:.*already exists') $true "the log: $($Run.log[3])"
	New-Desk
	[Disk]::Refuse('move', '.terminal.tmp', -1, 'held'); [Disk]::Refuse('copy', 'new.exe', -1, 'gone')
	Assert-Equal (Invoke-Swap).folder 'App.exe=old new.exe=fresh' 'no half-written failure stays'
	$Around = 'SWAP_ERROR:Exception calling "Copy" with "3" argument(s): ""'.Length
	foreach ($Length in 2000, 2001) {
		New-Desk
		[Disk]::Refuse('copy', 'new.exe', -1, ('x' * ($Length - $Around)))
		[void](Invoke-Swap)
		Assert-Equal (& $Terminal).Length 2000 "a failure of $Length characters"
	}
}

Test-Case 'only the failed versions of this application are erased, and each is named' {
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = 'fresh'; 'App.exe.1.failed.exe' = 'a'; 'App.exe.2.failed.exe.txt' = 'notes' }
	$World.Programs = @('ends', 'ready')
	[Disk]::Refuse('delete', '.1.failed.exe', -1, 'held')
	$Run = Invoke-Swap
	Assert-Equal $Run.log @("older-failed-cleanup$Held", 'failed-kept:App.exe.<token>.failed.exe', 'SWAP_ERROR:Driver exited before boot-ready')
	Assert-Equal ($Run.folder -match 'App\.exe\.2\.failed\.exe\.txt=notes') $true 'notes are no program'
	New-Desk
	$World.Programs = @('ends', 'ready')
	[Disk]::Refuse('list', '', -1, 'unreadable')
	$Run = Invoke-Swap
	Assert-Equal @($Run.log[0], $Run.started.Count) @('older-failed:Exception calling "GetFiles" with "2" argument(s): "unreadable"', 2)
}

Test-Case 'a version an antivirus removes is replaced by the old one' {
	New-Desk
	$Run = Invoke-Beside { if ([Program]::All.Count -eq 1) { [System.IO.File]::Delete("$($World.Folder)/App.exe") } } @('ends', 'ready')
	Assert-Equal @($Run.said, $Run.started) @('SWAP_ERROR:Driver exited before boot-ready', @('App.exe=fresh', 'App.exe=old'))
	Assert-Equal ($Run.folder -match '^App\.exe=old ' -and $Run.folder -notmatch 'failed\.exe') $true "the folder: $($Run.folder)"
	Assert-Equal (Select-Log $Run 'rollback-restore-0') @() 'at the first attempt'
}

Test-Case 'the old version is put back with the same leniency, over a failed one of the same name' {
	New-Desk
	Set-Taken @{ '.failed.exe' = 'left' }
	$World.Programs = @('ends', 'ready')
	$Run = Invoke-Swap
	Assert-Equal ($Run.folder -match 'App\.exe\.<token>\.failed\.exe=fresh') $true "the folder: $($Run.folder)"
	Assert-Equal @([Disk]::Calls | Where-Object { $_ -match '^replace' } | ForEach-Object { $_ -creplace '[0-9a-f]{32}', '<token>' }) @('replace App.exe.<token>.candidate.exe lenient', 'replace App.exe.<token>.republish.exe lenient')
	New-Desk
	Set-Taken @{ '.failed.exe' = 'left' }
	[Disk]::Refuse('delete', '.failed.exe', 1, 'held')
	$World.Programs = @('ends', 'ready')
	Assert-Equal (Invoke-Swap).log[0] "rollback-failed-stale$Held"
}

Test-Case 'three attempts to put it back, not one more' {
	New-Desk
	[Disk]::Refuse('replace', '.republish.exe', -1, 'held')
	$World.Programs = @('ends', 'ready')
	Assert-Equal (Select-Log (Invoke-Swap) @(0..9 | ForEach-Object { "rollback-restore-$_" })).Count 3
}

Test-Case 'copies that cannot be erased after a refused install are named' {
	New-Desk
	[Disk]::Refuse('replace', '.candidate.exe', -1, 'busy'); [Disk]::Refuse('delete', '.candidate.exe', -1, 'held'); [Disk]::Refuse('delete', '.republish.exe', -1, 'held')
	Assert-Equal (Select-Log (Invoke-Swap) 'rollback-candidate-cleanup', 'rollback-stage-cleanup') @("rollback-candidate-cleanup$Held", "rollback-stage-cleanup$Held")
}

Test-Case 'the promise is written again for the recovery copy' {
	New-Desk
	$Run = Invoke-Beside { [System.IO.Directory]::GetFiles($World.Folder, '*.claim') | ForEach-Object { [System.IO.File]::Delete($_) } } @('ends', 'ends', 'ready')
	Assert-Equal ([Program]::All[2].Folder -match 'claim=App\.exe\|App\.exe\.<token>\.republish\.exe') $true "what it finds: $([Program]::All[2].Folder)"
	New-Desk
	[Disk]::Refuse('delete', '.claim', 1, 'held')
	$World.Programs = @('ends', 'ends', 'ready')
	Assert-Equal (Select-Log (Invoke-Swap) 'claim-stale').Count 1
}

Test-Case 'an event Windows does not give is the failure told, not a later one' {
	New-Desk
	[Desk]::Driver = 'commit final end no-event'
	$Run = Invoke-Swap
	Assert-Equal ($Run.log -match '^rollback-relaunch:.*No more events\.').Count 1 "the log: $($Run.log -join ' / ')"
	Assert-Equal $Run.started @()
}

Test-Case 'a receipt announced before the update is announced again after it' {
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = '' }
	$env:ERGOPTI_UPDATER_SWAP_TERMINAL = 'earlier'
	try { Assert-Equal (Invoke-Swap).code 1 } finally { $env:ERGOPTI_UPDATER_SWAP_TERMINAL = $null }
}

Test-Case 'a handle it replaced by that of a program is closed' {
	New-Desk
	Assert-Equal (Invoke-Swap).code 0
	Assert-Equal @([Desk]::Replaced | ForEach-Object { $_.IsClosed }) @($true, $true) 'one for the driver, one for the new version'
}

Complete-Test
