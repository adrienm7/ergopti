# tools/test/windows_scripts/test_ollama_files_root.ps1

# ==============================================================================
# MODULE: The Folder Ollama Is Kept In
# DESCRIPTION:
# When ollama_managed_files.ps1 trusts a folder with the program it will run: only
# one that this user alone, with Windows itself, can write or replace.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')

Test-Case 'a first use makes the folder private, signed, and holds the way to it' {
	New-Disk
	$Root = Open-OllamaManagedRoot $ManagedFolder
	Assert-Equal @($Root.path, $Root.versions) @($ManagedFolder, "$ManagedFolder\versions")
	Assert-Equal (Get-WindowsTree $ManagedFolder) @('root-owner.json', 'versions')
	foreach ($Folder in $ManagedFolder, "$ManagedFolder\versions") { Assert-Equal ([Drive]::List($Folder)) $Private $Folder }
	$Text = [System.IO.File]::ReadAllText([Drive]::At("$ManagedFolder\root-owner.json"))
	Assert-Equal $Text ('{"kind":"ollama-managed-root","owner_sid":"' + $Sid + '","identity":"' + $Root.identity + "`"}`n") 'the signature'
	Assert-Equal @([Drive]::Calls | Where-Object { $_ -match '^(?:hold folder|make)' }) @("hold folder $Local", 'hold folder C:\Profiles\me\AppData', 'hold folder C:\Profiles\me', 'hold folder C:\Profiles', 'hold folder C:\',
		"hold folder $Local\Ergoptia", "make protected $ManagedFolder", "hold folder $ManagedFolder", "make protected $ManagedFolder\versions", "hold folder $ManagedFolder\versions") 'every folder above is held, the nearest first'
	Assert-Equal @([Drive]::Calls | Where-Object { $_ -match 'root-owner' }) @("open CreateNew Write None $ManagedFolder\root-owner.json", "write $ManagedFolder\root-owner.json", "keep $ManagedFolder\root-owner.json", "read $ManagedFolder\root-owner.json") 'the signature is on the disk before it is read'
	Assert-Equal @([Drive]::Held).Count 8 'what is held'
	Close-OllamaManagedRoot $Root
	Assert-Equal @(@([Drive]::Held), $Root.handles.Count) @(@(), 0) 'what stays held'
	[Drive]::Calls.Clear()
	Use-Root { } $false
	Assert-Equal @([Drive]::Calls | Where-Object { $_ -match '^(?:make|write|create|open)' }) @() 'a second use writes nothing'
}

Test-Case 'a folder of the application that is missing is made on a first use only' {
	New-Disk
	[System.IO.Directory]::Delete([Drive]::At("$Local\Ergoptia"), $true)
	Assert-Closed { Use-Root { } $false } 'Cleanup and publication cannot create the managed root parent.'
	# The new folder has the list Windows gives it, which the test must write.
	$Real = ${function:Assert-OllamaTrustedParent}
	${function:Assert-OllamaTrustedParent} = { param([string]$Path) [Drive]::SetList($Path, "O:${Sid}D:(A;;FA;;;$Sid)"); & $Real $Path }
	try { Use-Root { } } finally { ${function:Assert-OllamaTrustedParent} = $Real }
	Assert-Equal (Get-WindowsTree $Local) @('Ergoptia', 'Ergoptia/ollama', 'Ergoptia/ollama/root-owner.json', 'Ergoptia/ollama/versions')
}

Test-Case 'a cleanup never makes what it was to clean' {
	New-Disk
	Assert-Closed { Use-Root { } $false } 'Cleanup and publication cannot create a replacement managed root.'
	Use-Root { }
	[System.IO.Directory]::Delete([Drive]::At("$ManagedFolder\versions"))
	Assert-Closed { Use-Root { } $false } 'Cleanup and publication cannot create a replacement versions directory.'
	Use-Root { }
	Assert-Equal ([Drive]::List("$ManagedFolder\versions")) $Private
}

Test-Case 'the folder is one of this user, right under theirs' {
	New-Disk
	$Words = 'The managed root must be one folder inside a direct child of the current user LocalApplicationData.'
	foreach ($Path in "$Local\ollama", "$Local\Ergoptia\a\ollama", 'C:\Profiles\you\AppData\Local\Ergoptia\ollama', 'C:\ollama') { Assert-Closed { Open-OllamaManagedRoot $Path } $Words }
	Assert-Refused { Open-OllamaManagedRoot 'ollama' } 'Managed paths must be absolute local Windows paths.'
	[Host]::Platform = 'Unix'
	try { Assert-Refused { Open-OllamaManagedRoot $ManagedFolder } 'Managed Ollama files require native Windows.' } finally { [Host]::Platform = 'Win32NT' }
}

Test-Case 'a folder another account may change is refused' {
	New-Disk
	Use-Root { }
	$Owner = 'The managed directory has untrusted owner or inheritance.'
	$Count = 'The managed directory has unexpected access grants.'
	$Grant = 'The managed directory grants an unexpected principal or right.'
	$Mine = "(A;OICI;FA;;;$Sid)"
	$System = '(A;OICI;FA;;;SY)'
	foreach ($Pair in @("O:BAD:P$System$Mine", $Owner), @("O:${Sid}D:$System$Mine", $Owner), @("O:${Sid}D:P$System$Mine!", $Owner), @("O:${Sid}D:P$Mine", $Count), @("O:${Sid}D:P$System$Mine(A;OICI;FA;;;BA)", $Count),
		@("O:${Sid}D:P$System(A;OICI;FA;;;S-1-5-21-8)", $Grant), @("O:${Sid}D:P$Mine$Mine", $Grant), @("O:${Sid}D:P$System(D;OICI;FA;;;$Sid)", $Grant), @("O:${Sid}D:P$System(A;OICIID;FA;;;$Sid)", $Grant),
		@("O:${Sid}D:P$System(A;OICI;120089;;;$Sid)", $Grant), @("O:${Sid}D:P$System(A;OI;FA;;;$Sid)", $Grant), @("O:${Sid}D:P$System(A;CI;FA;;;$Sid)", $Grant), @("O:${Sid}D:P$System(A;OICIIO;FA;;;$Sid)", $Grant)) {
		foreach ($Folder in $ManagedFolder, "$ManagedFolder\versions") {
			[Drive]::SetList($Folder, $Pair[0])
			Assert-Closed { Use-Root { } } $Pair[1]
			[Drive]::SetList($Folder, $Private)
		}
	}
	Use-Root { }
}

Test-Case 'the folder above may be read by others, never written' {
	New-Disk
	$Parent = "$Local\Ergoptia"
	$Refused = 'The managed root parent lets another principal write, delete or re-permission it.'
	foreach ($Who in 'S-1-5-21-8', 'S-1-1-0') {
		# Each single right that lets somebody replace the folder: write, append, attributes, children, delete, permissions, owner.
		foreach ($Right in '2', '4', '10', '40', '100', '10000', '40000', '80000') {
			[Drive]::SetList($Parent, "O:${Sid}D:(A;;FA;;;$Sid)(A;;$Right;;;$Who)")
			Assert-Closed { Use-Root { } } $Refused
		}
		[Drive]::SetList($Parent, "O:${Sid}D:(D;;FA;;;$Who)(A;OICI;1200A9;;;$Who)")
		Use-Root { }
	}
	foreach ($Owner in $Sid, 'SY', 'BA') { [Drive]::SetList($Parent, "O:${Owner}D:(A;;FA;;;SY)(A;;FA;;;BA)(A;;FA;;;$Sid)(A;OICIIO;FA;;;CO)"); Use-Root { } }
	[Drive]::SetList($Parent, "O:${Sid}D:(A;OICI;FA;;;CO)")
	Assert-Closed { Use-Root { } } $Refused
	[Drive]::SetList($Parent, "O:${Sid}D:(A;OICIIO;FA;;;S-1-5-21-8)")
	Assert-Closed { Use-Root { } } $Refused
	[Drive]::SetList($Parent, "O:S-1-5-21-8D:(A;;FA;;;$Sid)")
	Assert-Closed { Use-Root { } } 'The managed root parent has an untrusted owner.'
}

Test-Case 'a folder signed for another place or person is not ours' {
	New-Disk
	Use-Root { }
	$File = "$ManagedFolder\root-owner.json"
	$Signed = [System.IO.File]::ReadAllText([Drive]::At($File))
	foreach ($Pair in @('ollama-managed-root', 'ollama-other'), @($Sid, 'S-1-5-21-8'), @('"identity":"', '"identity":"0')) {
		Write-WindowsFile $File $Signed.Replace($Pair[0], $Pair[1])
		Assert-Closed { Use-Root { } } 'An existing managed root has no exact ownership receipt.'
	}
	[System.IO.File]::Delete([Drive]::At($File))
	Assert-Closed { Use-Root { } } ([ComponentModel.Win32Exception]::new(2).Message | ForEach-Object { "Exception calling `"OpenRegularFile`" with `"2`" argument(s): `"$_`"" })
}

Test-Case 'a folder that is a link is never used' {
	New-Disk
	[void][System.IO.Directory]::CreateDirectory([Drive]::At("$Local\elsewhere"))
	[void][System.IO.Directory]::CreateSymbolicLink([Drive]::At($ManagedFolder), [Drive]::At("$Local\elsewhere"))
	Assert-Closed { Use-Root { } } 'Exception calling "OpenDirectory" with "2" argument(s): "Untrusted managed directory shape."'
	Assert-Equal (Get-WindowsTree "$Local\elsewhere") @() 'nothing was written behind it'
}

Test-Case 'a folder Windows does not let go is owed, and said' {
	New-Disk
	$Root = Open-OllamaManagedRoot $ManagedFolder
	[Drive]::Refuse('close', '\versions', 1, 6)
	Assert-Refused { Close-OllamaManagedRoot $Root } 'The exact managed directory handles retain close debt.'
	Assert-Equal @($Root.handles.Count, @([Drive]::Held).Count) @(1, 1) 'the others are let go'
	Close-OllamaManagedRoot $Root
	[Drive]::Refuse('close', '\me', 1, 6)
	[Spoken]::Clear()
	[Drive]::SetList("$ManagedFolder\versions", 'O:BAD:P')
	Assert-Refused { Open-OllamaManagedRoot $ManagedFolder } 'The managed directory has untrusted owner or inheritance.'
	Assert-Equal @([Spoken]::Error().Trim(), @([Drive]::Held).Count) @('Managed root failure retained a native close debt.', 1)
}

Complete-Test
