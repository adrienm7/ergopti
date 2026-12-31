# tools/test/windows_scripts/test_artifact_download_corners.ps1

# ==============================================================================
# MODULE: The Steps of a Download
# DESCRIPTION:
# What Invoke-ErgoptiUpdaterArtifactDownload says of a failure at each step, what
# it keeps of one byte or of none, and how it treats the files it holds.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/sharing.ps1')
. (Join-Path $PSScriptRoot 'lib/download.ps1')
. (Join-Path $PSScriptRoot 'lib/artifact.ps1')

$First = 'GET https://release.example/a direct  body:False headers:True'
$Lost = { param($To = 40, $From = 0) Send $From $To @{ completed = $false } }
$Handed = { param([scriptblock]$Look = { $true }) $World.Look = $Look; $World.Looked = 0; { param($Path) @{ stream = [OwnedFile]::new($Path); identity = '0000002a:0000000000000007'; is_current = { $World.Looked++; & $World.Look } } } }
$Stack = @{ backend = 'winhttp'; stage = 'connect'; failure_provenance = 'unknown'; tls_verification = 'enforced' }

<#
.SYNOPSIS
What a run says of its failure: the step, and what made it.
#>
function Get-Step($Run) { return "$($Run.state.Receipt.backend) $($Run.state.Receipt.stage)" }

Test-Case 'time that runs out is told at its step' {
	# The look before the first route, the routes twice, the engine, then the copy.
	$Steps = @(1..8 | ForEach-Object { $At = $_; Get-Step (Invoke-Download (Send) @{ ExpiresAt = $At }) })
	Assert-Equal $Steps @('dotnet proxy_resolve', 'dotnet proxy_resolve', 'dotnet file_write', 'dotnet file_read', 'dotnet file_write', 'dotnet file_read', 'dotnet file_write', 'dotnet file_write')
}

Test-Case 'a stack that is not there or breaks is told as such' {
	$Run = Invoke-Download (Send) @{ NoStack = $true }
	Assert-Equal @((Get-Step $Run), $Run.state.Stage) @('dotnet connect', 'connect')
	$Run = Invoke-Download (Send) @{ Breaks = $true }
	Assert-Equal @(($Run.said -match 'the stack broke'), $Run.state.Receipt, $Run.state.Stage) @($true, $Stack, 'connect') 'its step too, which the Ollama download tells'
}

Test-Case 'a failure before never explains the next one' {
	$World.Count = 0
	$Run = Invoke-Download (& $Lost) @{ Select = { $World.Count++; if ($World.Count -gt 2) { throw 'gone' }; @{ Ok = $true; Routes = @($Direct); MaxRoutes = 1; MaxRedirects = 0; CleanupDebt = $false } } }
	Assert-Equal @($Run.said, (Get-Step $Run)) @('gone', 'dotnet proxy_resolve')
	$To = Send 0 0 @{ status = 302; headers = @{ headers = @{} } }
	Assert-Equal (Invoke-Download $To).state.Receipt $Stack 'a redirect is no failure of the stack'
}

Test-Case 'a file that cannot be read, written or kept is told at that step' {
	$Gone = { param($Path) $Answer = & (Send) $Path; [System.IO.File]::Delete($Path); $Answer }
	Assert-Equal (Get-Step (Invoke-Download $Gone)) 'dotnet file_read'
	$Run = Invoke-Download (Send) @{ OpenDestination = & $Handed { $World.Looked -ne 3 } }
	Assert-Equal @($Run.said, (Get-Step $Run)) @('Exact artifact output authority was withdrawn.', 'dotnet file_write')
	foreach ($Fault in 'length', 'flush') { [OwnedFile]::Fault = $Fault; $Run = Invoke-Download (Send) @{ OpenDestination = & $Handed }; [OwnedFile]::Fault = ''; Assert-Equal @((Get-Step $Run), $Run.size) @('dotnet file_write', $null) $Fault }
}

Test-Case 'the file reaches the disk before it is said to be there' {
	$Run = Invoke-Download (Send) @{ OpenDestination = & $Handed }
	Assert-Equal @($Run.size, @([OwnedFile]::Told)[-1]) @([int64]100, 'flush True')
}

Test-Case 'a file that cannot be let go is owed' {
	[OwnedFile]::Fault = 'close'
	$Run = Invoke-Download (Send) @{ OpenDestination = & $Handed { if ($World.Looked -eq 3) { throw 'lost' }; $true } }
	Assert-Equal @($Run.said, $Run.state.CleanupDebt.Count) @('Artifact resources have unacknowledged retirement.', 1)
	$Debt = $Run.state.CleanupDebt[0]
	Assert-Equal @($Debt.resource, $Debt.receipt.stage) @('output', 'file_write') (Format-Value $Debt)
}

Test-Case 'an engine that still runs is owed, whoever made the folder and whenever it is seen' {
	$Capture = "$($World.Folder)/out/curl." + ('a' * 32)
	foreach ($Name in 'artifact.bin', 'headers.bin') { Write-Fixture "$Capture/$Name" '' }
	$Late = { param($Path) $World.Quiet = $false; & (Send) $Path }
	Assert-Equal (Invoke-Download $Late @{} @{ OwnedCaptureDirectory = $Capture }).state.NativeCleanupDebt $true
	[System.IO.Directory]::Delete($Capture, $true)
	$Run = Invoke-Download (Send) @{ OpenDestination = & $Handed { if ($World.Looked -eq 4) { $World.Quiet = $false }; $true } }
	Assert-Equal @($World.Looked, $Run.state.NativeCleanupDebt, $Run.said, $Run.size) @(4, $true, 'Artifact resources have unacknowledged retirement.', $null) 'even once the whole file is written'
}

Test-Case 'the last millisecond is still time' {
	$Run = Invoke-Download (Send) @{ Left = 1; Breaks = $true }
	Assert-Equal @(($Run.said -match 'the stack broke'), $Run.state.Reason) @($true, 'download')
}

Test-Case 'one byte is worth keeping' {
	$Run = Invoke-Download (& $Lost 1), (Send 1)
	Assert-Equal @($Run.file, $World.Told[2]) @($Whole, "$First Range:bytes=1-")
	$Run = Invoke-Download (& $Lost 40), (& $Lost 41 40), (Send 41)
	Assert-Equal @($Run.file, $World.Told[3]) @($Whole, "$First Range:bytes=41-")
}

Test-Case 'a whole file that was cut before its end is asked for again' {
	$Run = Invoke-Download (& $Lost 100), (Send)
	Assert-Equal @($Run.file, @($World.Told)) @($Whole, @('capability', $First, $First))
}

Test-Case 'the kept part is counted once, and its file is free for the next one' {
	$World.Seen = ''
	$Transfer = @{ held = 0 }
	$Look = { param($Path) $World.Part = $Path; [Native]::Waiting = [Action] { $World.Seen += "$($World.Transfer.held)+$([System.IO.FileInfo]::new($World.Part).Length) " }; & (& $Lost) $Path }
	$World.Transfer = $Transfer
	$Run = Invoke-Download $Look, (Send 40) @{} @{ Transfer = $Transfer }
	Assert-Equal @($Run.said, $Run.file, $World.Seen, [Shared]::Open.Count) @('', $Whole, '40+0 ', 0)
}

Test-Case 'two redirects are two, from the first try' {
	$To = { param($Where) Send 0 0 @{ status = 302; headers = @{ headers = @{ location = $Where } } } }
	Assert-Equal (Invoke-Download (& $To '/1'), (& $To '/2'), (Send)).file $Whole
	$Run = Invoke-Download (& $To 'http://release.example/1'), (Send)
	Assert-Equal @($Run.said, (Get-Step $Run)) @('Updater destination was refused.', "$($Stack.backend) connect")
}

Test-Case 'the relays are tried each in its turn, and no more' {
	$Port = { param($Number) @{ Kind = 'proxy'; Endpoint = "http://relay.example:$Number/"; Authentication = 'current_user_proxy_only' } }
	$Away = Send 0 0 @{ completed = $false; status = 0; failover = $true }
	$Three = (& $Port 1), (& $Port 2), (& $Port 3)
	$Asked = { @($World.Told | Where-Object { $_ -match ':(\d)/ ' } | ForEach-Object { $_ -replace '.*:(\d)/ .*', '$1' }) }
	Assert-Equal @((Invoke-Download $Away, $Away, (Send) @{ Routes = $Three }).file, (& $Asked)) @($Whole, @('1', '2', '3'))
	Assert-Equal @((Invoke-Download $Away, $Away, $Away @{ Routes = $Three }).said, (& $Asked)) @('Artifact transport was refused.', @('1', '2', '3'))
	Assert-Equal @((Invoke-Download (Send), (Send) @{ Routes = $Three }).file, (& $Asked)) @($Whole, '1') 'one that answered is the last'
}

Test-Case 'no list, or an empty one, keeps no address from the relay' {
	$Ask = { param($Seen, $Url = 'https://release.example/a') $World.Given = $Seen; [void](Invoke-Download (Send) @{ Routes = @($Relay); Destination = [Uri]$Url; ReadEnvironment = { param($Name) $World.Given[[Array]::IndexOf(@('no_proxy', 'NO_PROXY'), $Name)] } }); $World.Told[1] -match ' proxy ' }
	foreach ($Url in 'https://release.example/a', 'https://mutated/a') { Assert-Equal (& $Ask @($null, $null) $Url) $true $Url }
	Assert-Equal (& $Ask @('', 'release.example')) $false 'an empty list is no list'
}

Test-Case 'nothing is made for an address or a folder that is refused' {
	$Run = Invoke-Download (Send) @{ Destination = [Uri]'http://release.example/a' }
	Assert-Equal ([System.IO.Directory]::Exists("$($World.Folder)/out")) $false
	$Capture = "$($World.Folder)/out/curl." + ('a' * 32)
	foreach ($Name in 'artifact.bin', 'headers.bin') { Write-Fixture "$Capture/$Name" '' }
	Assert-Equal (Invoke-Download (Send) @{} @{ OwnedCaptureDirectory = @($Capture) }).said 'Parent-owned artifact capture was refused.' 'a list of one folder'
	Assert-Equal (Invoke-Download (Send)).state.ContainsKey('PacFallbackStage') $false 'nothing is said of a PAC nobody asked'
}

Test-Case 'what an owner hands over must be writable' {
	$Owner = @{ stream = [System.IO.MemoryStream]::new([byte[]]@(), $false); identity = '0000002a:0000000000000007'; is_current = { $true } }
	Assert-Refused { $Adopted = $null; Open-ErgoptiOwnedArtifactOutput { $Owner } 'x' 1 ([ref]$Adopted) } 'Captured artifact output authority was refused.'
}

Test-Case 'the first number of Windows is a number' {
	$State = @{ Stage = 'file_write'; Receipt = @{} }
	Assert-Equal (Get-ErgoptiUpdaterFailureReceipt ([System.ComponentModel.Win32Exception]::new(1)) $State).native_errno '1'
}

Test-Case 'a capture folder that cannot be erased is owed' {
	[Shared]::Unerasable = 'curl\.[0-9a-f]{32}$'
	try { $Run = Invoke-Download (Send) } finally { [Shared]::Clear() }
	Assert-Equal @($Run.said, $Run.state.CleanupDebt.Count, $Run.state.CleanupDebt[0].resource, $Run.state.CleanupDebt[0].receipt.stage, $Run.state.CleanupDebt[0].receipt.native_errno) @('Artifact resources have unacknowledged retirement.', 1, 'artifact_capture', 'file_remove', '5')
}

Test-Case 'no choice of routes is refused in the same words in strict mode' {
	Set-StrictMode -Version Latest
	Assert-Equal (Invoke-Download (Send) @{ Select = { $null } } @{ NativeCleanupDebt = $false }).said 'Canonical artifact routing was refused.'
	Set-StrictMode -Off
}

Test-Case 'a copy that time cuts keeps whole blocks' {
	$Large = { param($Path) [System.IO.File]::WriteAllBytes($Path, [byte[]]::new(70000)); @{ completed = $true; failure = ''; status = 200; delivered = 70000; proxy_answered = $false; headers = @{ headers = @{} } } }
	$Run = Invoke-Download $Large @{ AuthenticatedSize = 70000; ExpiresAt = 5 }
	Assert-Equal @($Run.state.Reason, $Run.file.Split(',').Count) @('deadline', 65536)
}

Complete-Test
