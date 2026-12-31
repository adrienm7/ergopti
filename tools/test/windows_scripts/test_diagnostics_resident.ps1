# tools/test/windows_scripts/test_diagnostics_resident.ps1

# ==============================================================================
# MODULE: What the Running App Tells a Diagnostic
# DESCRIPTION:
# ergopti_diagnostics.ps1 over the observations the app sends about itself: only
# closed, technical and consistent ones reach the archive, and a pass needs the
# numbers that prove it.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
$Preconditions = 'same_resident_process_creation', 'existing_owner_only', 'no_input_or_network_acquisition'
$Kept = 'PASS', 'resident_input_owner_observed'

<#
.SYNOPSIS
A row the app sends: what it observed, and the numbers of it.
#>
function New-Row([string]$Id, [string]$Reason, [string]$Scope, [Collections.IDictionary]$Values) {
	return [ordered]@{ id = $Id; status = 'PASS'; scope = $Scope; reason = $Reason; duration_ms = 0; scenario_qualified = 0; values = $Values; evidence_class = 'automatic'; preconditions = $Preconditions; errors = @() }
}

<#
.SYNOPSIS
Sends the observations of the app, changed by a case, in a session the user stopped at once. Gives the run.
#>
function Send-Observations([scriptblock]$Change = { }, [hashtable]$Request = @{}) {
	$Owner = [ordered]@{ pid = 42; created_filetime = $HostStarted; mutex = 'acquired'; mutex_handle_retained = 1; dispatcher_started = 1; native_started = 1; native_quarantined = 0 }
	$Rows = @(
		New-Row 'hotstrings' 'resident_generations_observed' 'runtime_state' ([ordered]@{ registry_generation = 0; runtime_generation = 1; transition_depth = 0; suppression_depth = 0; prefix_generation = 5000000000; prefix_suppression_depth = 0 })
		New-Row 'ai' 'native_managed_listener_identity_observed' 'native_readonly' ([ordered]@{ managed_owner_present = 1; live_identity = 1; identity_handle_debt = 0 })
		New-Row 'capture_replay' 'native_capture_state_observed' 'native_readonly' ([ordered]@{ native_status = 0; token = 1; phase = 4; queued = 8192; replayed = 4294967295; last_os_error = 4294967295; release_kind = 2 })
		New-Row 'fifo' 'native_aggregate_drain_observed' 'native_readonly' ([ordered]@{ native_status = 0; can_stop = 1; record_count = 2; pending_count = 2; unknown_count = 3 })
	)
	$Sent = [ordered]@{ schema_version = 1; captured_at_filetime = $HostStarted + 1; rows = $Rows }
	$Hot, $Ai, $Capture, $Drain = $Rows
	. $Change
	New-Session ($Request + @{ input_owner = $Owner; resident_observations = $Sent })
	# The app of this session started before it, and the clock of a test is the real one.
	[Host]::Started = [System.DateTime]::new(2020, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
	Write-Fixture "$($World.Session)/cancel" ''
	return Start-Collector
}
$HostStarted = [System.DateTime]::new(2020, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc).ToFileTimeUtc()

<#
.SYNOPSIS
Requires each change to be refused: nothing the app sent is archived.
#>
function Assert-Unsent([scriptblock[]]$Changes) {
	foreach ($Change in $Changes) {
		$Run = Send-Observations $Change
		Assert-Equal @($Run.code, $Run.said, $Run.files.ContainsKey('resident-observations.json'), $Run.zip.Contains('failure.json'), (Get-Says $Run 'hotstrings')) @(1, '', $false, $true, 'UNRUN unexecuted collector_did_not_execute') "$Change"
	}
}

<#
.SYNOPSIS
Requires each change to be accepted.
#>
function Assert-Sent([scriptblock[]]$Changes) { foreach ($Change in $Changes) { Assert-Equal @((Send-Observations $Change).code) @(0) "$Change" } }

Test-Case 'what the app observed is archived beside what was not run' {
	$Run = Send-Observations
	Assert-Equal @($Run.code, @($Run.zip.Keys)) @(0, @('manifest.json', 'results.json', 'summary.md', 'resident-observations.json'))
	$Told = Read-Json $Run.zip['resident-observations.json']
	$Rows = $Told.rows; $Told.Remove('rows')
	Assert-Equal $Told @{ schema_version = 1; session_id = $World.Id; captured_at_filetime = $HostStarted + 1; producer = 'resident_driver'; pid = 42; created_filetime = $HostStarted; source_sha = 'abcdef0'; build_kind = 'installed_binary'; scenario_qualified = $false }
	Assert-Equal @($Rows.id) @('hotstrings', 'ai', 'capture_replay', 'fifo')
	Assert-Equal $Rows[1] @{ id = 'ai'; status = 'PASS'; scope = 'native_readonly'; reason = 'native_managed_listener_identity_observed'; duration_ms = 0; scenario_qualified = $false; evidence_class = 'automatic'; preconditions = $Preconditions; errors = @(); values = @{ managed_owner_present = 1; live_identity = 1; identity_handle_debt = 0 } }
	Assert-Equal $Rows[2].values @{ native_status = 0; token = 1; phase = 4; queued = 8192; replayed = 4294967295; last_os_error = 4294967295; release_kind = 2 }
	$Observed = 'UNRUN unexecuted resident_state_observed_scenario_unexecuted'; $None = 'UNRUN unexecuted native_collector_not_implemented'
	Assert-Equal (Get-Says $Run 'hotstrings', 'ai', 'capture_replay', 'callbacks', 'fifo', 'modifiers') @($Observed, 'UNRUN unexecuted dedicated_install_start_model_consent_required', $Observed, $None, $Observed, $None)
	Assert-Equal @($Run.rows.ai.receipt.state_observation, $Run.rows.modifiers.receipt.ContainsKey('state_observation')) @($Rows[1], $false)
	Assert-Equal $Run.zip['summary.md'].Contains("`nResident state observations (resident_driver); these do not qualify the UNRUN functional scenarios:`nhotstrings: PASS [runtime_state] resident_generations_observed`nai: PASS [native_readonly] native_managed_listener_identity_observed`ncapture_replay: PASS [native_readonly] native_capture_state_observed`nfifo: PASS [native_readonly] native_aggregate_drain_observed`n`nNext action") $true
	Assert-Equal ([Host]::Told.Contains('host let go')) $true
}

Test-Case 'the app that owns the input is named, once it is proved to be the same' {
	$Owner = { param($Run) $Said = $Run.rows.modifiers.receipt; @($Run.code, $Said.observation, $Said.reason, $Said.mutex, $Said.mutex_handle_retained, $Said.dispatcher_started, $Said.native_started, $Said.native_quarantined) }
	$Run = Send-Observations
	Assert-Equal $Run.rows.modifiers.receipt @{ observation = 'PASS'; pid = 42; created_filetime = $HostStarted; mutex = 'acquired'; mutex_handle_retained = $true; dispatcher_started = $true; native_started = $true; native_quarantined = $false; isolated_input_allowed = $false; reason = 'resident_input_owner_observed' }
	$Quiet = { foreach ($Row in $Capture, $Drain) { $Row.status = 'UNRUN' } }
	Assert-Equal (& $Owner (Send-Observations { . $Quiet; $Owner.mutex = 'exempt'; $Owner.mutex_handle_retained = 0; $Owner.native_started = 0; $Owner.native_quarantined = 1 })) @(0, 'PASS', 'exclusive_input_session_not_admitted', 'exempt', $false, $true, $false, $true)
	Assert-Equal (& $Owner (Send-Observations { $Owner.dispatcher_started = 0 })) @(0, 'PASS', 'exclusive_input_session_not_admitted', 'acquired', $true, $false, $true, $false)
	Assert-Sent @({ $Owner.mutex = 'unavailable' })
	Assert-Unsent @({ $Owner.pid = '42' }, { $Owner.pid = 0 }, { $Owner.pid = 43 }, { $Owner.created_filetime = 0 }, { $Owner.created_filetime++ }, { $Owner.mutex = 'mine' }, { $Owner.mutex_handle_retained = 2 }, { $Owner.dispatcher_started = 2 }, { $Owner.native_started = 2 }, { $Owner.native_quarantined = 2 })
	New-Session @{ input_owner = @{ pid = 42; created_filetime = [Host]::Started.ToFileTimeUtc(); mutex = 'exempt'; mutex_handle_retained = 0; dispatcher_started = 0; native_started = 0; native_quarantined = 0 } }
	[Host]::Gone = $true; Write-Fixture "$($World.Session)/cancel" ''
	Assert-Equal @((Start-Collector).code, [Host]::Told.Contains('host let go')) @(1, $true) 'one that ended is not it'
}

Test-Case 'observations of another shape or time are refused' {
	Assert-Unsent @({ $Sent.schema_version = 2 }, { $Sent.more = 1 }, { $Version = $Sent.schema_version; $Sent.Remove('schema_version'); $Sent.Schema_Version = $Version }, { $Sent.Remove('rows'); $Sent.other = $Rows }, { $Sent.captured_at_filetime = 5 }, { $Sent.captured_at_filetime = "$HostStarted" }, { $Sent.captured_at_filetime = $HostStarted - 1 }, { $Sent.captured_at_filetime = [System.DateTime]::UtcNow.AddHours(1).ToFileTimeUtc() }, { $Sent.rows = $Rows[0..2] }, { $Sent.rows = $Rows + $Rows[0] }, { $Rows[1] = $Rows[0] })
	Assert-Sent @({ $Sent.captured_at_filetime = $HostStarted })
	New-Session @{ resident_observations = @{ schema_version = 1; captured_at_filetime = $HostStarted; rows = @() } } @{ resident_observation_fields = @{} }
	Write-Fixture "$($World.Session)/cancel" ''
	Assert-Equal (Start-Collector).code 1 'nor those of an app nobody named'
}

Test-Case 'a row says only what is closed and technical' {
	Assert-Unsent @({ $Ai.more = 1 }, { $Ai.Remove('errors'); $Ai.other = @() }, { $Ai.id = 'other' }, { $Ai.id = 'AI' }, { $Ai.status = 'SKIP' }, { $Ai.scope = 'all' }, { $Ai.evidence_class = 'physical' }, { $Ai.status = 'FAIL'; $Ai.reason = 'because' }, { $Ai.scenario_qualified = $false }, { $Ai.scenario_qualified = 1 }, { $Ai.duration_ms = '0' }, { $Ai.duration_ms = -1 }, { $Ai.duration_ms = 120001 }, { $Ai.preconditions = $Preconditions[0..1] }, { $Ai.preconditions = @($Preconditions[0..1]) + 'other' }, { $Ai.preconditions = @($Preconditions[0..1]) + $Preconditions[0] },
		{ $Ai.values.more = 1 }, { $Ai.values.Remove('identity_handle_debt') }, { $Ai.values.Remove('identity_handle_debt'); $Ai.values.path = 0 }, { $Ai.values.identity_handle_debt = 'C:\' }, { $Ai.status = 'FAIL'; $Ai.values.identity_handle_debt = -2 })
	Assert-Sent @({ $Ai.status = 'FAIL'; $Ai.values.managed_owner_present = 0; $Ai.values.live_identity = 0 }, { $Ai.duration_ms = 120000 }, { $Ai.preconditions = $Preconditions[2], $Preconditions[0], $Preconditions[1] }, { $Ai.status = 'UNRUN'; $Ai.scope = 'unexecuted'; $Ai.values.identity_handle_debt = -1 })
}

Test-Case 'a name in another case is another name' {
	$Rename = { param($Table, $From, $To) $Kept = $Table[$From]; $Table.Remove($From); $Table[$To] = $Kept }
	Assert-Unsent @({ . $Rename $Sent 'rows' 'Rows' }, { . $Rename $Ai 'id' 'ID' }, { . $Rename $Ai.values 'live_identity' 'Live_Identity' })
}

Test-Case 'a pass needs what proves it' {
	Assert-Unsent @({ $Hot.scope = 'unexecuted' }, { $Hot.scope = 'native_readonly' }, { $Hot.values.transition_depth = -1 }, { $Hot.reason = 'native_capture_state_observed' }, { $Hot.errors = @(@{ reason = 'resident_observation_error' }) },
		{ $Ai.scope = 'runtime_state' }, { $Ai.values.managed_owner_present = 0 }, { $Ai.values.live_identity = 0 }, { $Ai.values.identity_handle_debt = 1 },
		{ $Capture.scope = 'runtime_state' }, { $Capture.values.native_status = 1 }, { $Capture.values.token = 0 }, { $Capture.values.phase = -1 }, { $Drain.values.can_stop = -1 }, { $Drain.values.record_count = -1 }, { $Owner.native_started = 0; $Drain.status = 'UNRUN' }, { $Owner.native_quarantined = 1; $Capture.status = 'UNRUN' })
	Assert-Sent @({ $Drain.values.can_stop = 0 })
	$Run = Send-Observations { } @{ compiled = 0; evidence_origin = 'worker_control' }
	Assert-Equal $Run.code 1 'and a control session cannot read the native state'
	$Run = Send-Observations { foreach ($Row in $Ai, $Capture, $Drain) { $Row.status = 'UNRUN' } } @{ compiled = 0; evidence_origin = 'worker_control' }
	Assert-Equal @($Run.code, (Read-Json $Run.files['resident-observations.json']).producer) @(0, 'worker_control')
}

Test-Case 'a number out of its range is refused, whatever the row says' {
	$Down = { foreach ($Row in $Ai, $Capture, $Drain) { $Row.status = 'FAIL' } }
	Assert-Unsent @({ . $Down; $Ai.values.managed_owner_present = 2 }, { . $Down; $Ai.values.live_identity = 2 }, { . $Down; $Capture.values.native_status = 12 }, { . $Down; $Drain.values.native_status = 12 }, { . $Down; $Capture.values.phase = 5 }, { . $Down; $Capture.values.release_kind = 3 }, { . $Down; $Capture.values.queued = 8193 }, { . $Down; $Capture.values.replayed = 4294967296 }, { . $Down; $Capture.values.last_os_error = 4294967296 }, { . $Down; $Drain.values.can_stop = 2 }, { . $Down; $Drain.values.pending_count = 3 }, { . $Down; $Drain.values.unknown_count = 4 }, { . $Down; $Drain.values.record_count = 0; $Drain.values.pending_count = 1; $Drain.values.unknown_count = 0 })
	Assert-Sent @({ . $Down; foreach ($Row in $Ai, $Capture, $Drain) { foreach ($Key in @($Row.values.Keys)) { $Row.values[$Key] = -1 } } }, { . $Down; $Capture.values.native_status = 11; $Drain.values.native_status = 11 }, { . $Down; $Drain.values.record_count = -1; $Drain.values.pending_count = 5; $Drain.values.unknown_count = 5 })
}

Test-Case 'an error is told by a number or by a known reason' {
	$Run = Send-Observations { $Ai.status = 'FAIL'; $Ai.errors = @(@{ native_status = 5 }); $Hot.status = 'FAIL'; $Hot.errors = @(@{ reason = 'resident_observation_error' }) }
	Assert-Equal @((Read-Json $Run.files['resident-observations.json']).rows | ForEach-Object { , $_.errors }) @(@(@{ reason = 'resident_observation_error' }), @(@{ native_status = 5 }), @(), @())
	Assert-Unsent @({ $Ai.status = 'FAIL'; $Ai.errors = @(@{ native_status = 5 }, @{ native_status = 5 }) }, { $Ai.status = 'FAIL'; $Ai.errors = @(@{ native_status = 5; more = 1 }) }, { $Ai.status = 'FAIL'; $Ai.errors = @(@{ native_status = 'x' }) }, { $Ai.status = 'FAIL'; $Ai.errors = @(@{ reason = 'C:\me' }) }, { $Ai.status = 'FAIL'; $Ai.errors = @(@{ other = 5 }) })
}

Complete-Test
