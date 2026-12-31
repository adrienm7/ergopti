# tools/test/windows_scripts/test_screen_vision_edges.ps1

# ==============================================================================
# MODULE: A Screen Worker on a Difficult Day
# DESCRIPTION:
# ergopti_screen_vision_worker.ps1 over a request it cannot read any more, a
# language that has no name, and an answer the app must never see half written.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/vision.ps1')
# Windows makes no language out of an empty name.
function New-Object([string]$TypeName, $ArgumentList) {
	if ($TypeName -eq 'Windows.Globalization.Language' -and "$ArgumentList" -eq '') { throw 'No such language.' }
	return Microsoft.PowerShell.Utility\New-Object -TypeName $TypeName -ArgumentList $ArgumentList
}
function Get-Content([string]$LiteralPath, [switch]$Raw, [string]$Encoding) {
	if ($LiteralPath.EndsWith('gone.req.json')) { Write-Error 'It is gone.'; return }
	return Microsoft.PowerShell.Management\Get-Content -LiteralPath $LiteralPath -Raw:$Raw -Encoding $Encoding
}
function Move-Item([string]$LiteralPath, [string]$Destination, [switch]$Force) {
	$World.Published += "$([System.IO.File]::Exists($LiteralPath)) $([System.IO.File]::Exists($Destination)) "
	Microsoft.PowerShell.Management\Move-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force
}

# First: a library is asked of Windows once for the whole process.
Test-Case 'the reader of texts loads each library of Windows it needs' {
	[See]::Clear(); $World.Published = ''
	[void](Start-Session)
	Assert-Equal @([See]::Told | Where-Object { $_.StartsWith('assembly Windows.') } | Sort-Object) @('assembly Windows.Foundation', 'assembly Windows.Globalization', 'assembly Windows.Graphics', 'assembly Windows.Storage', 'assembly Windows.Storage.Streams')
}

Test-Case 'an answer appears whole, and is only text' {
	[See]::Clear(); $World.Published = ''
	[void](Start-Session @{ 'one.req.json' = @{ op = 'availability' } })
	Assert-Equal $World.Published 'True False True False ' 'what stood beside, and at its place'
	foreach ($Name in 'ready.json', 'one.res.json') { Assert-Equal ([System.IO.File]::ReadAllBytes("$($World.Queue)/$Name")[0]) ([byte][char]'{') "$Name starts with its text" }
}

Test-Case 'a request that is gone is said unread, not answered as another' {
	[See]::Clear(); $World.Published = ''
	Assert-Equal ((Start-Session @{ 'gone.req.json' = @{ op = 'availability' } })['gone.res.json'] | ConvertFrom-Json -AsHashtable) @{ ok = $false; reason = 'ocr_failed' }
}

Test-Case 'a text is read in the language of the user when none is named' {
	$World.Published = ''
	foreach ($Request in @{ op = 'ocr'; source = 'a' }, @{ op = 'ocr'; source = 'a'; ocr = @{} }) { [See]::Clear(); Assert-Equal @((Ask-Worker $Request).ok, @([See]::Told | Where-Object { $_.StartsWith('text') })) @($true, @('text by user')) }
}

Test-Case 'the worker shows no progress' {
	$World.Published = ''; $World.Shows = @()
	$ProgressPreference = 'Continue'
	[void](Start-Session @{} 1 { $World.Shows += [string]$ProgressPreference })
	Assert-Equal $World.Shows @('SilentlyContinue')
}

Complete-Test
