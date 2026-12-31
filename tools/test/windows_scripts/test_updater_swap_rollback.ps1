# tools/test/windows_scripts/test_updater_swap_rollback.ps1

# ==============================================================================
# MODULE: A New Version That Does Not Start
# DESCRIPTION:
# What ergopti_updater_swap.ps1 does when the version it installed ends, says
# nothing or cannot be stopped: it brings the old one back, from the best copy
# that is left, and never works under a program that may still be running.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/disk.ps1')
. (Join-Path $PSScriptRoot 'lib/swap_worker.ps1')

$NotReady = 'SWAP_ERROR:Driver boot-ready timeout'

<#
.SYNOPSIS
Runs the worker with a new version, and the later programs, that do this.
#>
function Invoke-Failing([string[]]$Programs, [int]$BootReady = 40) {
	$World.Programs = $Programs
	return Invoke-Swap $BootReady
}

Test-Case 'a version that ends at once is replaced by the old one' {
	New-Desk @{ 'App.exe' = 'old'; 'new.exe' = 'fresh'; 'App.exe.1.failed.exe' = 'earlier'; 'App.exe.x.failed.exe.txt' = 'notes'; 'Other.exe.1.failed.exe' = 'other' }
	$Run = Invoke-Failing 'ends', 'ready' 2000
	$Said = 'SWAP_ERROR:Driver exited before boot-ready'
	Assert-Equal @($Run.code, $Run.said) @(1, $Said)
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe=old') 'the started programs'
	Assert-Equal $Run.folder ("App.exe=old App.exe.<token>.failed.exe=fresh App.exe.x.failed.exe.txt=notes Other.exe.1.failed.exe=other swap.log.terminal=$Said") 'the folder'
	Assert-Equal $Run.log @('older-failed-removed:App.exe.1.failed.exe', 'failed-kept:App.exe.<token>.failed.exe', $Said) 'the log'
	Assert-Equal ([Program]::All[1].Terminal) (Join-Path $World.Folder 'swap.log.terminal') 'the old version is told where the failure is'
	Assert-Equal ([Program]::All[1].Folder) ("App.exe=old App.exe.<token>.failed.exe=fresh App.exe.<token>.recovery.exe=old " +
		"App.exe.<token>.recovery.exe.claim=App.exe|App.exe.<token>.republish.exe App.exe.bak=old App.exe.x.failed.exe.txt=notes " +
		"Other.exe.1.failed.exe=other swap.log.terminal=$Said") 'the folder while it starts'
	Assert-Equal $World.Slept @(700) 'only the old version is tried for a while'
	Assert-Equal ([Program]::All[0].Calls) @('handle', 'handle', 'wait 5000') 'an ended program is waited for, not stopped'
}

Test-Case 'a version that says nothing is stopped before its file is touched' {
	New-Desk
	$Run = Invoke-Failing 'silent', 'ready'
	Assert-Equal @($Run.code, $Run.said) @(1, $NotReady)
	Assert-Equal ([Program]::All[0].Calls) @('handle', 'handle', 'kill', 'wait 5000') 'what was asked of it'
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe=old') 'the started programs'
}

Test-Case 'a version that ends during its trial has failed' {
	New-Desk
	$Run = Invoke-Failing 'ready faints', 'ready' 2000
	Assert-Equal @($Run.code, $Run.said) @(1, 'SWAP_ERROR:Driver exited during post-ready probation')
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe=old') 'the started programs'
}

Test-Case 'nothing is touched under a program that may still run' {
	foreach ($Pair in @('silent stuck', 'exact-stop-timeout'), @('silent immortal', 'exact-stop:Exception calling "Kill" with "0" argument(s): "Access is denied."')) {
		New-Desk
		$Run = Invoke-Failing $Pair[0]
		$Said = 'SWAP_ERROR:UNSAFE_CHILD:Driver boot-ready timeout'
		Assert-Equal @($Run.code, $Run.said) @(1, $Said)
		Assert-Equal $Run.log @($Pair[1], $Said) 'the log'
		Assert-Equal $Run.started @('App.exe=fresh') 'nothing else is started'
		Assert-Equal ($Run.folder -match '^App\.exe=fresh .*recovery\.exe=old .*claim=.*republish\.exe=old App\.exe\.bak=old$') $true "every copy stays: $($Run.folder)"
	}
}

Test-Case 'an old version that may still run ends the attempts too' {
	New-Desk
	$Run = Invoke-Failing 'ends', 'silent stuck'
	Assert-Equal @($Run.code, $Run.said) @(1, 'SWAP_ERROR:UNSAFE_CHILD:Driver boot-ready timeout')
	Assert-Equal $Run.started.Count 2 'the started programs'
	New-Desk
	$Run = Invoke-Failing 'ends', 'ends', 'silent stuck'
	Assert-Equal @($Run.code, $Run.said) @(1, 'SWAP_ERROR:UNSAFE_CHILD:Canonical driver did not acknowledge recovery handoff')
	Assert-Equal $Run.started.Count 3 'the started programs'
}

Test-Case 'a folder that had no application is left without one' {
	New-Desk @{ 'new.exe' = 'fresh' }
	$Run = Invoke-Failing 'ends' 2000
	Assert-Equal @($Run.code, $Run.said) @(1, 'SWAP_ERROR:Rollback could not start either canonical or recovery driver')
	Assert-Equal $Run.started @('App.exe=fresh') 'nothing to go back to is tried'
	Assert-Equal $World.Slept @() 'nor waited for'
}

Test-Case 'a restore the disk refuses is tried three times' {
	New-Desk
	[Disk]::Refuse('replace', '.republish.exe', 2, 'held')
	$Run = Invoke-Failing 'ends', 'ready' 2000
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe=old') 'the started programs'
	Assert-Equal @($Run.log[0], $Run.log[1]) @('rollback-restore-0:Exception calling "Replace" with "4" argument(s): "held"',
		'rollback-restore-1:Exception calling "Replace" with "4" argument(s): "held"') 'the log'
	Assert-Equal $World.Slept @(50, 50, 700) 'the waits'
}

Test-Case 'the recovery copy starts when the old version cannot be put back' {
	New-Desk
	[Disk]::Refuse('replace', '.republish.exe', -1, 'held')
	$Run = Invoke-Failing 'ends', 'ready ends' 2000
	Assert-Equal $World.Slept @(50, 50) 'no wait after the last attempt, nor a trial of a program that hands over'
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe.<token>.recovery.exe=old') 'the started programs'
	Assert-Equal $Run.log[-2] 'rollback-recovery:App.exe.<token>.recovery.exe' 'the log'
	Assert-Equal $Run.said 'SWAP_ERROR:Driver exited before boot-ready' 'the first failure is the one told'
	Assert-Equal ($Run.folder -match '^App\.exe=fresh .*recovery\.exe=old App\.exe\.<token>\.recovery\.exe\.claim=App\.exe\|App\.exe\.<token>\.republish\.exe App\.exe\.<token>\.republish\.exe=old ') $true "it finds what it must put back: $($Run.folder)"
}

Test-Case 'the recovery copy starts when the old version is back but silent' {
	New-Desk
	$Run = Invoke-Failing 'ends', 'silent', 'ready'
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe=old', 'App.exe.<token>.recovery.exe=old') 'the started programs'
	Assert-Equal ($Run.log -ccontains 'rollback-relaunch:Driver boot-ready timeout') $true 'the log'
	Assert-Equal ([Program]::All[2].Folder -match 'republish\.exe=old') $true 'a copy to put back is made again'
	Assert-Equal ([Program]::All[2].Calls) @('handle') 'it is not watched to its end'
}

Test-Case 'the recovery copy is tried three times, then all is told lost' {
	New-Desk
	$Run = Invoke-Failing 'ends'
	Assert-Equal @($Run.code, $Run.said) @(1, 'SWAP_ERROR:Rollback could not start either canonical or recovery driver')
	Assert-Equal $Run.started.Count 5 'the new version, the old one, and three times its copy'
	Assert-Equal @($Run.log | Where-Object { $_ -match '^rollback-recovery-' }) @(0, 1, 2 | ForEach-Object {
			"rollback-recovery-${_}:Canonical driver did not acknowledge recovery handoff" }) 'the log'
	Assert-Equal $World.Slept @(50, 50) 'the waits'
}

Test-Case 'the backup serves when the prepared copy is gone' {
	New-Desk
	$World.Programs = @('ends', 'ready')
	$Real = ${function:Start-Process}
	${function:Start-Process} = {
		param([string]$FilePath, [switch]$PassThru)
		[System.IO.Directory]::GetFiles($World.Folder, '*.republish.exe') | ForEach-Object { [System.IO.File]::Delete($_) }
		& $Real $FilePath -PassThru:$PassThru
	}
	try { $Run = Invoke-Swap } finally { ${function:Start-Process} = $Real }
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe=old') 'the started programs'
	Assert-Equal ([Program]::All[1].Folder -match '\.bak=') $false 'the backup itself was put back'
}

Test-Case 'with no copy left, the failure is told without waiting' {
	New-Desk
	$World.Programs = @('ends')
	$Real = ${function:Start-Process}
	${function:Start-Process} = {
		param([string]$FilePath, [switch]$PassThru)
		[System.IO.Directory]::GetFiles($World.Folder) | Where-Object { $_ -match 'republish|recovery\.exe$|\.bak$' } | ForEach-Object { [System.IO.File]::Delete($_) }
		& $Real $FilePath -PassThru:$PassThru
	}
	try { $Run = Invoke-Swap } finally { ${function:Start-Process} = $Real }
	Assert-Equal $Run.said 'SWAP_ERROR:Rollback could not start either canonical or recovery driver'
	Assert-Equal @($Run.started.Count, $World.Slept.Count) @(1, 0) 'the programs and the waits'
}

Test-Case 'a program that cannot be started at all is a failure like another' {
	New-Desk
	$Run = Invoke-Failing 'refused', 'ready' 2000
	Assert-Equal @($Run.code, $Run.said) @(1, 'SWAP_ERROR:The program was blocked.')
	Assert-Equal $Run.started @('App.exe=fresh', 'App.exe=old') 'the started programs'
}

Test-Case 'files that cannot be deleted after a restore are named' {
	$Asked = [ordered]@{ '.claim' = 'rollback-claim-cleanup'; '.bak' = 'rollback-bak-cleanup'; '.recovery.exe' = 'rollback-recovery-cleanup' }
	foreach ($Ending in $Asked.Keys) {
		New-Desk
		[Disk]::Refuse('delete', $Ending, -1, 'held')
		$Run = Invoke-Failing 'ends', 'ready' 2000
		Assert-Equal ($Run.log -ccontains ($Asked[$Ending] + ':Exception calling "Delete" with "1" argument(s): "held"')) $true "the log with $Ending held: $($Run.log -join ' / ')"
	}
}

Complete-Test
