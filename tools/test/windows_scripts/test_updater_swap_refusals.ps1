# tools/test/windows_scripts/test_updater_swap_refusals.ps1

# ==============================================================================
# MODULE: An Update the Disk Refuses
# DESCRIPTION:
# What ergopti_updater_swap.ps1 does when a file is held, empty, gone or cannot
# be cleaned: how often it tries again, what it writes for the next start, and
# that the old version is started once more.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/disk.ps1')
. (Join-Path $PSScriptRoot 'lib/swap_worker.ps1')

$Text = { param($Name) [System.IO.File]::ReadAllText((Join-Path $World.Folder $Name)) }

Test-Case 'an application held for a moment is replaced once it is let go' {
	New-Desk
	[Disk]::Refuse('replace', '.candidate.exe', 2, "held by`r`nan antivirus")
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.said) @(0, '')
	Assert-Equal $World.Slept @(20, 20, 700) 'the waits'
	$Lines = @(1, 2 | ForEach-Object { "attempt $_ of 4: Exception calling `"Replace`" with `"4`" argument(s): `"held by an antivirus`"" })
	Assert-Equal (& $Text 'swap.log.attempts') (($Lines -join "`n") + "`n") 'what the next start will log'
	Assert-Equal $Run.log @($Lines | ForEach-Object { "replace-$_" }) 'the log'
}

Test-Case 'an application held for good keeps running as it was' {
	New-Desk
	[Disk]::Refuse('replace', '.candidate.exe', -1, 'held')
	$Run = Invoke-Swap
	$Held = 'SWAP_ERROR:Exception calling "Replace" with "4" argument(s): "held"'
	Assert-Equal @($Run.code, $Run.said) @(1, $Held)
	Assert-Equal $World.Slept @(20, 20, 20, 700) 'four attempts, three waits, then the trial of the old version'
	Assert-Equal $Run.started @('App.exe=old') 'the old version is started again'
	Assert-Equal ([Program]::All[0].Terminal) (Join-Path $World.Folder 'swap.log.terminal') 'and told where the failure is'
	Assert-Equal (& $Text 'swap.log.terminal') $Held 'the failure it will show'
	Assert-Equal $Run.folder ('App.exe=old new.exe=fresh ' + 'swap.log.attempts=' + ((1..4 | ForEach-Object {
					"attempt $_ of 4: Exception calling `"Replace`" with `"4`" argument(s): `"held`"|" }) -join '') + " swap.log.terminal=$Held") 'the folder'
	Assert-Equal $Run.log[-1] $Held 'the end of the log'
}

Test-Case 'attempts that cannot be written down are still made' {
	New-Desk
	[Disk]::Refuse('replace', '.candidate.exe', 1, 'held')
	[Disk]::Refuse('append', '.attempts', -1, 'full')
	$Run = Invoke-Swap
	Assert-Equal $Run.code 0 'the exit status'
	Assert-Equal $Run.log[1] 'attempts-write:Exception calling "AppendAllText" with "2" argument(s): "full"'
}

Test-Case 'an application that appeared meanwhile is not written over' {
	New-Desk @{ 'new.exe' = 'fresh' }
	[Disk]::Refuse('move', '.candidate.exe', -1, 'held')
	$Real = ${function:Start-Sleep}
	${function:Start-Sleep} = { param([int]$Milliseconds) $World.Slept.Add($Milliseconds); [System.IO.File]::WriteAllText((Join-Path $World.Folder 'App.exe'), 'theirs') }
	try { $Run = Invoke-Swap } finally { ${function:Start-Sleep} = $Real }
	Assert-Equal $World.Slept @(20) 'the second attempt is the last'
	Assert-Equal @($Run.code, $Run.said) @(1, 'SWAP_ERROR:Rollback could not start either canonical or recovery driver')
	Assert-Equal ($Run.folder -match '^App\.exe=theirs ') $true 'their file is kept'
}

Test-Case 'an empty or missing new version is never installed' {
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = '' }
	$Run = Invoke-Swap
	Assert-Equal @($Run.code, $Run.said, $Run.folder) @(1, 'SWAP_ERROR:Pre-copy size mismatch', 'App.exe=old new.exe= swap.log.terminal=SWAP_ERROR:Pre-copy size mismatch')
	Assert-Equal $Run.started @('App.exe=old') 'the started programs'
	New-Desk @{ 'App.exe' = 'old' }
	[System.IO.File]::Delete((Join-Path $World.Folder 'new.exe'))
	$Run = Invoke-Swap
	Assert-Equal ($Run.said -match '^SWAP_ERROR:.*Could not find file ''new\.exe''') $true "what it says: $($Run.said)"
	Assert-Equal $Run.started @('App.exe=old') 'the started programs'
}

Test-Case 'the failure told to the user is one line of at most two thousand characters' {
	New-Desk
	[Disk]::Refuse('copy', 'new.exe', -1, "a`r`nb`n" + ('x' * 3000))
	[void](Invoke-Swap)
	$Said = & $Text 'swap.log.terminal'
	Assert-Equal $Said.Length 2000 'its length'
	Assert-Equal ($Said -cmatch '^SWAP_ERROR:Exception calling "Copy" with "3" argument\(s\): "a b x+$') $true 'its words'
	Assert-Equal ([Disk]::Calls -ccontains 'write swap.log.terminal.tmp mark:0') $true 'written without a byte order mark'
}

Test-Case 'a failure that cannot be written still brings the old version back' {
	New-Desk
	[Disk]::Refuse('copy', 'new.exe', -1, 'gone')
	[Disk]::Refuse('write', '.terminal.tmp', -1, 'full')
	$Run = Invoke-Swap
	Assert-Equal $Run.started @('App.exe=old') 'the started programs'
	Assert-Equal $Run.log[0] 'terminal-write:Exception calling "WriteAllText" with "3" argument(s): "full"' 'the log'
	Assert-Equal $Run.folder 'App.exe=old new.exe=fresh' 'no half-written file is left'
}

Test-Case 'a file that cannot be deleted is named and does not stop the update' {
	$Asked = [ordered]@{
		'.terminal' = 'terminal-stale'; '.attempts' = 'attempts-stale'; 'new.exe' = 'new-cleanup'; '.claim' = 'success-claim-cleanup'
		'.bak' = 'success-bak-cleanup'; '.republish.exe' = 'success-stage-cleanup'; '.recovery.exe' = 'success-recovery-cleanup'
	}
	foreach ($Ending in $Asked.Keys) {
		New-Desk @{ 'App.exe' = 'old'; 'new.exe' = 'fresh'; 'swap.log.terminal' = 'x'; 'swap.log.attempts' = 'y' }
		[Disk]::Refuse('delete', $Ending, -1, 'held')
		$Run = Invoke-Swap
		Assert-Equal $Run.code 0 "the exit status with $Ending held"
		Assert-Equal $Run.log @($Asked[$Ending] + ':Exception calling "Delete" with "1" argument(s): "held"') "the log with $Ending held"
	}
}

Complete-Test
