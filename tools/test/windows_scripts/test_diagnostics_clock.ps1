# tools/test/windows_scripts/test_diagnostics_clock.ps1

# ==============================================================================
# MODULE: The Instant a Diagnostic Starts
# DESCRIPTION:
# ergopti_diagnostics.ps1 over a clock that stands still: what the app observed in
# the very instant the session starts is taken, and a tick later is not. On its
# own, since a script keeps the clock it was first read with.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic_observed.ps1')
Add-Doubles 'public static class Stopped { public static System.DateTime UtcNow { get { return new System.DateTime(2021, 1, 1, 0, 0, 0, System.DateTimeKind.Utc); } } }'
# PowerShell keeps its own short names, this one among them, before any type of that name.
$Named = [System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
$Named.GetField('builtinTypeAccelerators', 'Static,NonPublic').GetValue($null)['datetime'] = 'Stopped' -as [type]

Test-Case 'an observation of that instant is taken, one of the next is not' {
	foreach ($Late in 0, 1) {
		$World.Late = ('Stopped' -as [type])::UtcNow.ToFileTimeUtc() + $Late
		New-Observed { $Sent.captured_at_filetime = $World.Late }
		$Run = Start-Collector
		Assert-Equal @($Run.code, (Read-Json $Run.files['manifest.json']).started_at) @($Late, 'at 2021-01-01T00:00:00.0000000Z')
	}
}

Complete-Test
