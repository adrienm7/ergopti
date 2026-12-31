# tools/test/windows_scripts/test_install_keyboard_layout_full.ps1

# ==============================================================================
# MODULE: The Layout Installer on a Machine Full of Layouts
# DESCRIPTION:
# The identities A000 to AFFF of a language are tried in turn: the last one free
# is taken, and a machine that has none left is told so. Apart from the other
# cases of the installer, because it fills 4,096 keys.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/registry.ps1')
. (Join-Path $PSScriptRoot 'lib/layout_installer.ps1')

Test-Case 'the last identity of a language is taken, then there is none' {
	New-Machine
	foreach ($Index in 0..0xFFE) { $Registry[("$Layouts\A{0:X3}040C" -f $Index)] = @{} }
	Assert-Outcome (Invoke-Installer 'install') 0 '{"status":"installed","klid":"AFFF040C","message":""}'
	Remove-Item "$Layouts\AFFF040C" -Recurse
	$Registry["$Layouts\AFFF040C"] = @{}
	Assert-Outcome (Invoke-Installer 'install') 1 '{"status":"failed","klid":"","message":"No free keyboard layout id is left for language 040C."}'
}

Complete-Test
