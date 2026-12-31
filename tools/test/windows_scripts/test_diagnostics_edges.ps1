# tools/test/windows_scripts/test_diagnostics_edges.ps1

# ==============================================================================
# MODULE: A Diagnostic at the Edge of Its Rules
# DESCRIPTION:
# ergopti_diagnostics.ps1 over names that differ by their case, files written in
# another encoding, a rule that is missing and a Windows that only writes its
# refusals; and that no file stays open, which would hold it from the app.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic_observed.ps1')

<#
.SYNOPSIS
Gives a key of a dictionary the same name in capitals, its value kept.
#>
function Set-Capital([Collections.IDictionary]$Of, [string]$Key) { $Value = $Of[$Key]; $Of.Remove($Key); $Of[$Key.ToUpperInvariant()] = $Value }

Test-Case 'what the app observed is named exactly' {
	New-Observed; Assert-Equal (Start-Collector).code 0
	foreach ($Change in { Set-Capital $Sent 'schema_version' }, { Set-Capital $Row 'status' }, { Set-Capital $Values 'live_identity' }) {
		New-Observed $Change
		$Run = Start-Collector
		Assert-Equal @($Run.code, $Run.files.ContainsKey('resident-observations.json')) @(1, $false) "$Change"
	}
}

Test-Case 'a server the app does not own is told' {
	New-Observed { $Values.managed_owner_present = 0; $Values.live_identity = 0 }
	$Run = Start-Collector
	Assert-Equal @($Run.code, (Read-Json $Run.files['resident-observations.json']).rows[0].values) @(0, @{ managed_owner_present = 0; live_identity = 0; identity_handle_debt = 0 })
}

Test-Case 'an error is one closed word, whatever stands beside it' {
	New-Observed { $Row.errors = @([ordered]@{ native_status = 5 }) }; Assert-Equal (Start-Collector).code 0
	New-Observed { $Row.errors = @([ordered]@{ native_status = 5; path = 'C:\me' }) }; Assert-Equal (Start-Collector).code 1
}

Test-Case 'a contract without its time limit is refused, not taken for one that ran out' {
	New-Session
	$Rules = $World.Rules; $Rules.Remove('deadline_ms')
	Write-Fixture "$($World.Parts)/contract.json" ($Rules | ConvertTo-Json -Depth 6)
	$Run = Start-Collector
	Assert-Equal @(($Run.said -match 'deadline_ms' -or $Run.code -eq 1), $Run.zip.Contains('synthetic-window.png'), $Run.rows['physical_text'].status) @($true, $false, 'UNRUN')
}

Test-Case 'a request is read in the encoding it says, and refused when it is not text' {
	foreach ($Encoding in [System.Text.UTF8Encoding]::new($true), [System.Text.UnicodeEncoding]::new($false, $true)) {
		New-Session; $File = "$($World.Session)/request.json"
		[System.IO.File]::WriteAllText($File, [System.IO.File]::ReadAllText($File), $Encoding)
		$Run = Start-Collector
		Assert-Equal @($Run.said, $Run.code) @('', 0) $Encoding.WebName
	}
	foreach ($Mark in @(), @(0xEF, 0xBB, 0xBF)) {
		New-Session @{ receiver_title = 'MARK' }; $File = "$($World.Session)/request.json"
		$Bytes = [System.IO.File]::ReadAllBytes($File)
		$Bytes[[System.Text.Encoding]::Latin1.GetString($Bytes).IndexOf('MARK', [System.StringComparison]::Ordinal)] = 0xFF
		[System.IO.File]::WriteAllBytes($File, [byte[]]($Mark + $Bytes))
		Assert-Equal @(((Start-Collector).said -ne ''), @([Host]::Told)) @($true, @()) "and no window is shown, after a mark of $($Mark.Count) bytes"
	}
}

Test-Case 'the app is told that the collection has begun' {
	New-Session; $World.Early = $null
	$World.Meanwhile = { param($Wait) if ($Wait -eq 10 -and -not $World.Early) { $World.Early = [System.IO.File]::ReadAllText("$($World.Session)/progress.json") } }
	[void](Start-Collector)
	$Early = Read-Json $World.Early
	Assert-Equal @($Early.phase, $Early.completed) @('collecting', 2)
}

Test-Case 'no file stays open' {
	$Held = { @([System.IO.Directory]::GetFiles('/proc/self/fd') | ForEach-Object { [string][System.IO.File]::ResolveLinkTarget($_, $false) } | Where-Object { $_.Contains($World.Folder) }) }
	New-Session; Write-Fixture "$($World.Session)/physical.json" ('"' + ('x' * $World.Rules.max_output_bytes) + '"')
	# A collected stream closes its file: that would hide one the script forgot.
	Assert-Equal ([System.GC]::TryStartNoGCRegion(200MB)) $true
	try { $Run = Start-Collector; Assert-Equal @(& $Held) @() }
	finally { if ([System.Runtime.GCSettings]::LatencyMode -eq 'NoGCRegion') { [System.GC]::EndNoGCRegion() } }
	Assert-Equal $Run.code 1 'an answer too long to be one'
}

Test-Case 'a control file Windows only writes a refusal for is said' {
	function Remove-Item([string]$LiteralPath) { if ($LiteralPath.EndsWith('request.json')) { Write-Error 'It is in use.'; return }; Microsoft.PowerShell.Management\Remove-Item -LiteralPath $LiteralPath }
	New-Session
	$Run = Start-Collector
	Assert-Equal @((Get-Says $Run 'cleanup'), $Run.rows.cleanup.receipt.operations_unfinished[0]) @('FAIL automatic owned_cleanup_debt', @{ operation = 'control_file'; name = 'request.json' })
}

Complete-Test
