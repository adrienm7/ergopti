# tools/test/windows_scripts/test_send_input.ps1

# ==============================================================================
# MODULE: The Keys the Film Types
# DESCRIPTION:
# SendInput.ps1 with the class it compiles, which is real here up to the calls
# only Windows answers: nothing is typed before a window is named, and each name
# is the key it says.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
$File = Get-RepoPath 'video' 'src', 'windows', 'SendInput.ps1'
$World.Compiled = 0
function Add-Type([string]$TypeDefinition) { $World.Compiled++; Microsoft.PowerShell.Utility\Add-Type -TypeDefinition $TypeDefinition }

Test-Case 'the keys are compiled once, and none is sent without a window' {
	. $File; . $File
	Assert-Equal $World.Compiled 1
	foreach ($Send in { Send-DemoText 'a' }, { Send-DemoKey 'Enter' }) { $Said = ''; try { & $Send } catch { $Said = $_.Exception.GetBaseException().Message }; Assert-Equal $Said 'No target window set' "$Send" }
	Send-DemoText ''
	$Where = ''; try { Send-DemoAccept } catch { $Where = $_.Exception.GetBaseException().StackTrace }
	Assert-Equal $Where.Contains('ErgoptiDemo.Keys.RegisterWindowMessage') $true 'the message to the driver is asked of Windows'
}

Complete-Test
