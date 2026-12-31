# tools/test/windows_scripts/test_diagnostics_refusals.ps1

# ==============================================================================
# MODULE: What a Diagnostic Refuses to Collect
# DESCRIPTION:
# ergopti_diagnostics.ps1 over sessions that are not its own, inputs that are not
# the closed technical ones, and files changed behind its back: nothing foreign
# is overwritten or archived, and a refusal is said without its details.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
$Error1 = 'collector_error'
$Code = -2146233087
$Edit = { param($Name, $Change) $Path = "$($World.Session)/$Name"; $Value = Read-Json ([System.IO.File]::ReadAllText($Path)); foreach ($Key in $Change.Keys) { $Value[$Key] = $Change[$Key] }; Write-Fixture $Path ($Value | ConvertTo-Json -Depth 8) }

<#
.SYNOPSIS
Requires a run to end as a failure that is archived and says only that it failed.
#>
function Assert-Failed($Run, [string]$What) {
	Assert-Equal @($Run.code, $Run.said, $Run.progress.phase, (Read-Json $Run.files['failure.json'])) @(1, '', 'failed', @{ schema_version = 1; session_id = $World.Id; reason = $Error1; error_code = $Code }) $What
	Assert-Equal @($Run.zip.Contains('failure.json'), $Run.rows.Count, $Run.files['summary.md'].Contains("granted by collection.`n`nCollection failed: collector_error (HRESULT $Code). Review failure.json before using any partial evidence.`n`n")) @($true, 14, $true) $What
}

Test-Case 'only a session folder of its own is opened' {
	foreach ($Id in ('ergopti-diagnostic-' + ('0' * 31)), ('ergopti-diagnostic-' + ('0' * 33)), ('ergopti-diagnostic-' + ('A' * 32)), ('x' + 'ergopti-diagnostic-' + ('0' * 32))) { New-Session @{} @{} $Id; $Run = Start-Collector; Assert-Equal @($Run.said, $Run.files.Count, $Run.zip.Count) @('Invalid diagnostic session identity.', 2, 0) }
	New-Session; $Real = $World.Session
	$World.Session = "$($World.Folder)/ergopti-diagnostic-$('0' * 32)"
	Assert-Equal (Start-Collector).said 'Missing owned diagnostic session.'
	Write-Fixture $World.Session 'a file'
	Assert-Equal (Start-Collector).said 'Missing owned diagnostic session.'
	[System.IO.File]::Delete($World.Session)
	[void][System.IO.Directory]::CreateSymbolicLink($World.Session, $Real)
	Assert-Equal (Start-Collector).said 'Reparse session refused.'
}

Test-Case 'a request or a contract of another version is refused' {
	New-Session @{ schema_version = 2 }; Assert-Equal (Start-Collector).said 'Unsupported collection contract.'
	New-Session @{} @{ schema_version = 2 }; Assert-Equal (Start-Collector).said 'Unsupported collection contract.'
	foreach ($Path in { "$($World.Session)/request.json" }, { "$($World.Parts)/contract.json" }) {
		foreach ($Extra in 0, 1) { New-Session; $File = & $Path; Write-Fixture $File ([System.IO.File]::ReadAllText($File).PadRight(262144 + $Extra)); Assert-Equal (Start-Collector).said @('', 'Diagnostic input limit exceeded.')[$Extra] }
	}
}

Test-Case 'anything but the closed technical fields is refused' {
	foreach ($Change in @{ redaction_verified = $false }, @{ compiled = 2 }, @{ evidence_origin = 'other' }, @{ evidence_origin = 'worker_control' }, @{ version = 'C:\me' }, @{ version = '1.2' }, @{ version = '1.2.3-' + ('a' * 95) }, @{ source_sha = 'abcdef' }, @{ source_sha = 'ABCDEF0' }, @{ architecture = 'arm' }, @{ runtime = '2.0' }, @{ runtime = 'v2.0.1' }) {
		New-Session $Change
		$Run = Start-Collector
		Assert-Failed $Run (Format-Value $Change)
		Assert-Equal @((Get-Says $Run 'redaction', 'components', 'cleanup'), $Run.rows.redaction.error_code) @(@('FAIL automatic collector_error', 'UNRUN unexecuted collector_did_not_execute', 'PASS automatic owned_window_and_control_files_retired'), $Code)
		$Manifest = Read-Json $Run.files['manifest.json']
		foreach ($Name in 'started_at', 'ended_at') { Assert-Equal ($Manifest[$Name] -cmatch '^at \d{4}-') $true; $Manifest.Remove($Name) }
		Assert-Equal $Manifest @{ schema_version = 1; session_id = $World.Id; build_kind = 'unverified_input'; identity_status = 'FAIL'; version = $null; source_sha = $null; architecture = $null; windows = [System.Environment]::OSVersion.Version.ToString(); runtime = $null; components = @(); qualified_production = $false; physical_qualified = $false } 'and none of it is kept'
	}
	foreach ($Change in @{ version = 'local' }, @{ version = 'v1.2.3-rc.1' }, @{ version = '1.2.3-' + ('a' * 94) }, @{ source_sha = 'unknown' }, @{ source_sha = 'a' * 40 }, @{ architecture = 'x86' }) { New-Session $Change; Assert-Equal (Start-Collector).code 0 (Format-Value $Change) }
}

Test-Case 'a component that is unknown, named twice or absent is refused' {
	foreach ($Change in { $_[0].id = 'other' }, { $_[1].id = 'driver' }, { $_[5].path = '/absent' }) {
		New-Session; $World.Request.components | ForEach-Object -Begin { $All = @() } -Process { $All += $_ } -End { , $All | ForEach-Object $Change }
		Write-Fixture "$($World.Session)/request.json" ($World.Request | ConvertTo-Json -Depth 8)
		$Run = Start-Collector
		Assert-Equal @($Run.code, $Run.rows.components.status, $Run.rows.components.reason, ($Run.rows.components.error_code -ne 0), $Run.rows.component_stability.status, $Run.files.ContainsKey('failure.json')) @(1, 'FAIL', $Error1, $true, 'UNRUN', $true) "$Change"
	}
}

Test-Case 'a check the shared list does not name is refused' {
	$Checks = @(($SharedContract | Microsoft.PowerShell.Utility\ConvertFrom-Json).checks | Where-Object { $_ -ne 'ai' })
	New-Session @{} @{ checks = $Checks }
	$Run = Start-Collector
	Assert-Equal @($Run.code, $Run.rows.Count, $Run.rows.Contains('ai'), $Run.files.ContainsKey('failure.json')) @(1, 13, $false, $true)
}

Test-Case 'an answer of the user that is not one is refused' {
	foreach ($Change in @{ session_id = 'other' }, @{ physical_text = 'UNRUN' }, @{ physical_text = 'pass' }, @{ physical_display = '' }) { New-Session; & $Edit 'physical.json' $Change; $Run = Start-Collector; Assert-Failed $Run (Format-Value $Change); Assert-Equal @($Run.rows.physical_display.reason, $Run.files.ContainsKey('physical.json')) @('collector_did_not_execute', $false) }
}

Test-Case 'a file it did not write is never written over' {
	foreach ($Name in 'manifest.json', 'results.json', 'summary.md') { New-Session; Write-Fixture "$($World.Session)/$Name" 'mine'; $Run = Start-Collector; Assert-Equal @($Run.said, $Run.files[$Name], $Run.zip.Count) @('Foreign diagnostic output refused.', 'mine', 0) $Name }
	New-Session; [Host]::Taken = 'results.json'
	$Run = Start-Collector
	Assert-Equal @(($Run.said -match 'already exists'), $Run.files['results.json'], $Run.zip.Count) @($true, 'foreign', 0) 'nor one that came in between'
	New-Session; Write-Fixture "$($World.Session)/synthetic-window.png" 'mine'
	$Run = Start-Collector
	Assert-Equal @($Run.rows.native_render.status, $Run.files['synthetic-window.png'], $Run.zip.Contains('synthetic-window.png'), $Run.code) @('FAIL', 'mine', $false, 0) 'and it is not archived'
	New-Session; Write-Fixture $World.Archive 'mine'; $Archive = $World.Archive; $World.Archive = '/absent'
	Assert-Equal @((Start-Collector).said, [System.IO.File]::ReadAllText($Archive), [System.IO.File]::Exists("$Archive.partial")) @('Existing archive refused.', 'mine', $false)
	$Say = { New-Session; $World.Meanwhile = $World.Change; [System.IO.File]::Delete("$($World.Session)/physical.json"); $Run = Start-Collector; @(($Run.said -ne ''), $Run.zip.Count) }
	foreach ($Change in { Write-Fixture "$($World.Session)/progress.json" 'mine' }, { $Path = "$($World.Session)/progress.json"; Write-Fixture $Path ([System.IO.File]::ReadAllText($Path).Replace('PASS', 'FAIL')) }, { [Host]::Identities['progress.json'] = 1, 2, 4 }, { [Host]::Identities['progress.json'] = 1, 1, 3 }, { [Host]::Identities['progress.json'] = 9, 2, 3 }) { $World.Change = $Change; Assert-Equal (& $Say) @($true, 0) "$Change" }
}

Test-Case 'what is wrong at the very end is said by the script itself' {
	New-Session; [System.IO.File]::Delete("$($World.Session)/physical.json")
	$World.Meanwhile = { param($Wait) if ($Wait -eq 100) { Write-Fixture "$($World.Session)/manifest.json" 'mine'; Write-Fixture "$($World.Session)/cancel" '' } }
	Assert-Equal (Start-Collector).said 'Foreign diagnostic output refused.'
	New-Session; $World.Meanwhile = { Write-Fixture "$($World.Session)/progress.json" 'mine' }
	Assert-Equal (Start-Collector).said 'Duplicate collection result.' 'a check that was said is not said again'
	New-Session @{} @{ checks = @(($SharedContract | Microsoft.PowerShell.Utility\ConvertFrom-Json).checks | Where-Object { $_ -ne 'cleanup' }) }
	Assert-Equal (Start-Collector).said 'Invalid collection result.'
}

Test-Case 'a file the app is reading is waited for' {
	foreach ($Row in @(32, 200, $true, 200), @(33, 1, $true, 1), @(32, 201, $false, 201), @(5, 1, $false, 1)) {
		New-Session; [Host]::Busy = 'progress.json'; [Host]::BusyCode = $Row[0]; [Host]::BusyFor = $Row[1]
		$Run = Start-Collector
		Assert-Equal @(($Run.said -eq '' -and $Run.code -eq 0), @([Host]::Told | Where-Object { $_ -eq 'busy' }).Count) @($Row[2], $Row[3]) "code $($Row[0]), $($Row[1]) times"
	}
}

<#
.SYNOPSIS
Requires the archive to be refused with these words, the parts of it kept and said.
#>
function Assert-Unarchived([string]$Said, [string]$What) {
	$Run = Start-Collector
	Assert-Equal @($Run.said, $Run.out, $Run.zip.Count, (Read-Json $Run.files['archive-error.json'])) @($Said, $null, 0, @{ schema_version = 1; session_id = $World.Id; reason = 'archive_creation_failed'; error_code = $Code; partial_retained = [System.IO.File]::Exists("$($World.Archive).partial") }) $What
	Assert-Equal ([System.IO.File]::Exists("$($World.Archive).partial")) $true
}

Test-Case 'only what this run wrote enters the archive' {
	$Picture = { "$($World.Session)/synthetic-window.png" }
	$Late = { New-Session; [System.IO.File]::Delete("$($World.Session)/physical.json"); $World.Meanwhile = { param($Wait) if ($Wait -eq 100) { & $World.Change; Write-Fixture "$($World.Session)/cancel" '' } } }
	foreach ($Change in { Write-Fixture (& $Picture) 'png 640x220?' }, { Write-Fixture (& $Picture) 'png' }, { [Host]::Identities['synthetic-window.png'] = 1, 2, 4 }) { $World.Change = $Change; & $Late; Assert-Unarchived 'Diagnostic evidence changed after production.' "$Change" }
	$World.Change = { [System.IO.File]::Move((& $Picture), "$($World.Folder)/moved"); [void][System.IO.File]::CreateSymbolicLink((& $Picture), "$($World.Folder)/moved") }; & $Late
	Assert-Unarchived 'Unsafe evidence file refused.' 'a link'
	New-Session; $Largest = [System.Linq.Enumerable]::Max([long[]]@([System.IO.FileInfo]::new("$($World.Parts)/driver").Length, (Start-Collector).files['results.json'].Length))
	New-Session @{} @{ max_evidence_file_bytes = $Largest }; Assert-Equal (Start-Collector).said '' 'exactly the most allowed'
	New-Session @{} @{ max_evidence_file_bytes = $Largest - 1 }; Assert-Unarchived 'Unsafe evidence file refused.' 'one byte more'
	New-Session @{} @{ max_archive_bytes = 10 }; Assert-Unarchived 'Diagnostic archive exceeds its bound.' 'the archive'
	New-Session @{} @{ max_output_bytes = 100 }; Assert-Equal @((Start-Collector).said, [System.IO.File]::Exists($World.Archive)) @('Diagnostic payload limit exceeded.', $false)
}

Test-Case 'the archive and an output may be exactly as large as allowed' {
	New-Session; [void](Start-Collector)
	$Zip = [System.IO.FileInfo]::new($World.Archive).Length
	New-Session @{} @{ max_archive_bytes = $Zip + 200 }; Assert-Equal (Start-Collector).said ''
	New-Session; $Run = Start-Collector
	$Most = @($Run.files.Values | ForEach-Object { [System.Text.Encoding]::UTF8.GetByteCount($_) } | Sort-Object)[-1]
	New-Session @{} @{ max_output_bytes = $Most }; Assert-Equal (Start-Collector).said ''
	New-Session @{} @{ max_output_bytes = $Most - 1 }; Assert-Equal (Start-Collector).said 'Diagnostic payload limit exceeded.'
}

Test-Case 'a control file that cannot be removed is said' {
	$Names = 'request.json', 'cancel', 'physical.json', 'uia-target.json', 'request.json.tmp', 'cancel.tmp', 'physical.json.tmp', 'uia-target.json.tmp'
	New-Session; foreach ($Name in $Names[4..6]) { Write-Fixture "$($World.Session)/$Name" '' }
	$Run = Start-Collector
	Assert-Equal @($Run.files.Keys | Where-Object { $_ -in $Names }) @()
	New-Session; $World.Stuck = 'request.json'
	$Run = Start-Collector
	Assert-Equal @((Get-Says $Run 'cleanup'), $Run.rows.cleanup.receipt.errors, $Run.rows.cleanup.receipt.operations_unfinished[0], $Run.rows.cleanup.receipt.operations_unfinished.Count) @('FAIL automatic owned_cleanup_debt', @(@{ operation = 'control_file_retirement'; error_code = $Code }), @{ operation = 'control_file'; name = 'request.json' }, 2)
}

# A size or a moment of a file that no case can choose otherwise.
function Get-Item([string]$LiteralPath) {
	if ($World.OnItem) { $Said = & $World.OnItem $LiteralPath; if ($null -ne $Said) { return $Said } }
	return Microsoft.PowerShell.Management\Get-Item -LiteralPath $LiteralPath
}

Test-Case 'an archive may weigh all it is allowed, and not one byte more' {
	foreach ($Row in @(5000, ''), @(5001, 'Diagnostic archive exceeds its bound.')) {
		New-Session @{} @{ max_archive_bytes = 5000 }
		$World.Weight = $Row[0]; $World.OnItem = { param($Path) if ($Path.EndsWith('.partial')) { [pscustomobject]@{ Length = $World.Weight } } }
		Assert-Equal (Start-Collector).said $Row[1] "$($Row[0]) bytes"
	}
	$World.OnItem = $null
}

Test-Case 'a check that was said is not said again when what follows it fails' {
	New-Session
	$World.OnItem = { param($Path) if ($Path.EndsWith('native_manifest')) { Write-Fixture "$($World.Session)/manifest.json" 'mine' } }
	$Run = Start-Collector
	$World.OnItem = $null
	Assert-Equal @($Run.rows.components.status, (Read-Json $Run.files['failure.json']).reason, $Run.files['manifest.json']) @('PASS', $Error1, 'mine')
}

Test-Case 'an answer too long to be read is let go' {
	New-Session; [void](Start-Collector)
	New-Session; Write-Fixture "$($World.Session)/physical.json" ' '.PadRight($World.Rules.max_output_bytes + 1)
	$Run = Start-Collector
	Assert-Equal @($Run.code, [Host]::Files, $Run.files.ContainsKey('physical.json')) @(1, 0, $false)
}

Test-Case 'the app is told a failure even when no archive can be made' {
	New-Session @{ version = '1.2' }; Write-Fixture $World.Archive 'mine'; $World.Archive = '/absent'
	$Run = Start-Collector
	Assert-Equal @($Run.said, $Run.progress.phase) @('Existing archive refused.', 'failed')
}

Test-Case 'a contract that misses a part is refused, and is not guessed' {
	New-Session
	$World.Rules.Remove('deadline_ms'); Write-Fixture "$($World.Parts)/contract.json" ($World.Rules | ConvertTo-Json -Depth 6)
	$Run = Start-Collector
	Assert-Equal @($Run.code, $Run.rows.components.status) @(1, 'FAIL')
}

Test-Case 'every check is said, wherever the clean-up stands in the list' {
	New-Session @{ version = '1.2' } @{ checks = @('cleanup') + @(($SharedContract | Microsoft.PowerShell.Utility\ConvertFrom-Json).checks | Where-Object { $_ -ne 'cleanup' }) }
	Assert-Failed (Start-Collector) 'the clean-up first'
}

Complete-Test
