# tools/test/windows_scripts/test_uninstall_no_link_code.ps1

# ==============================================================================
# MODULE: A Windows the Uninstaller Cannot Trust
# DESCRIPTION:
# ergopti_uninstall.ps1 reads the identity of a file by a method of Windows that
# no document promises. On a system without the link code that holds it, it
# refuses and says what is missing: nothing is removed on a guess.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles 'namespace Bare { public class Shell { } } '
$Named = [System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
$Named::Add('Management.Automation.PSObject', ('Bare.Shell' -as [type]))
. (Join-Path $PSScriptRoot 'lib/uninstaller.ps1')

Test-Case 'a Windows without that link code is said to be one' {
	New-Application
	$File = Open-ErgoptiFileAnchor $World.Application
	try {
		$Said = ''; try { Get-ErgoptiFileIdentity $File } catch { $Said = $_.Exception.Message }
		Assert-Equal ($Said -match 'InternalSymbolicLinkLinkCodeMethods') $true $Said
	} finally { $File.Dispose() }
}

Complete-Test
