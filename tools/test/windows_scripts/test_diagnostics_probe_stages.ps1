# tools/test/windows_scripts/test_diagnostics_probe_stages.ps1

# ==============================================================================
# MODULE: Where the Window Reader Stopped
# DESCRIPTION:
# ergopti_diagnostics.ps1 as the other process it starts, on a Windows that does not
# take its provider: the stage it names is that one. On its own, since a script
# keeps the types it was first read with.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/diagnostic.ps1')
Add-Doubles 'public static class RefusedProxy { public static void Register(object name) { throw new System.InvalidOperationException("no provider"); } }'
# A name PowerShell is given for a type comes before any type of that name.
[System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')::Add('ErgoptiDiagnosticUiaProxy', ('RefusedProxy' -as [type]))

Test-Case 'a provider Windows does not take is named' {
	New-Session
	$Run = Start-Collector -UiaChild
	Assert-Equal @($Run.code, (Read-Json $Run.out).stage) @(1, 'proxy_registration')
}

Complete-Test
