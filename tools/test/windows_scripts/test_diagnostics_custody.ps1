# tools/test/windows_scripts/test_diagnostics_custody.ps1

# ==============================================================================
# MODULE: A Diagnostic Whose Files Are Changed Meanwhile
# DESCRIPTION:
# ergopti_diagnostics.ps1 while something else writes in its session: the failure
# that is said is the first one, and what was already known is kept.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
$World.AtComponent = $null
function Get-Item([string]$LiteralPath) {
	if ($World.AtComponent -and $LiteralPath.StartsWith($World.Parts)) { $Do = $World.AtComponent; $World.AtComponent = $null; & $Do }
	$Item = Microsoft.PowerShell.Management\Get-Item -LiteralPath $LiteralPath
	if ($LiteralPath.EndsWith('.zip.partial')) { return @{ Length = $World.Size } }
	return $Item
}
$World.Size = 1

# First: the library is loaded once for the whole process.
Test-Case 'the library that names a file is loaded once' {
	New-Session; [void](Start-Collector)
	Assert-Equal @([Host]::Told | Where-Object { $_.EndsWith('file_identity.dll') }).Count 1
}

Test-Case 'a progress somebody else wrote is said as such' {
	New-Session; [System.IO.File]::Delete("$($World.Session)/physical.json")
	$World.Meanwhile = { param($Wait) if ($Wait -eq 100) { Write-Fixture "$($World.Session)/progress.json" 'mine'; Write-Fixture "$($World.Session)/cancel" '' } }
	$Run = Start-Collector
	Assert-Equal @($Run.said, $Run.files['progress.json'], $Run.zip.Count) @('Foreign diagnostic output refused.', 'mine', 0)
}

Test-Case 'a failure is told once, with what was known before it' {
	New-Session; $World.AtComponent = { Write-Fixture "$($World.Session)/manifest.json" 'mine' }
	$Run = Start-Collector
	Assert-Equal @($Run.said, $Run.files.ContainsKey('failure.json'), $Run.files['manifest.json'], $Run.rows.components.status) @('Foreign diagnostic output refused.', $true, 'mine', 'PASS')
}

Test-Case 'the app can read the version, the parts and the phase as soon as they are known' {
	New-Session; $World.First = $null; $World.AtComponent = { $World.First = Read-Json ([System.IO.File]::ReadAllText("$($World.Session)/manifest.json")) }
	$World.Then = $null; $World.Closed = $null
	[System.IO.File]::Delete("$($World.Session)/physical.json")
	$World.Meanwhile = { param($Wait)
		if (-not $World.Then) { $World.Then = @('manifest.json', 'progress.json' | ForEach-Object { Read-Json ([System.IO.File]::ReadAllText("$($World.Session)/$_")) }) }
		if ($Wait -eq 100) { $World.Closed = [Host]::Told.Contains('window let go'); Write-Fixture "$($World.Session)/cancel" '' }
	}
	[void](Start-Collector)
	Assert-Equal @($World.First.version, $World.First.components, $World.Then[0].components.Count, $World.Then[1].schema_version) @('1.2.3', @(), $World.Rules.component_ids.Count, 1)
	Assert-Equal $World.Closed $true 'the window is gone before the user is asked anything'
	New-Session @{ redaction_verified = $false }; Write-Fixture $World.Archive 'mine'; $World.Archive = '/absent'
	$Run = Start-Collector
	Assert-Equal @($Run.said, $Run.progress.phase) @('Existing archive refused.', 'failed')
}

Test-Case 'a part that changed is a finding, not an error of the check' {
	New-Session; $World.Meanwhile = { Write-Fixture "$($World.Parts)/driver" 'other' }
	$Row = (Start-Collector).rows.component_stability
	Assert-Equal @($Row.status, $Row.reason, $Row.error_code) @('FAIL', 'component_changed_during_collection', 0)
}

Test-Case 'what was not measured took no time' {
	New-Session; $Run = Start-Collector
	Assert-Equal @('redaction', 'hotstrings', 'ai', 'physical_text', 'cleanup' | ForEach-Object { $Run.rows[$_].duration_ms }) @(0, 0, 0, 0, 0)
}

Test-Case 'the time limit is reached at its very millisecond' {
	New-Session @{} @{ deadline_ms = 220 }; [System.IO.File]::Delete("$($World.Session)/physical.json")
	Assert-Equal @((Start-Collector).code, [Host]::Now) @(0, 220)
}

Test-Case 'an answer taken back before it is read is no answer' {
	function Test-Path([string]$LiteralPath, [string]$PathType = 'Any') {
		$There = Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType $PathType
		if ($There -and $LiteralPath.EndsWith('physical.json')) { [System.IO.File]::Delete($LiteralPath) }
		return $There
	}
	New-Session; $Run = Start-Collector
	Assert-Equal @($Run.code, (Get-Says $Run 'physical_text', 'physical_display')) @(0, @('UNRUN physical physical_step_not_executed', 'UNRUN physical physical_step_not_executed'))
}

Test-Case 'a contract that does not know a word of the collector ends it' {
	$Lacks = { param($Key, $Word) @{ $Key = @($World.Rules[$Key] | Where-Object { $_ -cne $Word }) } }
	New-Session
	foreach ($Row in @('checks', 'cleanup'), @('statuses', 'UNRUN'), @('evidence_classes', 'unexecuted')) {
		New-Session @{} (& $Lacks $Row[0] $Row[1])
		if ($Row[1] -ne 'cleanup') { Write-Fixture "$($World.Session)/cancel" '' }
		$Run = Start-Collector
		Assert-Equal @($Run.said, $Run.zip.Count) @('Invalid collection result.', 0) "$Row"
	}
}

Test-Case 'the order of the checks changes nothing' {
	New-Session; $Checks = @($World.Rules.checks)
	New-Session @{} @{ checks = @('cleanup') + @($Checks | Where-Object { $_ -ne 'cleanup' }) }; Write-Fixture "$($World.Session)/cancel" ''
	$Run = Start-Collector
	Assert-Equal @($Run.said, $Run.rows.Count, (Get-Says $Run 'native_render')) @('', $Checks.Count, 'UNRUN unexecuted collector_did_not_execute')
}

Test-Case 'a window that could not be made has nothing to close' {
	function New-Object([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)]$ArgumentList) {
		if ($TypeName -eq 'Windows.Forms.Form') { throw 'No window.' }
		Microsoft.PowerShell.Utility\New-Object -TypeName $TypeName -ArgumentList $ArgumentList
	}
	New-Session; $Run = Start-Collector
	Assert-Equal @($Run.code, $Run.rows.native_uia.status, $Run.rows.cleanup.status) @(0, 'FAIL', 'PASS')
}

Test-Case 'the first number of a process and of a clock is one, never zero' {
	foreach ($Row in @(1, 1, 0), @(0, 1, 1), @(1, 0, 1)) {
		$Owner = @{ pid = $Row[0]; created_filetime = $Row[1]; mutex = 'exempt'; mutex_handle_retained = 0; dispatcher_started = 0; native_started = 0; native_quarantined = 0 }
		New-Session @{ input_owner = $Owner }
		[Host]::Id = $Row[0]; [Host]::Started = [System.DateTime]::FromFileTimeUtc($Row[1])
		Assert-Equal (Start-Collector).code $Row[2] "process $($Row[0]) started at $($Row[1])"
	}
}

Test-Case 'what the other process says is kept sixteen levels deep' {
	New-Session; [Host]::Output = '{"ok":true,"deep":' + ('{"a":' * 20) + '1' + ('}' * 20) + '}'
	$Text = (Start-Collector 3>$null).files['results.json']
	Assert-Equal @($Text.Contains('{"a":' * 13), $Text.Contains('{"a":' * 14)) @($true, $false) $Text
}

Test-Case 'an archive is exactly as large as allowed, or refused' {
	foreach ($More in 0, 1) {
		New-Session; $World.Size = $World.Rules.max_archive_bytes + $More
		Assert-Equal (Start-Collector).said @('', 'Diagnostic archive exceeds its bound.')[$More]
	}
	$World.Size = 1
}

Complete-Test
