# tools/test/windows_scripts/test_uninstall.ps1

# ==============================================================================
# MODULE: The Uninstaller as the Application Starts It
# DESCRIPTION:
# ergopti_uninstall.ps1 run whole, from the temporary copy the driver makes: when
# it acts, what the user is shown when it could not, and what it leaves. All it
# erases is of the case's own folder, behind the fence of lib/uninstaller.ps1.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/uninstaller.ps1')

$Forms = 'System.Windows.Forms, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089'
$VisualBasic = 'Microsoft.VisualBasic, Version=10.0.0.0, Culture=neutral, PublicKeyToken=b03f5f7f11d50a3a'

<#
.SYNOPSIS
Runs the uninstaller; gives its status, its words and the files left.
#>
function Invoke-Uninstall([hashtable]$Change = @{}, [string]$Name = 'ergopti-uninstall-0af9.ps1') {
	$Copy = "$($World.Folder)/$Name"
	[System.IO.File]::Copy($Uninstaller, $Copy, $true)
	$Given = @{ ParentHandle = 41; ReadyName = 'ready'; CommitName = 'commit'; Executable = $World.Application; ExpectedHash = $World.Digest; FailureTitle = 'Title'; FailureText = 'It failed.' }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	$Said = [System.IO.StringWriter]::new(); $Before = [Console]::Error; [Console]::SetError($Said)
	$ErrorActionPreference = 'Continue'
	$global:LASTEXITCODE = 0
	try { $Printed = & $Copy @Given } finally { [Console]::SetError($Before) }
	Assert-Equal $Printed $null 'what it prints'
	return @{ code = $LASTEXITCODE; said = $Said.ToString().Trim(); files = Get-Files $World.Folder }
}

# The type that recycles is found under its whole name, so it is the real one here too,
# and it refuses: only Windows has a Recycle Bin. What the script does after a recycle
# that worked, the erasure of the data among it, can only be tried there.
Test-Case 'once it said yes and ended, the application is recycled, or keeps its place' {
	New-Application
	Write-Fixture "$($World.Folder)/Startup/App.lnk" 'shortcut'; [Link]::Written["$($World.Folder)/Startup/App.lnk"] = [string[]]@($World.Application, '')
	[Desk]::Driver = 'commit'
	[void][Desk]::Ended[41].Set()
	$Run = Invoke-Uninstall
	Assert-Equal @($Run.code, $Run.said) @(1, 'Exception calling "DeleteFile" with "4" argument(s): "UI not available for copy or move"')
	Assert-Equal $Run.files @('app/App.exe') 'its shortcut and the copy of the script are gone, not itself'
	Assert-Equal @([Machine]::Loaded) @($VisualBasic, $Forms) 'what is loaded'
	Assert-Equal @([Machine]::Boxes) @('Title: It failed.') 'what the user is shown'
	Assert-Equal @([Desk]::Owned) @('41 owned') 'the handle of the application is ours to close'
	Assert-Equal @(@([Desk]::Told), [Desk]::Open) @(@('ready'), 0) 'the events'
}

Test-Case 'an application that ends without saying yes keeps everything, silently' {
	New-Application
	Write-Fixture "$($World.Folder)/Ergoptia/kept" 'x'
	[Desk]::Driver = ''
	$Run = Invoke-Uninstall @{ EraseData = $true; DataFolders = "$($World.Folder)/Ergoptia"; AppFolderNames = 'Ergoptia' }
	Assert-Equal @($Run.code, $Run.said, $Run.files) @(0, '', @('Ergoptia/kept', 'app/App.exe'))
	Assert-Equal @(@([Machine]::Boxes), [Desk]::Open) @(@(), 0)
}

Test-Case 'a refusal is written, shown and told by the status' {
	foreach ($Handle in 0, -1) {
		New-Application
		$Run = Invoke-Uninstall @{ ParentHandle = $Handle }
		Assert-Equal @($Run.code, $Run.said, $Run.files) @(1, 'An exact parent process handle is required.', @('app/App.exe'))
		Assert-Equal @(@([Machine]::Boxes), @([Desk]::Told)) @(@('Title: It failed.'), @())
	}
	New-Application
	$Run = Invoke-Uninstall @{ ExpectedHash = '0' * 64 }
	Assert-Equal @($Run.code, $Run.said, $Run.files, [Desk]::Open) @(1, 'The executable changed after confirmation.', @('app/App.exe'), 0)
}

Test-Case 'only the temporary copy of the script erases itself' {
	foreach ($Name in 'ergopti_uninstall.ps1', 'xergopti-uninstall-0af9.ps1', 'ergopti-uninstall-0afg.ps1') {
		New-Application
		[Desk]::Driver = ''
		Assert-Equal ((Invoke-Uninstall @{} $Name).files -ccontains $Name) $true $Name
	}
}

Complete-Test
