# tools/test/windows_scripts/test_artifact_download_refusals.ps1

# ==============================================================================
# MODULE: A Download That Is Refused
# DESCRIPTION:
# What Invoke-ErgoptiUpdaterArtifactDownload never does: send a request over a
# route it did not admit whole, keep a file of another size, go on past its time,
# or claim to be done while something is still held.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/download.ps1')
. (Join-Path $PSScriptRoot 'lib/artifact.ps1')

<#
.SYNOPSIS
Requires a download to be refused with these words before anything was asked.
#>
function Assert-NotAsked([hashtable]$Change, [string]$Words, [string]$What) {
	$Run = Invoke-Download (Send) $Change
	Assert-Equal $Run.said $Words $What
	Assert-Equal @($World.Told | Where-Object { $_ -ne 'capability' }) @() "the requests: $What"
	Assert-Equal @($Run.file, $Run.captures) @($null, 0) "what is left: $What"
}

Test-Case 'a download without its limits is not started' {
	$Words = 'Authenticated artifact transport admission was refused.'
	foreach ($Change in @{ AuthenticatedSize = 0 }, @{ AuthenticatedSize = -1 }, @{ AuthenticatedSize = [int64][int]::MaxValue + 1 }, @{ TimeoutMs = 0 }, @{ TimeoutMs = -1 }, @{ ResolveRoutes = $null }) {
		Assert-NotAsked $Change $Words (Format-Value $Change)
	}
	Assert-NotAsked @{ Destination = [Uri]'http://release.example/a' } 'Updater destination was refused.' 'an unprotected address'
	Assert-Equal (Invoke-Download (Send 0 1) @{ AuthenticatedSize = 1 }).file '0' 'one byte is a size'
	Assert-Equal (Invoke-Download (Send) @{ TimeoutMs = 1 }).file $Whole
	Assert-Equal (Invoke-Download (Send 0 100 @{ status = 404 }) @{ AuthenticatedSize = [int]::MaxValue }).said 'Artifact transport was refused.' 'the largest size'
}

Test-Case 'the shared limits must be readable' {
	foreach ($Pair in @('{"max_header_bytes":0,"revocation_best_effort":true}', $false), @('{"max_header_bytes":"9","revocation_best_effort":true}', $false), @('{"max_header_bytes":2147483648,"revocation_best_effort":true}', $false),
		@('{"max_header_bytes":9,"revocation_best_effort":1}', $false), @('{"max_header_bytes":1,"revocation_best_effort":false}', $true), @('{"max_header_bytes":2147483647,"revocation_best_effort":true}', $true)) {
		$File = "$($World.Folder)/defaults.json"
		Write-Fixture $File ('{"archive_transfer":{"transport":' + $Pair[0] + '}}')
		$Run = Invoke-Download (Send) @{ DefaultsPath = $File }
		Assert-Equal $Run.said $(if ($Pair[1]) { '' } else { 'Canonical artifact transport limits were refused.' }) $Pair[0]
	}
	$File = "$($World.Folder)/policy.json"
	Write-Fixture $File ((Get-Content $Policy -Raw).Replace('"selected_proxy_bypass": "environment"', '"selected_proxy_bypass": "Environment"'))
	Assert-NotAsked @{ PolicyPath = $File } 'Canonical selected-proxy bypass policy was refused.' 'another bypass'
}

Test-Case 'a choice of routes is taken whole or not at all' {
	$Good = { @{ Ok = $true; Routes = @($Direct); MaxRoutes = 1; MaxRedirects = 0; CleanupDebt = $false; PacFallbackStage = 'native_pac_download' } }
	$Run = Invoke-Download (Send) @{ Select = $Good }
	Assert-Equal @($Run.file, $Run.state.PacFallbackStage) @($Whole, 'native_pac_download')
	foreach ($Change in @{ Ok = $false }, @{ Ok = 1 }, @{ Routes = $Direct }, @{ Routes = @() }, @{ MaxRoutes = 0 }, @{ MaxRoutes = '1' }, @{ Routes = @($Direct, $Direct) }, @{ MaxRedirects = -1 }, @{ MaxRedirects = '0' }) {
		$Select = { $Made = & $Good; foreach ($Key in $Change.Keys) { $Made[$Key] = $Change[$Key] }; $Made.Receipt = @{ stage = 'named' }; $Made }.GetNewClosure()
		Assert-NotAsked @{ Select = $Select } 'Canonical artifact routing was refused.' (Format-Value $Change)
	}
	Assert-NotAsked @{ Select = { $null } } 'Canonical artifact routing was refused.' 'no choice'
	$Run = Invoke-Download (Send) @{ Select = { @{ Ok = $false; Receipt = @{ stage = 'named' } } } }
	Assert-Equal $Run.state.Receipt @{ stage = 'named' } 'the reason the choice gave'
	$Run = Invoke-Download (Send) @{ Select = { @{ Ok = $false; Receipt = 'named' } } }
	Assert-Equal $Run.state.Receipt.stage 'proxy_resolve' 'a reason of another shape'
}

Test-Case 'one route that is refused refuses them all' {
	$Words = 'Artifact proxy route was refused.'
	foreach ($Pair in @(@{ Kind = 'socks'; Endpoint = '' }, 'Artifact route descriptor was refused.'), @(@{ Kind = 'Direct'; Endpoint = '' }, 'Artifact route descriptor was refused.'),
		@(@{ Kind = 'direct'; Endpoint = $null }, 'Artifact route descriptor was refused.'), @(@{ Kind = 'direct'; Endpoint = 'http://a/' }, 'Invalid artifact direct route.'),
		@(@{ Kind = 'proxy'; Endpoint = 'http://a:1/'; Authentication = 'none' }, $Words), @(@{ Kind = 'proxy'; Endpoint = 'http://a:1'; Authentication = 'current_user_proxy_only' }, $Words)) {
		Assert-NotAsked @{ Routes = @($Direct, $Pair[0]) } $Pair[1] (Format-Value $Pair[0])
	}
}

Test-Case 'a resolver that still holds something is never followed' {
	$Run = Invoke-Download (Send) @{ Select = { @{ Ok = $true; Routes = @($Direct); MaxRoutes = 1; MaxRedirects = 0; CleanupDebt = $true } } }
	Assert-Equal @($Run.said, $Run.state.NativeCleanupDebt, $World.Told.Count) @('Artifact resources have unacknowledged retirement.', $true, 0)
	Assert-Equal $Run.state.Receipt.stage 'proxy_resolve'
	Assert-Equal (Invoke-Download (Send) @{ Select = { @{ Ok = $true; Routes = @($Direct); MaxRoutes = 1; MaxRedirects = 0; CleanupDebt = 1 } } }).file $Whole 'only a true one counts'
}

Test-Case 'the rules cannot change while a download runs' {
	$World.Count = 0
	$Run = Invoke-Download (Send) @{ Select = { $World.Count++; @{ Ok = $true; Routes = @($Direct); MaxRoutes = 1; MaxRedirects = $World.Count; CleanupDebt = $false } } }
	Assert-Equal @($Run.said, $World.Told.Count) @('Artifact routing policy changed.', 1)
}

Test-Case 'a file of another size is a wrong file, not a lost network' {
	$Run = Invoke-Download (Send 0 100 @{ delivered = 101 })
	Assert-Equal @($Run.said, $Run.state.Reason, $Run.file) @('Authenticated artifact size mismatch.', 'verify', $null)
	# The engine says it wrote more than the capture holds.
	$Run = Invoke-Download (Send 0 60 @{ delivered = 100 })
	Assert-Equal @($Run.said, $Run.state.Reason, $Run.size) @('Artifact copy size mismatch.', 'verify', $null)
	$Run = Invoke-Download (Send 0 30 @{ delivered = 40; completed = $false })
	Assert-Equal @($Run.said, $Run.state.Reason) @('Interrupted artifact copy size mismatch.', 'verify')
}

Test-Case 'a refusal of the server is told with its number' {
	$Run = Invoke-Download (Send 0 100 @{ status = 404 })
	Assert-Equal @($Run.said, $Run.state.Reason) @('Artifact transport was refused.', 'download')
	Assert-Equal $Run.state.Receipt @{ backend = 'winhttp'; stage = 'http'; failure_provenance = 'verified'; http_status = 404; http_response_source = 'unavailable' }
}

Test-Case 'a wait longer than the time left is not begun' {
	$Run = Invoke-Download (Send 0 40 @{ completed = $false }) @{ Left = 2000 }
	Assert-Equal @($Run.said, [Native]::Slept.Count) @('Artifact transport was refused.', 0)
	Assert-Equal (Invoke-Download (Send 0 40 @{ completed = $false }), (Send 40) @{ Left = 2001 }).file $Whole
}

Test-Case 'time that runs out ends the download wherever it is' {
	$All = Invoke-Download (Send)
	$Looks = $World.Budgets
	Assert-Equal $Looks 8 'how often the time is looked at'
	foreach ($At in 1..$Looks) {
		$Run = Invoke-Download (Send) @{ ExpiresAt = $At }
		Assert-Equal @($Run.size, $Run.state.Reason) @($null, 'deadline') "look $At"
		Assert-Equal ($Run.said -match 'The original request budget expired\.') $true "look ${At}: $($Run.said)"
	}
	$Run = Invoke-Download (Send) @{ StartedTick = 900; DeadlineMs = 100 }
	Assert-Equal @($Run.said, $Run.state.Reason) @('Updater download deadline expired.', 'deadline')
}

Test-Case 'an engine that still runs keeps its folder, and is owed' {
	$Late = { param($Path) $World.Quiet = $false; & (Send) $Path }
	$Run = Invoke-Download $Late
	Assert-Equal @($Run.said, $Run.state.NativeCleanupDebt, $Run.captures) @('Artifact resources have unacknowledged retirement.', $true, 1)
}

Test-Case 'a folder Windows does not make is a failure with its number' {
	$Run = Invoke-Download (Send) @{ ReadEnvironment = $null; ResolveRoutes = { throw 'never' } }
	Assert-Equal $Run.said 'never'
	$Clear = ${function:Get-ErgoptiUpdaterRemainingMilliseconds}
	${function:Get-ErgoptiUpdaterRemainingMilliseconds} = { [Native]::Creates = $false; return 1 }
	try { $Run = Invoke-Download (Send) } finally { ${function:Get-ErgoptiUpdaterRemainingMilliseconds} = $Clear }
	Assert-Equal $Run.state.Receipt @{ backend = 'dotnet'; stage = 'file_create'; failure_provenance = 'verified'; native_errno_domain = 'win32'; native_errno = '5' }
	Assert-Equal $World.Told.Count 0
}

Test-Case 'a file that is already there is never written over' {
	Write-Fixture "$($World.Folder)/out/new.exe" 'theirs'
	$Run = Invoke-Download (Send)
	Assert-Equal @($Run.size, $Run.file) @($null, (([byte[]][char[]]'theirs') -join ',')) 'their file'
	Assert-Equal $Run.state.Receipt.stage 'file_create'
	Assert-Equal $Run.state.StagedExecutableOwned $null 'it is not ours to erase'
}

Test-Case 'what an owner hands over must be new, theirs and checkable' {
	$Make = { param([hashtable]$Change) $Owner = @{ stream = [System.IO.MemoryStream]::new(); identity = '0000002a:0000000000000007'; is_current = { $true } }; foreach ($Key in $Change.Keys) { if ($null -eq $Change[$Key]) { $Owner.Remove($Key) } else { $Owner[$Key] = $Change[$Key] } }; $Owner }
	$Open = { param($Owner) $Adopted = $null; [void](Open-ErgoptiOwnedArtifactOutput { $Owner } 'x' 1 ([ref]$Adopted)); $Adopted }
	$Good = & $Make @{}
	Assert-Equal ([object]::ReferenceEquals((& $Open $Good), $Good.stream)) $true
	foreach ($Wrong in 'text', @{}, (& $Make @{ stream = 'text' })) { Assert-Refused { & $Open $Wrong } 'Owned artifact output capability was refused.' }
	$Read = [System.IO.MemoryStream]::new([byte[]](1), $false)
	$Used = [System.IO.MemoryStream]::new(); $Used.WriteByte(1)
	$Full = [System.IO.MemoryStream]::new(); $Full.WriteByte(1); $Full.Position = 0
	$Ahead = [System.IO.MemoryStream]::new(); $Ahead.Position = 1
	foreach ($Change in @{ stream = $Read }, @{ stream = $Used }, @{ stream = $Full }, @{ stream = $Ahead }, @{ stream = [System.IO.Stream]::Null; identity = 7 }, @{ identity = $null }, @{ identity = '2a:7' }, @{ identity = "0000002a:0000000000000007`n" },
		@{ identity = '0000002A:0000000000000007' }, @{ is_current = $null }, @{ is_current = 'yes' }) {
		Assert-Refused { & $Open (& $Make $Change) } 'Captured artifact output authority was refused.'
	}
	foreach ($Answer in { $false }, { 1 }, { $null }) { Assert-Refused { & $Open (& $Make @{ is_current = $Answer }) } 'Exact artifact output authority was withdrawn.' }
	$Adopted = $null
	try { [void](Open-ErgoptiOwnedArtifactOutput { & $Make @{ identity = 'no' } } 'x' 1 ([ref]$Adopted)) } catch { $null = $_ }
	Assert-Equal ($Adopted -is [System.IO.MemoryStream]) $true 'a refused stream is still handed over, to be closed'
}

Test-Case 'the file the application made is opened only while it is that one, and empty' {
	$File = "$($World.Folder)/new.exe"
	Write-Fixture $File ''
	[Native]::Clear()
	$Owner = Open-ErgoptiParentStagedOutput $File '0000002a:0000000000000007'
	Assert-Equal @($Owner.identity, $Owner.stream.CanWrite, (& $Owner.is_current $Owner)) @('0000002a:0000000000000007', $true, $true)
	Assert-Equal @([Native]::Asked) @('file', 'file') 'it is asked for as a file'
	[Native]::Identity = '0000002a:0000000000000008'
	Assert-Equal (& $Owner.is_current $Owner) $false
	$Owner.stream.Dispose()
	Assert-Refused { Open-ErgoptiParentStagedOutput $File '0000002a:0000000000000007' } 'Parent staged file identity or initial bytes were refused.'
	Write-Fixture $File 'x'
	Assert-Refused { Open-ErgoptiParentStagedOutput $File '0000002a:0000000000000008' } 'Parent staged file identity or initial bytes were refused.'
	[System.IO.File]::Open($File, 'Open', 'ReadWrite', 'None').Dispose()
	foreach ($Identity in '', '2a:7', "0000002a:0000000000000008`n", '0000002A:0000000000000008') { Assert-Refused { Open-ErgoptiParentStagedOutput $File $Identity } 'Parent staged identity was refused.' }
}

Complete-Test
