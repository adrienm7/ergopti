# tools/test/windows_scripts/test_uninstall_removal.ps1

# ==============================================================================
# MODULE: The Removal of the Application
# DESCRIPTION:
# What Invoke-ErgoptiRemoval recycles: the file the user confirmed, that very one,
# and nothing when it changed, was replaced, or belongs to a source checkout.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/uninstaller.ps1')

$Changed = 'The executable changed after confirmation.'

<#
.SYNOPSIS
Removes the application with the steps a case changes; the bin is a folder of the case.
#>
function Remove-Application([hashtable]$Steps = @{}) {
	$World.Order = [Collections.Generic.List[string]]::new()
	$Given = @{ Path = $World.Application; Hash = $World.Digest; Authorize = { $World.Order.Add('ask'); $true }; WaitOwner = { $World.Order.Add('wait'); $true }
		Recycle = { param($Item) $World.Order.Add('recycle ' + ([System.IO.Path]::GetFileName($Item) -creplace '[0-9a-f]{32}', '<token>')); $World.Quarantine = $Item; [Machine]::Recycle($Item) }
		Unregister = { param($Item) $World.Order.Add('unregister ' + [System.IO.Path]::GetFileName($Item)) }
		Released = { param($Item) $World.Order.Add('released ' + [System.IO.Path]::GetFileName($Item)) }
		Locate = { param($Item, $Identity) $World.Order.Add('locate'); Find-ErgoptiRecycledIdentity ([Machine]::BinFolder) $Identity } }
	foreach ($Key in $Steps.Keys) { $Given[$Key] = $Steps[$Key] }
	return Invoke-ErgoptiRemoval @Given
}

Test-Case 'the confirmed file goes to the Recycle Bin once the application has ended' {
	New-Application
	Assert-Equal (Remove-Application) $true
	Assert-Equal @($World.Order) @('ask', 'wait', 'unregister App.exe', 'released App.exe', 'recycle .ergopti-uninstall-<token>.exe', 'locate') 'the order'
	Assert-Equal (Get-Files $World.Folder) @('bin/$RABC123.exe') 'the files'
	Assert-Equal ([System.IO.Path]::GetDirectoryName($World.Quarantine)) "$($World.Folder)/app" 'it leaves from its own folder'
	Assert-Equal @([Machine]::Opened) @('pin Read', 'anchor ReadAttributes, Synchronize / ReadWrite, Delete', 'anchor ReadAttributes, Synchronize / ReadWrite, Delete', 'anchor ReadAttributes, Synchronize / ReadWrite, Delete') 'how the file is held'
	Assert-Equal ([Machine]::Closed) 4 'everything is let go'
}

Test-Case 'a user who says no, or an application that stays, keeps it' {
	New-Application
	Assert-Equal (Remove-Application @{ Authorize = { $false } }) $false
	Assert-Equal @($World.Order) @() 'nothing else is done'
	Assert-Refused { Remove-Application @{ WaitOwner = { $false } } } 'The application did not finish shutting down.'
	Assert-Equal (Get-Files $World.Folder) @('app/App.exe') 'the files'
}

Test-Case 'only a confirmed program file outside a checkout is removed' {
	New-Application
	$Check = { param($Path = $World.Application, $Hash = $World.Digest) Assert-ErgoptiRemovalTarget $Path $Hash }
	& $Check
	& $Check $World.Application $World.Digest.ToUpperInvariant()
	Write-Fixture "$($World.Folder)/app/App.txt" 'application'
	foreach ($Pair in @('App.exe', $World.Digest), @("$($World.Folder)/app/App.txt", $World.Digest), @($World.Application, ''), @($World.Application, ('0' * 63)), @($World.Application, ('0' * 65)), @($World.Application, ('g' * 64))) {
		Assert-Refused { & $Check $Pair[0] $Pair[1] } 'Invalid executable removal identity.'
	}
	Assert-Refused { & $Check $World.Application ('0' * 64) } $Changed
	[void][System.IO.Directory]::CreateDirectory("$($World.Folder)/folder.exe")
	Assert-Refused { & $Check "$($World.Folder)/folder.exe" } 'The removal target is not a file.'
	[void][System.IO.File]::CreateSymbolicLink("$($World.Folder)/app/link.exe", $World.Application)
	Assert-Refused { & $Check "$($World.Folder)/app/link.exe" } 'The executable path crosses a reparse point.'
	[void][System.IO.Directory]::CreateSymbolicLink("$($World.Folder)/other", "$($World.Folder)/app")
	Assert-Refused { & $Check "$($World.Folder)/other/App.exe" } 'The executable path crosses a reparse point.'
	[void][System.IO.Directory]::CreateDirectory("$($World.Folder)/.git")
	Assert-Refused { & $Check } 'Refusing an executable inside a source checkout.'
}

Test-Case 'a file that changed while the user read is kept' {
	New-Application
	Assert-Refused { Remove-Application @{ WaitOwner = { [System.IO.File]::WriteAllText($World.Application, 'another'); $true } } } $Changed
	Assert-Equal @($World.Order) @('ask') 'the shortcut stays too'
	Assert-Equal ([Machine]::Closed) 1 'and it is let go'
}

Test-Case 'a file put under the same name is never the one recycled' {
	$Swap = { param($Item) [System.IO.File]::Move($Item, "$Item.gone"); [System.IO.File]::WriteAllText($Item, 'application') }
	New-Application
	Assert-Refused { Remove-Application @{ Unregister = $Swap } } 'The executable changed under its pin.'
	Assert-Equal ([Machine]::Closed) 2 'both are let go'
	New-Application
	Assert-Refused { Remove-Application @{ Released = $Swap } } 'The executable was replaced before its quarantine; nothing was recycled.'
	Assert-Equal (Get-Files $World.Folder) @('app/App.exe', 'app/App.exe.gone') 'their file has its name back'
	Assert-Equal ([Machine]::Closed) 3 'all are let go'
}

Test-Case 'an application the Recycle Bin refuses keeps its name' {
	foreach ($Pair in @('keeps', 'The quarantined executable was not recycled.'), @('refuses', 'Exception calling "Recycle" with "1" argument(s): "The recycle was canceled."')) {
		New-Application
		[Machine]::Bin = $Pair[0]
		Assert-Refused { Remove-Application } $Pair[1]
		Assert-Equal (Get-Files $World.Folder) @('app/App.exe') "the user can still start it when the bin $($Pair[0])"
	}
}

Test-Case 'a name another program took meanwhile, or a file that is not ours, is left alone' {
	New-Application
	Assert-Refused { Remove-Application @{ Recycle = { param($Item) [System.IO.File]::WriteAllText($World.Application, 'theirs'); throw 'refused' } } } 'refused'
	Assert-Equal (Get-Files $World.Folder) @('app/.ergopti-uninstall-<token>.exe', 'app/App.exe') 'both files'
	Assert-Equal ([System.IO.File]::ReadAllText($World.Application)) 'theirs'
	New-Application
	Assert-Refused { Remove-Application @{ Recycle = { param($Item) [System.IO.File]::Move($Item, "$Item.gone"); [System.IO.File]::WriteAllText($Item, 'theirs'); throw 'refused' } } } 'refused'
	Assert-Equal ([System.IO.File]::Exists($World.Application)) $false 'a foreign file never takes the name of the application'
}

Test-Case 'a name that cannot be given back is written, and the first refusal still told' {
	New-Application
	$Said = [System.IO.StringWriter]::new(); $Before = [Console]::Error; [Console]::SetError($Said)
	try { Assert-Refused { Remove-Application @{ Recycle = { [Machine]::Identifies = $false; throw 'refused' } } } 'refused' } finally { [Console]::SetError($Before) }
	Assert-Equal ($Said.ToString().Trim().Replace("$($World.Folder)/", '') -creplace '[0-9a-f]{32}', '<token>') 'The application stays at app/.ergopti-uninstall-<token>.exe: The file identity could not be read.'
}

Test-Case 'a Recycle Bin that took another file is not a success' {
	New-Application
	[Machine]::Bin = 'copies'
	Assert-Refused { Remove-Application } 'The recycled file is not the confirmed executable; check the Recycle Bin.'
	Assert-Equal ([Machine]::Closed) 4 'the copy was looked at, and all let go'
}

Test-Case 'the file is looked for in the bin of this user, on its own disk' {
	Assert-Equal (Get-ErgoptiRecycleBinFolder '/somewhere/App.exe') '/$Recycle.Bin/S-1-5-21-7'
	New-Application
	$World.Bin = $null
	$Real = ${function:Find-ErgoptiRecycledIdentity}
	${function:Find-ErgoptiRecycledIdentity} = { param($Bin, $Identity) $World.Bin = $Bin; & $Real ([Machine]::BinFolder) $Identity }
	try {
		$Recycle = { param($Item) [Machine]::Recycle($Item) }
		Assert-Equal (Invoke-ErgoptiRemoval $World.Application $World.Digest { $true } { $true } $Recycle) $true
	} finally { ${function:Find-ErgoptiRecycledIdentity} = $Real }
	Assert-Equal $World.Bin '/$Recycle.Bin/S-1-5-21-7'
}

Test-Case 'the bin is searched entry by entry, past those Windows will not open' {
	New-Application
	$Bin = "$($World.Folder)/bin"
	Assert-Equal (Find-ErgoptiRecycledIdentity $Bin 'x') $null 'a bin that is not there'
	Write-Fixture "$Bin/`$R1.exe" 'one'; Write-Fixture "$Bin/`$R2.exe" 'two'; Write-Fixture "$Bin/`$R3.exe" 'three'; Write-Fixture "$Bin/`$I2.exe" 'record'
	$Name = { param($File) $Held = Open-ErgoptiFileAnchor $File; try { Get-ErgoptiFileIdentity $Held } finally { $Held.Dispose() } }
	$Second = & $Name "$Bin/`$R2.exe"
	$Third = & $Name "$Bin/`$R3.exe"
	Assert-Equal ($Second -cmatch '^[0-9a-f]{8}:[0-9a-f]{16}$') $true "the shape of an identity, $Second"
	[Machine]::Closed = 0
	Assert-Equal (Find-ErgoptiRecycledIdentity $Bin $Second) "$Bin/`$R2.exe"
	Assert-Equal (Find-ErgoptiRecycledIdentity $Bin (& $Name "$Bin/`$I2.exe")) $null 'the record beside it is not the file'
	$Real = ${function:Open-ErgoptiFileAnchor}
	${function:Open-ErgoptiFileAnchor} = { param([string]$Path) if ($Path -match 'R1') { throw [UnauthorizedAccessException]::new('no') }; if ($Path -match 'R2') { throw [System.IO.IOException]::new('busy') }; & $Real $Path }
	try { $Found = @(Find-ErgoptiRecycledIdentity $Bin $Third 3>&1) } finally { ${function:Open-ErgoptiFileAnchor} = $Real }
	Assert-Equal @($Found | ForEach-Object { [string]$_ }) @('Recycle Bin entry $R1.exe could not be compared: no', 'Recycle Bin entry $R2.exe could not be compared: busy', "$Bin/`$R3.exe")
}

Test-Case 'a file Windows cannot identify is not removed' {
	New-Application
	[Machine]::Identifies = $false
	Assert-Refused { Remove-Application } 'The file identity could not be read.'
	Assert-Equal @(@($World.Order), (Get-Files $World.Folder)) @(@('ask', 'wait'), @('app/App.exe'))
}

Complete-Test
