# tools/test/windows_scripts/test_uninstall_no_reader.ps1

# ==============================================================================
# MODULE: A Windows the Uninstaller Cannot Trust
# DESCRIPTION:
# ergopti_uninstall.ps1 reads the identity of a file by a method of Windows that
# no document promises. On a system without the method that reads the identity of a file, it
# refuses and says what is missing: nothing is removed on a guess.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
# Loaded beside the doubles, which have a whole type of that name.
$Bare = "$($World.Root)/bare.dll"
Add-Type -OutputAssembly $Bare -TypeDefinition 'namespace Bare { public class Shell { } } namespace Microsoft.PowerShell.Commands { static class InternalSymbolicLinkLinkCodeMethods { } }'
[void][System.Reflection.Assembly]::LoadFrom($Bare)
$Named = [System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
$Named::Add('Management.Automation.PSObject', ('Bare.Shell' -as [type]))
. (Join-Path $PSScriptRoot 'lib/uninstaller.ps1')

Test-Case 'a Windows whose link code has no such method is said to be one' {
	New-Application
	$File = Open-ErgoptiFileAnchor $World.Application
	try {
		Assert-Refused { Get-ErgoptiFileIdentity $File } 'The file identity reader is unavailable.'
	} finally { $File.Dispose() }
}

Complete-Test
