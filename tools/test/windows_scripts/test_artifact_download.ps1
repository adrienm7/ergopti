# tools/test/windows_scripts/test_artifact_download.ps1

# ==============================================================================
# MODULE: The Download of a New Version
# DESCRIPTION:
# What Invoke-ErgoptiUpdaterArtifactDownload asks for and keeps: a whole file, one
# in several parts, one behind redirects or relays, and one another owner opened.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/download.ps1')
. (Join-Path $PSScriptRoot 'lib/artifact.ps1')

$First = 'GET https://release.example/a direct  body:False headers:True'

Test-Case 'a file that comes whole is written whole' {
	$env:ERGOPTI_USER_AGENT = 'Some-Updater/2.1'
	try { $Run = Invoke-Download (Send) } finally { $env:ERGOPTI_USER_AGENT = $null }
	Assert-Equal @($Run.said, $Run.size, $Run.file) @('', [int64]100, $Whole)
	Assert-Equal @($World.Told) @('capability', $First) 'what was asked of the network'
	Assert-Equal @($World.Asked) @('https://release.example/a 50000', 'https://release.example/a 50000') 'the route is chosen again once the system answered'
	Assert-Equal $Run.captures 0 'the capture folder is gone'
	Assert-Equal @($Run.state.Receipt.Count, $Run.state.CleanupDebt.Count, $Run.state.StagedExecutableOwned) @(0, 0, $true) 'the state'
	$Asked = $World.Parameters
	Assert-Equal @($Asked.started_tick, $Asked.deadline_ms, $Asked.max_response_bytes, $Asked.connect_timeout_ms, $Asked.body, $Asked.user_agent) @(
		[int64]900, 60000, [int64]100, 3000, '', 'Some-Updater/2.1') 'the limits and the name given to the engine'
	$Limits = (Get-Content $Defaults -Raw | ConvertFrom-Json).archive_transfer.transport
	Assert-Equal @($Asked.max_header_bytes, $Asked.revocation_best_effort) @($Limits.max_header_bytes, $Limits.revocation_best_effort) 'the limits of the shared file'
	Assert-Equal ($Asked.response_path -cmatch '/out/curl\.[0-9a-f]{32}/artifact\.bin$' -and $Asked.header_path -cmatch '/out/curl\.[0-9a-f]{32}/headers\.bin$') $true 'the capture files'
	Assert-Equal $World.Answer.child_quiesced $false 'nothing has answered for the engine yet'
}

Test-Case 'a cut file goes on from where it stopped' {
	$Transfer = @{ held = -1 }
	$Run = Invoke-Download (Send 0 40 @{ completed = $false; failure = 'network' }), (Send 40 70 @{ completed = $false }), (Send 70) @{} @{ Transfer = $Transfer }
	Assert-Equal @($Run.said, $Run.file) @('', $Whole)
	Assert-Equal @($World.Told) @('capability', $First, "$First Range:bytes=40-", "$First Range:bytes=70-") 'what was asked'
	Assert-Equal @([Native]::Slept) @(2000, 2000) 'the waits'
	Assert-Equal $Transfer.held ([int64]70) 'what the progress bar adds'
}

Test-Case 'a server that sends it all again replaces what was kept' {
	$Run = Invoke-Download (Send 0 40 @{ completed = $false }), (Send)
	Assert-Equal @($Run.said, $Run.file, $World.Told.Count) @('', $Whole, 3)
}

Test-Case 'each try starts again from the first address' {
	$To = { param($Where) Send 0 0 @{ status = 302; headers = @{ headers = @{ location = $Where } } } }
	$Run = Invoke-Download (& $To 'https://files.example/1'), (Send 0 40 @{ completed = $false }), (& $To '/2'), (& $To '/3'), (Send 40)
	Assert-Equal @($Run.said, $Run.file) @('', $Whole)
	Assert-Equal @($World.Told | ForEach-Object { $_ -replace '^GET (\S+).*?(Range.*)?$', '$1 $2' }) @('capability', 'https://release.example/a ', 'https://files.example/1 ',
		'https://release.example/a Range:bytes=40-', 'https://release.example/2 Range:bytes=40-', 'https://release.example/3 Range:bytes=40-')
}

Test-Case 'redirects end where they are no longer allowed, or lead nowhere good' {
	$To = { param($Headers) Send 0 0 @{ status = 307; headers = @{ headers = $Headers } } }
	$Next = & $To @{ location = '/b' }
	Assert-Equal (Invoke-Download $Next, $Next, $Next).said 'Artifact redirect was refused.' 'the third one'
	Assert-Equal (Invoke-Download (& $To @{})).said 'Artifact redirect was refused.' 'one without an address'
	Assert-Equal (Invoke-Download (& $To @{ location = 'http://files.example/' })).said 'Updater destination was refused.'
	foreach ($Status in 301, 302, 303, 308) { Assert-Equal (Invoke-Download (Send 0 0 @{ status = $Status; headers = @{ headers = @{ location = '/b' } } }), (Send)).file $Whole "$Status" }
}

Test-Case 'the next relay is tried when the first cannot be reached, and only then' {
	$Other = @{ Kind = 'proxy'; Endpoint = 'http://other.example:3128/'; Authentication = 'current_user_proxy_only' }
	$Run = Invoke-Download (Send 0 0 @{ completed = $false; status = 0; failover = $true }), (Send) @{ Routes = @($Relay, $Other) }
	Assert-Equal @($Run.said, $Run.file) @('', $Whole)
	Assert-Equal @($World.Told)[1..2] @('GET https://release.example/a proxy http://relay.example:8080/ body:False headers:True', 'GET https://release.example/a proxy http://other.example:3128/ body:False headers:True')
	$Run = Invoke-Download (Send 0 0 @{ completed = $false; status = 0 }) @{ Routes = @($Relay, $Other) }
	Assert-Equal @($Run.said, $World.Told.Count) @('Artifact transport was refused.', 2)
	Assert-Equal $Run.state.Receipt @{ backend = 'winhttp'; stage = 'said of /a' } 'the first relay is the one told'
}

Test-Case 'a page the relay wrote itself is never the file' {
	$Run = Invoke-Download (Send 0 100 @{ proxy_answered = $true }) @{ Routes = @($Relay) }
	Assert-Equal @($Run.said, $Run.file) @('All artifact routes were refused.', $null)
	Assert-Equal $Run.state.Receipt.stage 'said of /a'
}

Test-Case 'a relay needs the sign-in of Windows, a direct route does not' {
	Assert-Equal (Invoke-Download (Send) @{ Sspi = $false }).file $Whole
	$Run = Invoke-Download (Send) @{ Sspi = $false; Routes = @($Relay) }
	Assert-Equal @($Run.said, $World.Told.Count) @('The integrated proxy authentication providers are unavailable.', 1)
}

Test-Case 'an address the user keeps from the relay is asked directly' {
	foreach ($Name in 'no_proxy', 'NO_PROXY') {
		$Seen = [Collections.Hashtable]::new([StringComparer]::Ordinal); $Seen[$Name] = 'release.example'
		$Run = Invoke-Download (Send) @{ Routes = @($Relay); ReadEnvironment = { param($Name) $Seen[$Name] }.GetNewClosure() }
		Assert-Equal @($Run.file, $World.Told[1]) @($Whole, $First) $Name
	}
	$First1 = [Collections.Hashtable]::new([StringComparer]::Ordinal); $First1['no_proxy'] = 'other.example'; $First1['NO_PROXY'] = 'release.example'
	$Run = Invoke-Download (Send) @{ Routes = @($Relay); ReadEnvironment = { param($Name) $First1[$Name] }.GetNewClosure() }
	Assert-Equal ($World.Told[1] -match ' proxy ') $true 'the first list that is written is the one read'
	$env:no_proxy = 'release.example'
	try { $Run = Invoke-Download (Send) @{ Routes = @($Relay); ReadEnvironment = $null } } finally { $env:no_proxy = $null }
	Assert-Equal $World.Told[1] $First 'the environment of the process when no other is given'
}

Test-Case 'a file its owner opened is written, while it stays theirs' {
	$World.Current = [Collections.Generic.List[string]]::new()
	$Open = {
		param($Path, $Size)
		Assert-Equal @([System.IO.Path]::GetFileName($Path), $Size) @('new.exe', [int64]100) 'what the owner is asked for'
		return @{ stream = [System.IO.File]::Open($Path, 'CreateNew', 'ReadWrite', 'None'); identity = '0000002a:0000000000000007'
			is_current = { param($Owner) $World.Current.Add([string]$Owner.stream.Length); return $World.Current.Count -ne $World.LostAt } }
	}
	$World.LostAt = -1
	$Run = Invoke-Download (Send 0 40 @{ completed = $false }), (Send 40) @{ OpenDestination = $Open }
	Assert-Equal @($Run.said, $Run.file) @('', $Whole)
	Assert-Equal @($World.Current) @('0', '0', '40', '100', '100') 'when it was looked at again'
	foreach ($At in 1..5) {
		$World.Current.Clear(); $World.LostAt = $At
		$Run = Invoke-Download (Send 0 40 @{ completed = $false }), (Send 40) @{ OpenDestination = $Open }
		Assert-Equal @($Run.said, $Run.size) @('Exact artifact output authority was withdrawn.', $null) "lost at look $At"
	}
}

Test-Case 'a capture folder its owner made is used and left to them' {
	$Capture = "$($World.Folder)/out/curl." + ('a' * 32)
	foreach ($Name in 'artifact.bin', 'headers.bin') { Write-Fixture "$Capture/$Name" '' }
	$Run = Invoke-Download (Send) @{} @{ OwnedCaptureDirectory = $Capture }
	Assert-Equal @($Run.said, $Run.file, $Run.captures) @('', $Whole, 1)
	Assert-Equal $World.Parameters.response_path "$Capture/artifact.bin"
	[System.IO.File]::Delete("$Capture/headers.bin")
	Assert-Equal (Invoke-Download (Send) @{} @{ OwnedCaptureDirectory = $Capture }).said 'Parent-owned artifact capture file was absent.'
	$Short = "$($World.Folder)/out/curl." + ('a' * 31)
	[void][System.IO.Directory]::CreateDirectory($Short)
	$Elsewhere = "$($World.Folder)/curl." + ('a' * 32)
	[void][System.IO.Directory]::CreateDirectory($Elsewhere)
	foreach ($Refused in @(7), '', $Short, $Elsewhere, ("$($World.Folder)/out/curl." + ('b' * 32))) {
		Assert-Equal (Invoke-Download (Send) @{} @{ OwnedCaptureDirectory = $Refused }).said 'Parent-owned artifact capture was refused.' "« $Refused »"
	}
}

Complete-Test
