# tools/test/windows_scripts/test_install_keyboard_layout.ps1

# ==============================================================================
# MODULE: The Elevated Layout Installer, Over a Windows in Memory
# DESCRIPTION:
# What install_keyboard_layout.ps1 leaves in System32, SysWOW64 and the registry
# and what it answers: a first install, one over an older one, a removal, and
# each refusal, which must leave the machine as it was.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/registry.ps1')
. (Join-Path $PSScriptRoot 'lib/layout_installer.ps1')

Test-Case 'a first install puts both builds and every value in place' {
	New-Machine
	Set-RegistryKey "$Layouts\0000040c" @{ 'Layout File' = 'KBDFR.DLL' }
	Set-RegistryKey "$Layouts\a0000409" @{ 'Layout File' = 'other.dll'; 'Layout Id' = '00c0' }
	Set-RegistryKey "$Layouts\00010409" @{ 'Layout Id' = '0002' }
	Set-RegistryKey "$Layouts\00020409" @{ 'Layout Id' = 'not hexadecimal' }
	Assert-Outcome (Invoke-Installer 'install') 0 '{"status":"installed","klid":"A000040C","message":""}'
	Assert-Equal (Get-Tree) @('System32/kbdergop.dll=amd64 build', 'SysWOW64/kbdergop.dll=wow64 build') 'the system folders'
	$Key = $Registry["$Layouts\A000040C"]
	Assert-Equal $Key.Count 4 'the number of values'
	Assert-Equal $Key['Layout File'] 'String:kbdergop.dll'
	Assert-Equal $Key['Layout Text'] 'String:Ergopti'
	Assert-Equal $Key['Layout Display Name'] 'ExpandString:@%SystemRoot%\system32\kbdergop.dll,-1000'
	Assert-Equal $Key['Layout Id'] 'String:00c1'
	Assert-Equal ([Machine]::Deletions) @() 'nothing was replaced, so nothing waits for a restart'
}

Test-Case 'the first layout of a machine that has none is number one' {
	New-Machine
	[void](Invoke-Installer 'install')
	Assert-Equal $Registry["$Layouts\A000040C"]['Layout Id'] 'String:0001'
}

Test-Case 'a machine of one build receives that one' {
	New-Machine 'x86'
	[Machine]::System64 = $false
	[Machine]::Process64 = $false
	Assert-Outcome (Invoke-Installer 'install') 0 '{"status":"installed","klid":"A000040C","message":""}'
	Assert-Equal (Get-Tree) @('System32/kbdergop.dll=x86 build') 'the system folders'
}

Test-Case 'an install over an older one keeps its identity and moves its files aside' {
	New-Machine
	Write-Fixture "$env:SystemRoot/System32/kbdergop.dll" 'old one'
	Set-RegistryKey "$Layouts\a005040c" @{ 'Layout File' = 'KBDERGOP.DLL'; 'Layout Id' = '00d7'; 'Layout Text' = 'Older' }
	Set-RegistryKey "$Layouts\a006040c" @{ 'Layout File' = 'kbdergop.dll'; 'Layout Id' = '00d8' }
	Assert-Outcome (Invoke-Installer 'install') 0 '{"status":"installed","klid":"A005040C","message":""}'
	Assert-Equal @($Registry.Keys).Count 3 'no key was added'
	Assert-Equal $Registry["$Layouts\a005040c"]['Layout Id'] 'String:00d7'
	Assert-Equal $Registry["$Layouts\a005040c"]['Layout Text'] 'String:Ergopti'
	Assert-Equal (Get-Tree) @('System32/kbdergop.dll.<aside>=old one', 'System32/kbdergop.dll=amd64 build',
		'SysWOW64/kbdergop.dll=wow64 build') 'the system folders'
	Assert-Equal ([Machine]::Deletions) @('System32/kbdergop.dll.<aside> null 4') 'the deletion at the next restart'
}

Test-Case 'a key without its number is given one' {
	New-Machine
	Set-RegistryKey "$Layouts\a005040c" @{ 'Layout File' = 'kbdergop.dll' }
	Set-RegistryKey "$Layouts\a006040c" @{ 'Layout Id' = '0ffe' }
	[void](Invoke-Installer 'install')
	Assert-Equal $Registry["$Layouts\a005040c"]['Layout Id'] 'String:0fff' 'the last number there is'
}

Test-Case 'a machine whose numbers are all used is told so' {
	New-Machine
	Set-RegistryKey "$Layouts\a006040c" @{ 'Layout Id' = '0fff' }
	Assert-Outcome (Invoke-Installer 'install') 1 '{"status":"failed","klid":"","message":"Every keyboard Layout Id is in use."}'
}

Test-Case 'a removal takes away every key of the layout and no other' {
	New-Machine
	Write-Fixture "$env:SystemRoot/System32/kbdergop.dll" 'ours'
	Write-Fixture "$env:SystemRoot/SysWOW64/kbdergop.dll" 'ours too'
	Write-Fixture "$env:SystemRoot/System32/kbdfr.dll" 'French'
	Set-RegistryKey "$Layouts\0000040c" @{ 'Layout File' = 'kbdfr.dll' }
	Set-RegistryKey "$Layouts\a000040c" @{ 'Layout File' = 'kbdergop.dll' }
	Set-RegistryKey "$Layouts\a001040c" @{ 'Layout File' = 'KbdErgop.dll' }
	Set-RegistryKey "$Layouts\a002040c" @{ 'Layout Text' = 'without a file' }
	Assert-Outcome (Invoke-Installer 'uninstall') 0 '{"status":"uninstalled","klid":"","message":""}'
	Assert-Equal (@($Registry.Keys) | Where-Object { $_ -ne $Architecture }) @("$Layouts\0000040c", "$Layouts\a002040c") 'the keys'
	Assert-Equal (Get-Tree) @('System32/kbdergop.dll.<aside>=ours', 'System32/kbdfr.dll=French',
		'SysWOW64/kbdergop.dll.<aside>=ours too') 'the system folders'
	Assert-Equal ([Machine]::Deletions).Count 2 'both files go at the next restart'
}

Test-Case 'a removal where nothing was installed succeeds' {
	New-Machine
	Assert-Outcome (Invoke-Installer 'uninstall') 0 '{"status":"uninstalled","klid":"","message":""}'
	Assert-Equal (Get-Tree) @() 'the system folders'
}

Test-Case 'a deletion Windows refuses to schedule is a failure that names the file and the code' {
	New-Machine
	Write-Fixture "$env:SystemRoot/System32/kbdergop.dll" 'old one'
	[Machine]::Schedules = $false
	$Result = Invoke-Installer 'install'
	Assert-Equal $Result.code 1
	$Path = [regex]::Escape((Join-Path (Join-Path $env:SystemRoot 'System32') 'kbdergop.dll'))
	$Message = ($Result.text | ConvertFrom-Json).message
	Assert-Equal ($Message -cmatch "^The previous $Path was moved to $Path\.[0-9a-f]{32}\.old but its deletion at restart could not be scheduled \(Win32 error 87\)\.`$") $true "the message « $Message »"
	Assert-Equal @($Registry.Keys).Count 1 'no key was written'
}

Test-Case 'an ordinary user is refused before anything moves' {
	New-Machine
	Write-Fixture "$env:SystemRoot/System32/kbdergop.dll" 'old one'
	[Machine]::Administrator = $false
	Assert-Outcome (Invoke-Installer 'uninstall') 1 '{"status":"failed","klid":"","message":"The Ergopti system layout installer must run as administrator."}'
	Assert-Equal (Get-Tree) @('System32/kbdergop.dll=old one') 'the system folders'
	Assert-Equal ([Machine]::Roles) @('544 of the current user') 'the role asked for'
}

Test-Case 'a 32-bit PowerShell on a 64-bit Windows is refused' {
	New-Machine
	[Machine]::Process64 = $false
	Assert-Outcome (Invoke-Installer 'install') 1 '{"status":"failed","klid":"","message":"Run the 64-bit PowerShell: a 32-bit one cannot reach System32."}'
	Assert-Equal (Get-Tree) @() 'the system folders'
}

Test-Case 'a processor without a build is named' {
	New-Machine 'IA64'
	Assert-Outcome (Invoke-Installer 'install') 1 '{"status":"failed","klid":"","message":"Windows on IA64 has no Ergopti layout build."}'
}

Test-Case 'a package that lacks one build changes nothing at all' {
	New-Machine
	$Missing = Join-Path (Join-Path $World.Folder 'wow64') 'kbdergop.dll'
	[IO.File]::Delete($Missing)
	Write-Fixture "$env:SystemRoot/System32/kbdergop.dll" 'old one'
	Assert-Outcome (Invoke-Installer 'install') 1 ('{"status":"failed","klid":"","message":"The wow64 layout DLL is missing: ' + $Missing + '."}')
	Assert-Equal (Get-Tree) @('System32/kbdergop.dll=old one') 'the system folders'
	Assert-Equal @($Registry.Keys).Count 1 'no key was written'
}

Test-Case 'a value Windows refuses to write is a failure' {
	foreach ($Name in 'Layout File', 'Layout Text', 'Layout Display Name', 'Layout Id') {
		New-Machine
		$World.Denied = $Name
		try { Assert-Outcome (Invoke-Installer 'install') 1 '{"status":"failed","klid":"","message":"Requested registry access is not allowed."}' }
		finally { $World.Denied = $null }
	}
}

Test-Case 'a description without a name installs nothing' {
	New-Machine
	$Spec = Join-Path $World.Folder 'spec.json'
	Write-Fixture $Spec '{"language_id":"040C","architectures":{"AMD64":{"system32":"amd64"}}}'
	$Result = Invoke-Installer 'install' $Spec
	Assert-Outcome $Result 1 '{"status":"failed","klid":"","message":"The property ''dll_name'' cannot be found on this object. Verify that the property exists."}'
	Assert-Equal (Get-Tree) @() 'the system folders'
}

Test-Case 'the call that schedules a deletion is the one Windows exports' {
	New-Machine
	[void](Invoke-Installer 'uninstall')
	$Import = $World.Declared.GetMethod('MoveFileEx')
	Assert-Equal (@($Import.GetParameters() | ForEach-Object { $_.ParameterType.Name }) -join ' ') 'String IntPtr Int32'
	$Declared = $Import.GetCustomAttributes([Runtime.InteropServices.DllImportAttribute], $false)[0]
	Assert-Equal @($Declared.Value, [string]$Declared.CharSet, $Declared.SetLastError) @('kernel32.dll', 'Unicode', $true)
}

Complete-Test
