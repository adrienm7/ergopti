# tools/test/windows_scripts/test_uninstall_erase.ps1

# ==============================================================================
# MODULE: The Uninstaller When Everything Goes
# DESCRIPTION:
# ergopti_uninstall.ps1 run whole with a Recycle Bin that takes the application:
# the data goes only when the user chose it, and what stays is named. Every
# folder is one of the case's own, behind the fence of lib/uninstaller.ps1.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/uninstaller.ps1')
Assert-Equal @(@([Machine]::Boxes), @([Machine]::Loaded)) @(@(), @()) 'reading its functions starts nothing'

<#
.SYNOPSIS
Uninstalls an application whose user agreed; gives the status, the words, the files left and the boxes.
#>
function Invoke-Uninstall([hashtable]$Change = @{}) {
	$Copy = "$($World.Folder)/ergopti-uninstall-0af9.ps1"
	[System.IO.File]::Copy($Uninstaller, $Copy, $true)
	$Given = @{ ParentHandle = 41; ReadyName = 'ready'; CommitName = 'commit'; Executable = $World.Application; ExpectedHash = $World.Digest; FailureTitle = 'Title'; FailureText = 'It failed.'; EraseIncompleteText = 'Left: {1}'; AppFolderNames = 'Current|Former' }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	[void][Desk]::Ended[$Given.ParentHandle].Set()
	[Desk]::Driver = 'commit'
	$Said = [System.IO.StringWriter]::new(); $Before = [Console]::Error; [Console]::SetError($Said)
	$ErrorActionPreference = 'Continue'; $global:LASTEXITCODE = 0
	$Place = Get-Location
	try { $Printed = & $Copy @Given; $World.Place = (Get-Location).Path } finally { [Console]::SetError($Before); Set-Location $Place }
	Assert-Equal $Printed $null 'what it prints'
	return @{ code = $LASTEXITCODE; said = $Said.ToString().Trim(); files = Get-Files $World.Folder; boxes = @([Machine]::Boxes) }
}

# The bin is looked for at the root of the disk, which no test writes to.
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq '$Recycle.Bin\S-1-5-21-7') { return [Machine]::BinFolder }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}
$Data = { foreach ($Name in 'a/Current', 'b/Former', 'Documents') { Write-Fixture "$($World.Folder)/$Name/kept" 'x' } }
$All = { param($Names) (@($Names) | ForEach-Object { "$($World.Folder)/$_" }) -join '|' }

Test-Case 'the application goes, its data only when the user chose it' {
	New-Application; & $Data
	$Run = Invoke-Uninstall @{ DataFolders = (& $All 'a/Current', 'b/Former') }
	Assert-Equal @($Run.code, $Run.said, $Run.files, $Run.boxes) @(0, '', @('Documents/kept', 'a/Current/kept', 'b/Former/kept', 'bin/$RABC123.exe'), @())
	Assert-Equal @([Machine]::Recycled) @('OnlyErrorDialogs SendToRecycleBin ThrowException')
	New-Application; & $Data
	$Run = Invoke-Uninstall @{ EraseData = $true; DataFolders = (& $All 'a/Current', 'b/Former') }
	Assert-Equal @($Run.code, $Run.said, $Run.files, $Run.boxes) @(0, '', @('Documents/kept', 'bin/$RABC123.exe'), @())
	$Temporary = [System.IO.Path]::GetTempPath()
	Assert-Equal @($World.Place, ('Environment' -as [type])::CurrentDirectory) @($Temporary.TrimEnd('/'), $Temporary) 'it stands in none of the folders'
	Assert-Equal @([Desk]::Open, @([Machine]::Loaded).Count) @(0, 1)
}

Test-Case 'data that stays is named to the user' {
	New-Application; & $Data
	$Run = Invoke-Uninstall @{ EraseData = $true; DataFolders = (& $All 'Documents', 'a/Current', 'app') }
	Assert-Equal @($Run.code, $Run.boxes, $Run.files) @(1, @("Title: Left: $($World.Folder)/Documents`n$($World.Folder)/app"), @('Documents/kept', 'b/Former/kept', 'bin/$RABC123.exe'))
	Assert-Equal @([Machine]::Loaded)[1] 'System.Windows.Forms, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089'
}

Test-Case 'one folder that stays is enough to say so' {
	New-Application; & $Data
	Assert-Equal @((Invoke-Uninstall @{ EraseData = $true; DataFolders = (& $All 'Documents') }).code, @([Machine]::Boxes)) @(1, @("Title: Left: $($World.Folder)/Documents"))
}

Test-Case 'the application has a minute to answer, and one to end' {
	New-Application
	[Desk]::Ended[1] = [System.Threading.EventWaitHandle]::new($false, 'ManualReset')
	Assert-Equal @((Invoke-Uninstall @{ ParentHandle = 1 }).code, @([Desk]::Limits)) @(0, @(60000, 60000))
	Assert-Equal @([Desk]::Replaced | ForEach-Object { $_.IsClosed }) @($true) 'the handle it replaced is closed'
}

Test-Case 'a file it read or followed is let go' {
	New-Application
	Assert-Equal ([Machine]::Reading) 0 'the application, once its digest is known'
	$Held = "$($World.Folder)/app/x.exe"; Write-Fixture $Held 'x'
	$Said = [System.IO.StringWriter]::new(); $Before = [Console]::Error; [Console]::SetError($Said)
	try {
		Restore-ErgoptiQuarantinedName $Held "$($World.Folder)/app/y.exe" 'another'
		Assert-Equal @(@([Machine]::Opened).Count, [Machine]::Closed) @(1, 1)
		Restore-ErgoptiQuarantinedName "$($World.Folder)/absent" "$($World.Folder)/app/y.exe" 'another'
		Restore-ErgoptiQuarantinedName $Held $World.Application 'another'
	} finally { [Console]::SetError($Before) }
	Assert-Equal @(@([Machine]::Opened).Count, $Said.ToString()) @(1, '') 'nothing is opened, nor said, when there is nothing to give back'
}

Test-Case 'a shortcut the Shell cannot read is told by the Shell' {
	New-Application
	Write-Fixture "$($World.Folder)/Startup/unreadable.lnk" 'x'
	Assert-Refused { Remove-ErgoptiStartupShortcuts $World.Application "$($World.Folder)/Startup" } 'Exception calling "CreateShortcut" with "1" argument(s): "The Shell cannot read it."'
	Assert-Equal @([Machine]::Released) @('Shell')
}

Test-Case 'one path written another way, or an empty one, stops nothing' {
	New-Application; & $Data
	Assert-Equal (Remove-ErgoptiDataFolders @('', "$($World.Folder)/b/../a/Current", "$($World.Folder)/b/Former") @('Current', 'Former')) @("$($World.Folder)/b/../a/Current")
	Assert-Equal (Get-Files $World.Folder) @('Documents/kept', 'a/Current/kept', 'app/App.exe')
	$Odd = "$($World.Folder)/$([char]0)/Current"
	Assert-Equal (Remove-ErgoptiDataFolders @($Odd) @('Current')) @($Odd) 'one Windows cannot read is named'
}

Complete-Test
