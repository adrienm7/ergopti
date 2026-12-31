# tools/test/windows_scripts/test_send_input_keys.ps1

# ==============================================================================
# MODULE: The Names of the Keys
# DESCRIPTION:
# The commands of SendInput.ps1 over a keyboard in memory: the code of each name,
# the keys held with it, and the rhythm of a text.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/recorder.ps1')

Test-Case 'each name is the key it says' {
	. "$Recorder/SendInput.ps1"
	$Codes = [ordered]@{ Tab = 9; Enter = 13; Down = 40; Up = 38; Escape = 27; Control = 17; A = 65; Back = 8 }
	foreach ($Name in $Codes.Keys) { [Stage]::Told.Clear(); Send-DemoKey $Name; Assert-Equal @([Stage]::Told) @("key $($Codes[$Name])") $Name }
	[Stage]::Told.Clear()
	Send-DemoKey 'A' 'Control', 'Tab'; Send-DemoText 'hey'; Send-DemoText 'hey' 1 2; Send-DemoAccept
	Assert-Equal @([Stage]::Told) @('key 65 with 17+9', 'type hey 85 7', 'type hey 1 2', 'accept')
}

Complete-Test
