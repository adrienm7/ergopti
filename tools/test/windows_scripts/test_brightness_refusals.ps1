# tools/test/windows_scripts/test_brightness_refusals.ps1

# ==============================================================================
# MODULE: Screens Windows Refuses to Move
# DESCRIPTION:
# ergopti_brightness_worker.ps1 over a WMI that answers as the real one does: it
# writes its refusal beside its answer instead of throwing it, and it shows its
# progress unless it is asked not to.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
namespace Microsoft.Management.Infrastructure { public class CimException : System.Exception { public string NativeErrorCode; public CimException(string code) : base("CIM") { NativeErrorCode = code; } } }
public static class Cim { public static System.Exception Of(string code) { return new Microsoft.Management.Infrastructure.CimException(code); } }
'@
$Worker = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_brightness_worker.ps1'
function Get-CimInstance([string]$Namespace, [string]$ClassName) {
	$World.Progress += "$ProgressPreference "
	if ($World.Refuses) { Write-Error -Exception ([Cim]::Of($World.Refuses)) }
}

<#
.SYNOPSIS
Asks for one step up of screens WMI refuses with this code; gives the status and the exit code.
#>
function Step-Refused([string]$Code) {
	$World.Refuses = $Code; $World.Progress = ''
	Write-Fixture "$($World.Folder)/policy.json" '{"version":1,"max_displays":2,"step_percent":10,"actions":{"up":{"direction":1}}}'
	$ErrorActionPreference = 'Continue'; $ProgressPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	$Said = & $Worker "$($World.Folder)/policy.json" 'up' 2>$null | ConvertFrom-Json
	return "$LASTEXITCODE $($Said.status)"
}

Test-Case 'a refusal WMI only writes is one all the same' {
	Assert-Equal (Step-Refused 'AccessDenied') '1 refused' 'and never a machine without such a screen'
	Assert-Equal (Step-Refused 'InvalidClass') '0 unsupported'
}

Test-Case 'the progress of WMI is not shown among the answer' {
	Assert-Equal (Step-Refused '') '0 unsupported'
	Assert-Equal $World.Progress 'SilentlyContinue SilentlyContinue '
}

Complete-Test
