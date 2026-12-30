# tools/test/windows_scripts/lib/diagnostic_observed.ps1

# ==============================================================================
# MODULE: A Diagnostic Session With One Observation
# DESCRIPTION:
# A session where the app tells what one of its features observed, which a case
# changes before it is sent. Dot-sourced after diagnostic.ps1.
# ==============================================================================

$Began = [System.DateTime]::new(2020, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)

<#
.SYNOPSIS
Prepares a session with what one feature of the app observed of itself, changed by a case.
#>
function New-Observed([scriptblock]$Change = { }) {
	$At = $Began.ToFileTimeUtc()
	$Values = [ordered]@{ managed_owner_present = 1; live_identity = 1; identity_handle_debt = 0 }
	$Row = [ordered]@{ id = 'ai'; status = 'UNRUN'; scope = 'native_readonly'; reason = 'native_managed_listener_identity_observed'; duration_ms = 0; scenario_qualified = 0; values = $Values; evidence_class = 'automatic'; preconditions = @('same_resident_process_creation', 'existing_owner_only', 'no_input_or_network_acquisition'); errors = @() }
	$Sent = [ordered]@{ schema_version = 1; captured_at_filetime = $At + 1; rows = @($Row) }
	. $Change
	$Owner = @{ pid = 42; created_filetime = $At; mutex = 'acquired'; mutex_handle_retained = 1; dispatcher_started = 1; native_started = 1; native_quarantined = 0 }
	New-Session @{ input_owner = $Owner; resident_observations = $Sent } @{ resident_observation_fields = @{ ai = @($World.Fields) } }
	[Host]::Started = $Began
	Write-Fixture "$($World.Session)/cancel" ''
}
$World.Fields = 'managed_owner_present', 'live_identity', 'identity_handle_debt'
