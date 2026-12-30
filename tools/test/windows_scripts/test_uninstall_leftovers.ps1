# tools/test/windows_scripts/test_uninstall_leftovers.ps1

# ==============================================================================
# MODULE: What the Application Leaves Behind
# DESCRIPTION:
# Which startup shortcuts and data folders ergopti_uninstall.ps1 deletes: its own,
# and never a foreign one, a link's target, or a folder of another name. Every
# folder here is one of the case's own, behind the fence of lib/uninstaller.ps1.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/uninstaller.ps1')

<#
.SYNOPSIS
Writes a startup shortcut to a target.
#>
function Add-Shortcut([string]$Name, [string]$Target = $World.Application, [string]$Arguments = '') {
	$Path = "$($World.Folder)/Startup/$Name"
	Write-Fixture $Path 'shortcut'
	[Link]::Written[$Path] = [string[]]@($Target, $Arguments)
}

<#
.SYNOPSIS
Cleans the startup folder; gives the warnings.
#>
function Clear-Startup([string]$Program = $World.Application) {
	return ,@(Remove-ErgoptiStartupShortcuts $Program "$($World.Folder)/Startup" 3>&1 | ForEach-Object { [string]$_ })
}

Test-Case 'every shortcut to the application goes, whatever its name' {
	New-Application
	Add-Shortcut 'App.lnk'; Add-Shortcut 'My keyboard.LNK'
	Write-Fixture "$($World.Folder)/Startup/notes.txt" 'mine'
	[void][System.IO.Directory]::CreateDirectory("$($World.Folder)/Startup/folder.lnk")
	Assert-Equal (Clear-Startup) @()
	Assert-Equal (Get-Files "$($World.Folder)/Startup") @('notes.txt')
	Assert-Equal ([System.IO.Directory]::Exists("$($World.Folder)/Startup/folder.lnk")) $true 'a folder is no shortcut'
	Assert-Equal @([Machine]::Released) @('Link', 'Shell', 'Link', 'Shell') 'each object of the Shell is let go'
}

Test-Case 'a shortcut to something else, or with words of its own, stays' {
	New-Application
	Add-Shortcut 'Other.lnk' '/other/App.exe'; Add-Shortcut 'Debug.lnk' $World.Application '--debug'
	Assert-Equal (Clear-Startup) @('Foreign startup entry retained.', 'Foreign startup entry retained.')
	Assert-Equal (Get-Files "$($World.Folder)/Startup") @('Debug.lnk', 'Other.lnk')
	Assert-Equal @([Machine]::Released).Count 4 'each object of the Shell is let go'
}

Test-Case 'a linked shortcut stays, and what it leads to too' {
	New-Application
	Write-Fixture "$($World.Folder)/elsewhere.lnk" 'theirs'
	[void][System.IO.File]::CreateSymbolicLink("$($World.Folder)/Startup/App.lnk", "$($World.Folder)/elsewhere.lnk")
	Assert-Equal (Clear-Startup) @('Linked startup entry retained.')
	Assert-Equal (Get-Files "$($World.Folder)/Startup") @('App.lnk')
}

Test-Case 'two spellings of one path are the same program' {
	New-Application
	Add-Shortcut 'App.lnk' '/short name/App.exe'
	Assert-Equal (Clear-Startup '/SHORT~1/x/../App.exe') @()
	Assert-Equal (Get-Files "$($World.Folder)/Startup") @()
}

Test-Case 'a startup folder that is not there is nothing to clean' {
	New-Application
	Remove-ErgoptiStartupShortcut $World.Application "$($World.Folder)/Startup/absent.lnk"
	Remove-ErgoptiStartupShortcuts $World.Application ''
	Remove-ErgoptiStartupShortcuts $World.Application "$($World.Folder)/absent"
	Assert-Equal @([Machine]::Released) @()
	Assert-Refused { Remove-ErgoptiStartupShortcuts $World.Application $World.Application } 'The Startup path is not a directory.'
}

<#
.SYNOPSIS
Erases data folders of the case; gives those that remain, by their path under its folder.
#>
function Clear-Data([string[]]$Folders, [string[]]$Names = @('Ergoptia', 'Ergopti')) {
	$Left = Remove-ErgoptiDataFolders $Folders $Names
	return ,@($Left | ForEach-Object { $_.Replace($World.Folder + '/', '') })
}

Test-Case 'the folders of the application go with all they hold' {
	New-Application
	Write-Fixture "$($World.Folder)/a/Ergoptia/one/two/file" 'x'; Write-Fixture "$($World.Folder)/b/ergopti/.hidden" 'x'
	[void][System.IO.Directory]::CreateDirectory("$($World.Folder)/a/Ergoptia/empty")
	Assert-Equal (Clear-Data @("$($World.Folder)/a/Ergoptia", '', "$($World.Folder)/b/ergopti", "$($World.Folder)/absent/Ergoptia")) @()
	Assert-Equal @([System.IO.Directory]::GetDirectories($World.Folder, 'Erg*', 'AllDirectories')).Count 0 'the folders'
	Assert-Equal ([System.IO.Directory]::Exists("$($World.Folder)/a")) $true 'the folder above stays'
}

Test-Case 'a link inside is removed, never followed' {
	New-Application
	Write-Fixture "$($World.Folder)/mine/kept" 'x'
	Write-Fixture "$($World.Folder)/Ergoptia/file" 'x'
	[void][System.IO.Directory]::CreateSymbolicLink("$($World.Folder)/Ergoptia/folder", "$($World.Folder)/mine")
	[void][System.IO.File]::CreateSymbolicLink("$($World.Folder)/Ergoptia/link", "$($World.Folder)/mine/kept")
	Assert-Equal (Clear-Data @("$($World.Folder)/Ergoptia")) @()
	Assert-Equal (Get-Files $World.Folder) @('app/App.exe', 'mine/kept') 'what the links led to'
}

Test-Case 'a folder that is not plainly the application''s is left and named' {
	New-Application
	Write-Fixture "$($World.Folder)/Documents/kept" 'x'; Write-Fixture "$($World.Folder)/Ergoptia" 'a file'
	Write-Fixture "$($World.Folder)/real/kept" 'x'
	[void][System.IO.Directory]::CreateSymbolicLink("$($World.Folder)/Ergopti", "$($World.Folder)/real")
	Assert-Equal (Clear-Data @("$($World.Folder)/Documents", "$($World.Folder)/Ergoptia", "$($World.Folder)/Ergopti", "absent-$PID/Ergoptia", "$($World.Folder)/x/../Ergoptia", "$($World.Folder)/Ergopti\")) @(
		'Documents', 'Ergoptia', 'Ergopti', "absent-$PID/Ergoptia", 'x/../Ergoptia', 'Ergopti\')
	Assert-Equal (Clear-Data @("$($World.Folder)/Documents") @('', $null)) @('Documents') 'an empty name names nothing'
	Assert-Equal (Clear-Data @("a$([char]0)b")) @("a$([char]0)b") 'a path Windows would refuse'
	Assert-Equal (Get-Files $World.Folder) @('Documents/kept', 'Ergopti/kept', 'Ergoptia', 'app/App.exe', 'real/kept') 'the files, one of them through its link too'
}

Test-Case 'a folder that could not be emptied is said to remain' {
	New-Application
	Write-Fixture "$($World.Folder)/a/Ergoptia/file" 'x'; Write-Fixture "$($World.Folder)/b/Ergopti/file" 'x'
	$Real = ${function:Remove-ErgoptiTreeWithoutLinks}
	$Said = [System.IO.StringWriter]::new(); $Before = [Console]::Error; [Console]::SetError($Said)
	${function:Remove-ErgoptiTreeWithoutLinks} = { param([string]$Folder) if ($Folder -match '/a/') { throw 'held' }; & $Real $Folder }
	try { $Left = Clear-Data @("$($World.Folder)/a/Ergoptia", "$($World.Folder)/b/Ergopti") }
	finally { ${function:Remove-ErgoptiTreeWithoutLinks} = $Real; [Console]::SetError($Before) }
	Assert-Equal @($Left, $Said.ToString().Trim()) @(@('a/Ergoptia'), 'Data folder not erased: held') 'the next one is still erased'
}

Complete-Test
