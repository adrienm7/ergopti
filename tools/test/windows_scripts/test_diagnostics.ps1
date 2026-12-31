# tools/test/windows_scripts/test_diagnostics.ps1

# ==============================================================================
# MODULE: The Diagnostic Archive a User Sends
# DESCRIPTION:
# ergopti_diagnostics.ps1 run whole over a session in memory, read back from its
# archive: what each check says, what the window and the other process are given,
# and that everything the script opened is let go.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
$Native = 'native_uia', 'native_render'
$Failed = 'FAIL native_synthetic native_probe_error'

Test-Case 'a session gives one archive that says all it did' {
	New-Session
	$Run = Start-Collector
	Assert-Equal @($Run.code, $Run.said, @($Run.files.Keys | Sort-Object)) @(0, '', @('manifest.json', 'progress.json', 'results.json', 'summary.md', 'synthetic-window.png')) 'what is left; the control files hold paths'
	Assert-Equal @($Run.rows.Keys) @('redaction', 'components', 'native_uia', 'native_render', 'hotstrings', 'ai', 'capture_replay', 'callbacks', 'fifo', 'modifiers', 'physical_text', 'physical_display', 'component_stability', 'cleanup')
	$Unrun = 'UNRUN unexecuted native_collector_not_implemented'
	$Says = @('PASS automatic closed_technical_projection', 'PASS automatic component_hashes_and_native_binding_observed', 'PASS native_synthetic owned_synthetic_edit_value', 'PASS native_synthetic synthetic_window_rendered', $Unrun, 'UNRUN unexecuted dedicated_install_start_model_consent_required', $Unrun, $Unrun, $Unrun, $Unrun, 'PASS physical explicit_guided_observation', 'FAIL physical explicit_guided_observation', 'PASS automatic components_unchanged_during_collection', 'PASS automatic owned_window_and_control_files_retired')
	Assert-Equal (Get-Says $Run @($Run.rows.Keys)) $Says
	foreach ($Row in $Run.progress.results) { Assert-Equal @($Row.preconditions, $Row.error_code, $Row.duration_ms) @(@('exact_component_identity', 'owned_session'), 0, $(if ($Row.id -in $Native) { 20 } else { 0 })) $Row.id }
	$Owner = @{ observation = 'UNRUN'; reason = 'host_owner_observation_unavailable'; isolated_input_allowed = $false }
	Assert-Equal @($Run.rows.redaction.receipt, $Run.rows.components.receipt, $Run.rows.native_uia.receipt, $Run.rows.native_render.receipt, $Run.rows.hotstrings.receipt, $Run.rows.modifiers.receipt, $Run.rows.physical_text.receipt) @(@{ raw_logs_exported = $false; personal_data_exported = $false; clipboard_exported = $false }, @{ dll_sha256 = (& $World.Hash "$($World.Parts)/native_owner").ToLowerInvariant(); source_fingerprint_sha256 = 'ab' * 32 }, @{ ok = $true; pattern_id = 10002 }, @{ width = 640; height = 220; dpi = 144; actual_tooltip_qualified = $false; physical_visual_qualified = $false }, $Owner, $Owner, $null)
	Assert-Equal $Run.rows.cleanup.receipt @{ scope = 'owned_window_and_control_files'; window_retired = $true; operations_unfinished = @(@{ operation = 'host_worker_retirement'; state = 'awaiting_host_ack'; pid = $PID; input_free = $true }); errors = @(); user_configuration_touched = $false; clipboard_touched = $false; external_servers_touched = $false }
	$Progress = $Run.progress.Clone(); $Progress.Remove('results')
	Assert-Equal $Progress @{ schema_version = 1; session_id = $World.Id; phase = 'completed'; completed = 14; total = 14; archive_created = $true }
	$Said = $Run.out | ConvertFrom-Json
	Assert-Equal @($Said.schema_version, $Said.session_id, $Said.archive_committed, $Said.bytes, $Said.sha256) @(1, $World.Id, $true, [System.IO.FileInfo]::new($World.Archive).Length, (& $World.Hash $World.Archive).ToLowerInvariant())
	Assert-Equal @($Run.zip.Keys) @('manifest.json', 'results.json', 'summary.md', 'synthetic-window.png')
	foreach ($Name in $Run.zip.Keys) { Assert-Equal $Run.zip[$Name] $Run.files[$Name] $Name }
	Assert-Equal $Run.files['synthetic-window.png'] 'png 640x220!'
	$Results = Read-Json $Run.files['results.json']
	Assert-Equal @($Results.schema_version, $Results.session_id, $Results.results) @(1, $World.Id, $Run.progress.results)
	Assert-Equal ([System.IO.File]::Exists("$($World.Archive).partial")) $false
	$Lines = @(for ($At = 0; $At -lt 14; $At++) { $Part = $Says[$At] -split ' '; "$(@($Run.rows.Keys)[$At]): $($Part[0]) [$($Part[1])] $($Part[2])`n" }) -join ''
	Assert-Equal $Run.files['summary.md'] "# Ergopti Windows diagnostic`n`nSession: $($World.Id)`nEvidence origin: installed_binary`nInstalled binary evidence: True`nNo production or physical cohort qualification is granted by collection.`n`n$Lines`nNext action: attach this local ZIP manually. Review FAIL, SKIP and UNRUN with the maintainer. Isolated native input needs an exclusive owner; AI installation and model download require separate consent. macOS and Linux were not executed here.`n"
	foreach ($Name in 'manifest.json', 'progress.json', 'results.json') { Assert-Equal @($Run.files[$Name].EndsWith("}`n"), $Run.files[$Name].Contains("`r"), $Run.files[$Name].Contains($World.Folder)) @($true, $false, $false) "$Name tells no path" }
}

Test-Case 'the archive says exactly which version it is about' {
	New-Session
	$Before = [System.DateTime]::UtcNow
	$Run = Start-Collector
	$Manifest = Read-Json $Run.files['manifest.json']
	foreach ($Name in 'started_at', 'ended_at') { $At = [System.DateTime]::ParseExact($Manifest[$Name].Substring(3), 'o', $null, 'RoundtripKind'); Assert-Equal @(($At -ge $Before), ($At -le [System.DateTime]::UtcNow), $At.Kind) @($true, $true, [System.DateTimeKind]::Utc) $Name; $Manifest.Remove($Name) }
	Assert-Equal $Manifest @{ schema_version = 1; session_id = $World.Id; build_kind = 'installed_binary'; identity_status = 'PASS'; version = '1.2.3'; source_sha = 'abcdef0'; architecture = 'x64'; windows = [System.Environment]::OSVersion.Version.ToString(); runtime = '2.0.19'; qualified_production = $false; physical_qualified = $false
		components = @($World.Rules.component_ids | ForEach-Object { @{ id = $_; sha256 = (& $World.Hash "$($World.Parts)/$_").ToLowerInvariant(); bytes = [System.IO.FileInfo]::new("$($World.Parts)/$_").Length } }) }
	foreach ($Row in @(0, 'resident_driver', 'interpreted_source'), @(0, 'worker_control', 'worker_control')) {
		New-Session @{ compiled = $Row[0]; evidence_origin = $Row[1] }
		$Run = Start-Collector
		Assert-Equal @($Run.code, (Read-Json $Run.files['manifest.json']).build_kind, $Run.files['summary.md'].Contains("Evidence origin: $($Row[2])`nInstalled binary evidence: False`n")) @(0, $Row[2], $true)
	}
}

Test-Case 'the window and the other process are asked for, then let go' {
	New-Session
	[void](Start-Collector)
	$Forms = 'load System.Windows.Forms, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089'
	$Compression = 'Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089'
	Assert-Equal @([Host]::Told | Where-Object { $_ -notmatch 'file_identity' }) @($Forms, 'load System.Drawing, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b03f5f7f11d50a3a', 'from /net/WPF/UIAutomationClient.dll', 'from /net/WPF/UIAutomationTypes.dll', 'box True True Fill Ergopti 247 abc XYZ 123', 'window Ergopti 247 abc XYZ 123', 'events', 'child held', 'events', 'events', 'child let go', 'drawn 640x220 0,0,640,220', 'picture let go', 'graphics let go', 'window let go', "load System.IO.Compression, $Compression", "load System.IO.Compression.FileSystem, $Compression")
	$Info = [Host]::Info
	Assert-Equal @($Info.FileName, $Info.Arguments, $Info.UseShellExecute, $Info.CreateNoWindow, $Info.RedirectStandardOutput, $Info.RedirectStandardError) @('/windows/System32/WindowsPowerShell/v1.0/powershell.exe', "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File `"$Collector`" -SessionDirectory `"$($World.Session)`" -UiaChild", $false, $true, $true, $true)
	New-Session; [System.IO.File]::Delete("$($World.Session)/physical.json")
	$World.Meanwhile = { param($Wait) if ($Wait -eq 100) { $World.Target = [System.IO.File]::ReadAllText("$($World.Session)/uia-target.json"); $World.Middle = [System.IO.File]::ReadAllText("$($World.Session)/progress.json"); Write-Fixture "$($World.Session)/cancel" '' } }
	[void](Start-Collector)
	Assert-Equal (Read-Json $World.Target) @{ hwnd = 77; owner_pid = $PID; created_filetime = [System.DateTime]::new(2030, 1, 2, 0, 0, 0, [System.DateTimeKind]::Utc).ToFileTimeUtc() }
	$Middle = Read-Json $World.Middle
	Assert-Equal @($Middle.schema_version, $Middle.session_id, $Middle.phase, $Middle.completed, $Middle.total, $Middle.results.Count) @(1, $World.Id, 'guided', 10, 14, 10)
}

Test-Case 'the title of the window is the translated one' {
	$Longest = "$([char]0xe9)" * 256
	foreach ($Title in "Caf$([char]0xe9)", $Longest, '') { New-Session @{ receiver_title = $Title }; $Run = Start-Collector; Assert-Equal @($Run.rows.native_uia.status, [Host]::Told.Contains("window $Title")) @('PASS', $true) }
	foreach ($Title in "${Longest}a", "a$([char]31)", "a$([char]0)") { New-Session @{ receiver_title = $Title }; Assert-Equal (Get-Says (Start-Collector) $Native) @($Failed, $Failed) }
}

Test-Case 'a probe that fails is said, and nothing of it stays' {
	foreach ($Row in @('load', $Failed, $Failed, $false), @('show', $Failed, $Failed, $true), @('start', $Failed, $Failed, $true), @('save', 'PASS native_synthetic owned_synthetic_edit_value', $Failed, $true)) {
		New-Session; [Host]::Fault = $Row[0]
		$Run = Start-Collector
		if ($Row[0] -eq 'load') { Assert-Equal @(($Run.said -match 'load'), $Run.zip.Count) @($true, 0) 'nor can it be archived without its library'; Assert-Equal (Get-Says $Run $Native) @($Failed, $Failed); continue }
		Assert-Equal @((Get-Says $Run $Native), $Run.rows.native_render.error_code, $Run.code, $Run.rows.cleanup.status, $Run.rows.cleanup.receipt.window_retired) @(@($Row[1], $Row[2]), -2146233087, 0, 'PASS', $true) $Row[0]
		Assert-Equal @(@([Host]::Told | Where-Object { $_ -eq 'window let go' }).Count, $Run.rows.native_render.duration_ms) @([int]$Row[3], $(if ($Row[1] -eq $Failed) { 0 } else { 20 }))
		Assert-Equal ([Host]::Told.Contains('picture let go')) ($Row[0] -eq 'save')
	}
	foreach ($Before in { [Host]::Output = '{"ok":false}' }, { [Host]::Output = '{"ok":"yes?"}'; [Host]::Exit = 1 }, { [Host]::Exit = 1 }, { [Host]::Errors = 'x' }) { New-Session; & $Before; Assert-Equal (Get-Says (Start-Collector) $Native) @('FAIL native_synthetic owned_synthetic_edit_value', 'PASS native_synthetic synthetic_window_rendered') "$Before" }
}

Test-Case 'the other process has eight seconds' {
	New-Session; [Host]::ExitsAfter = 100000
	$Run = Start-Collector
	Assert-Equal @((Get-Says $Run $Native), $Run.rows.native_uia.duration_ms, $Run.rows.cleanup.status) @(@($Failed, $Failed), 8000, 'PASS')
	Assert-Equal @([Host]::Told | Where-Object { $_ -match '^child' }) @('child held', 'child killed', 'child waited 2000', 'child let go')
	New-Session; [Host]::ExitsAfter = 801
	Assert-Equal (Start-Collector).rows.native_uia.status 'PASS' 'one that ends on time'
	New-Session; [Host]::ExitsAfter = 100000; $World.Meanwhile = { if ($World.Naps -eq 5) { Write-Fixture "$($World.Session)/cancel" '' } }
	$Run = Start-Collector
	Assert-Equal @($Run.rows.native_uia.duration_ms, [Host]::Told.Contains('child killed')) @(50, $true) 'and is ended when the user stops'
	foreach ($Before in { [Host]::Retires = $false }, { [Host]::Fault = 'kill' }) {
		New-Session; [Host]::ExitsAfter = 100000; & $Before
		$Run = Start-Collector
		Assert-Equal @((Get-Says $Run 'cleanup'), $Run.code) @('FAIL automatic owned_cleanup_debt', 0)
		$Debts = if ([Host]::Fault) { 1 } else { 2 }
		Assert-Equal @($Run.rows.cleanup.receipt.errors, $Run.rows.cleanup.receipt.operations_unfinished[0]) @(@(1..$Debts | ForEach-Object { @{ operation = 'uia_query_retirement'; error_code = -2146233087 } }), @{ operation = 'uia_query'; pid = 9 }) "$Before"
	}
}

Test-Case 'a component is what it says, and stays so' {
	$Incomplete = 'FAIL automatic component_provenance_incomplete'
	$Stability = 'component_stability'
	$Says = { Get-Says (Start-Collector) 'components', $Stability }
	New-Session; $World.Request.components = @($World.Request.components | Select-Object -First 5); Write-Fixture "$($World.Session)/request.json" ($World.Request | ConvertTo-Json -Depth 8)
	Assert-Equal (& $Says) @($Incomplete, 'UNRUN unexecuted collector_did_not_execute')
	$Hash = { & $World.Hash "$($World.Parts)/native_owner" }
	foreach ($Change in { @{ schema_version = 2; dll_sha256 = (& $Hash); source_fingerprint_sha256 = 'A' * 64 } }, { @{ schema_version = 1; dll_sha256 = '0' * 64; source_fingerprint_sha256 = 'A' * 64 } }, { @{ schema_version = 1; dll_sha256 = (& $Hash); source_fingerprint_sha256 = 'a' * 64 } }, { @{ schema_version = 1; dll_sha256 = (& $Hash); source_fingerprint_sha256 = 'A' * 63 } }) {
		New-Session; Write-Fixture "$($World.Parts)/native_manifest" ((& $Change) | ConvertTo-Json)
		$Run = Start-Collector
		Assert-Equal @((Get-Says $Run 'components', $Stability), $Run.rows.components.receipt) @(@($Incomplete, 'PASS automatic components_unchanged_during_collection'), $null) "$Change"
	}
	New-Session; $World.Meanwhile = { if ($World.Naps -eq 1) { Write-Fixture "$($World.Parts)/driver" 'other' } }
	Assert-Equal (& $Says) @('PASS automatic component_hashes_and_native_binding_observed', 'FAIL automatic component_changed_during_collection')
	New-Session; $World.Meanwhile = { [System.IO.File]::Delete("$($World.Parts)/driver") }
	$Run = Start-Collector
	Assert-Equal @((Get-Says $Run $Stability), ($Run.rows[$Stability].error_code -ne 0), $Run.code) @('FAIL automatic component_stability_probe_failed', $true, 0)
}

Test-Case 'the user is waited for, until they stop or time runs out' {
	$Physical = 'physical_text', 'physical_display'
	$Skipped = 'SKIP physical cancelled_or_deadline'
	New-Session; $Late = [System.IO.File]::ReadAllText("$($World.Session)/physical.json").Replace('FAIL', 'SKIP'); [System.IO.File]::Delete("$($World.Session)/physical.json")
	$World.Meanwhile = { if ($World.Naps -eq 7) { Write-Fixture "$($World.Session)/physical.json" $Late } }
	Assert-Equal @((Get-Says (Start-Collector) $Physical), $World.Naps) @(@('PASS physical explicit_guided_observation', 'SKIP physical explicit_guided_observation'), 7)
	New-Session; [System.IO.File]::Delete("$($World.Session)/physical.json")
	$Run = Start-Collector
	Assert-Equal @((Get-Says $Run $Physical), [Host]::Now, $Run.code) @(@($Skipped, $Skipped), 120020, 0)
	New-Session; Write-Fixture "$($World.Session)/cancel" ''
	$Run = Start-Collector
	Assert-Equal @((Get-Says $Run 'components', 'native_uia', 'component_stability', 'physical_text'), $World.Naps, $Run.files.ContainsKey('cancel'), $Run.code) @(@('SKIP automatic component_provenance_incomplete', 'UNRUN unexecuted collector_did_not_execute', 'UNRUN unexecuted collector_did_not_execute', $Skipped), 0, $false, 0)
}

Test-Case 'the app follows it from its first step, and no file stays held' {
	New-Session
	$World.Meanwhile = { if ($World.Naps -eq 1) { $World.Middle = [System.IO.File]::ReadAllText("$($World.Session)/progress.json"); $World.Known = [System.IO.File]::ReadAllText("$($World.Session)/manifest.json") } }
	$Run = Start-Collector
	Assert-Equal @($Run.code, [Host]::Files, [Host]::Made[0], $Run.rows.cleanup.duration_ms) @(0, 0, 'manifest.json', 0)
	$Middle = Read-Json $World.Middle
	Assert-Equal @($Middle.schema_version, $Middle.phase, (Read-Json $World.Known).components.Count) @(1, 'collecting', 6) 'the components are told as soon as they are known'
	Assert-Equal @([Host]::Told | Where-Object { $_ -match 'file_identity' }).Count 0 'its native half is there since the first run, and is not loaded again'
}

Test-Case 'a request is whole text, with or without a mark before it' {
	foreach ($Marked in $true, $false) {
		New-Session
		$File = "$($World.Session)/request.json"
		$Text = [System.IO.File]::ReadAllText($File)
		if ($Marked) { [System.IO.File]::WriteAllText($File, $Text, [System.Text.UTF8Encoding]::new($true)); $Run = Start-Collector; Assert-Equal @($Run.said, $Run.code) @('', 0); continue }
		$Bytes = [System.Text.Encoding]::Latin1.GetBytes($Text.TrimEnd().TrimEnd('}') + ',"more":"' + [char]0xff + '"}')
		[System.IO.File]::WriteAllBytes($File, $Bytes)
		Assert-Equal ((Start-Collector).said -ne '') $true
		New-Session; $File = "$($World.Session)/request.json"
		$Bytes = [System.Text.Encoding]::Latin1.GetBytes([System.IO.File]::ReadAllText($File).TrimEnd().TrimEnd('}') + ',"more":"' + [char]0xff + '"}')
		[System.IO.File]::WriteAllBytes($File, [byte[]](@(0xef, 0xbb, 0xbf) + $Bytes))
		$Run = Start-Collector
		Assert-Equal @($Run.said, $Run.code) @('', 0) 'after a mark, one damaged letter that nothing reads stops nothing'
	}
}

Test-Case 'the window is closed before the user is waited for' {
	New-Session; [System.IO.File]::Delete("$($World.Session)/physical.json")
	$World.Meanwhile = { param($Wait) if ($Wait -eq 100) { $World.Closed = [Host]::Told.Contains('window let go'); Write-Fixture "$($World.Session)/cancel" '' } }
	Assert-Equal @((Start-Collector).code, $World.Closed) @(0, $true)
	New-Session; [Host]::Fault = 'forms'
	$Run = Start-Collector
	Assert-Equal @($Run.code, (Get-Says $Run $Native)) @(0, @($Failed, $Failed)) 'and none was opened without its library'
}

Test-Case 'the time is over at its last millisecond' {
	New-Session; [Host]::ExitsAfter = 0; [System.IO.File]::Delete("$($World.Session)/physical.json")
	Assert-Equal @((Start-Collector).code, [Host]::Now) @(0, [long]120000)
}

Complete-Test
