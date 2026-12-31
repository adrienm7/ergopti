# tools/test/windows_scripts/test_brightness_worker.ps1

# ==============================================================================
# MODULE: The Brightness of the Screens
# DESCRIPTION:
# ergopti_brightness_worker.ps1 run whole over screens in memory: all of them move
# by one step or none does, and a level that was not reached is never a success.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
namespace Microsoft.Management.Infrastructure { public class CimException : System.Exception { public string NativeErrorCode; public CimException(string code) : base("CIM") { NativeErrorCode = code; } } }
public static class Cim { public static System.Exception Of(string code) { return new Microsoft.Management.Infrastructure.CimException(code); } }
'@
$Worker = Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_brightness_worker.ps1'

function Get-CimInstance([string]$Namespace, [string]$ClassName) {
	if ($World.Fault) { throw $World.Fault }
	if ($Namespace -ne 'root/WMI') { throw "No $Namespace." }
	if ($ClassName -eq 'WmiMonitorBrightnessMethods') { return $World.Methods }
	if ($ClassName -ne 'WmiMonitorBrightness') { throw "No $ClassName." }
	return $World.Screens
}
function Invoke-CimMethod($InputObject, [string]$MethodName, $Arguments) {
	Assert-Equal @($MethodName, $Arguments.Timeout, $Arguments.Timeout.GetType().Name, $Arguments.Brightness.GetType().Name) @('WmiSetBrightness', [uint32]0, 'UInt32', 'Byte')
	$World.Asked += "$($InputObject.InstanceName)=$($Arguments.Brightness) "
	if ($World.Moves) { foreach ($Screen in $World.Screens) { if ($Screen.InstanceName -ceq $InputObject.InstanceName) { $Screen.CurrentBrightness = $Arguments.Brightness } } }
	return [pscustomobject]@{ ReturnValue = $World.Return }
}

<#
.SYNOPSIS
Moves these levels, one for each screen; gives the status, the word and the levels told.
#>
function Set-Level([object[]]$Levels, [string]$Action = 'up', [scriptblock]$Before = { }, [string]$Policy = '{"version":1,"max_displays":2,"step_percent":10,"actions":{"up":{"direction":1},"down":{"direction":-1},"odd":{"direction":2}}}') {
	$World.Asked = ''; $World.Return = 0; $World.Moves = $true; $World.Fault = $null
	$World.Screens = @(for ($At = 0; $At -lt $Levels.Count; $At++) { [pscustomobject]@{ InstanceName = "screen$At"; Active = $true; CurrentBrightness = $Levels[$At] } })
	$World.Methods = @(for ($At = 0; $At -lt $Levels.Count; $At++) { [pscustomobject]@{ InstanceName = "screen$At"; Active = $true } })
	& $Before
	Write-Fixture "$($World.Folder)/policy.json" $Policy
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off; $global:LASTEXITCODE = 0
	$Said = & $Worker "$($World.Folder)/policy.json" $Action | ConvertFrom-Json
	Assert-Equal @($Said.version, $Said.action) @([long]1, $Action)
	return "$LASTEXITCODE $($Said.status) $(@($Said.displays | ForEach-Object { "$($_.before)>$($_.target)>$($_.after)" }) -join ' ')".TrimEnd()
}

Test-Case 'every screen moves by one step, within its range' {
	Assert-Equal @((Set-Level @(50, 95)), $World.Asked) @('0 applied 50>60>60 95>100>100', 'screen0=60 screen1=100 ')
	Assert-Equal (Set-Level @(50, 4) 'down') '0 applied 50>40>40 4>0>0'
	Assert-Equal (Set-Level @(0, 100)) '0 applied 0>10>10 100>100>100'
	Assert-Equal (Set-Level @(50, 7) 'up' { $World.Screens[1].Active = $false; $World.Methods[1].Active = $false }) '0 applied 50>60>60' 'a screen that is off is left alone'
}

Test-Case 'a machine without such a screen says so' {
	Assert-Equal (Set-Level @()) '0 unsupported'
	Assert-Equal (Set-Level @(50) 'up' { $World.Methods = @() }) '0 unsupported'
	Assert-Equal (Set-Level @(50) 'up' { $World.Screens = @() }) '0 unsupported'
	Assert-Equal (Set-Level @(50) 'up' { $World.Fault = [Cim]::Of('InvalidClass') }) '0 unsupported'
	Assert-Equal (Set-Level @(50) 'up' { $World.Fault = [Cim]::Of('AccessDenied') }) '1 refused'
	Assert-Equal (Set-Level @(50) 'up' { $World.Fault = 'x' }) '1 refused'
}

Test-Case 'nothing moves unless every screen can' {
	foreach ($Before in { $World.Methods[1].InstanceName = 'other' }, { $World.Methods[1].InstanceName = 'screen0' }, { $World.Methods[1].InstanceName = 'SCREEN1' }, { $World.Screens[1].CurrentBrightness = -1 }, { $World.Screens[1].CurrentBrightness = 101 }) { Assert-Equal @((Set-Level @(50, 50) 'up' $Before), $World.Asked) @('1 refused', '') "$Before" }
	Assert-Equal @((Set-Level @(1, 2, 3)), $World.Asked) @('1 refused', '') 'more screens than allowed'
}

Test-Case 'a level that was not reached is no success' {
	foreach ($Before in { $World.Return = 1 }, { $World.Moves = $false }) { Assert-Equal (Set-Level @(50) 'up' $Before) '1 refused' "$Before" }
}

Test-Case 'an action that is not a step up or down is refused' {
	foreach ($Action in 'odd', 'absent') { Assert-Equal @((Set-Level @(50) $Action), $World.Asked) @('1 refused', '') $Action }
	Assert-Equal (Set-Level @(50) 'up' { } '{"version":2,"max_displays":2,"step_percent":10,"actions":{"up":{"direction":1}}}') '1 refused'
}

Complete-Test
