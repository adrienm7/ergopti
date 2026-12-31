# tools/test/windows_scripts/test_record_screen.ps1

# ==============================================================================
# MODULE: The Clips of the Film
# DESCRIPTION:
# record-screen.ps1 run whole over a Notepad in memory: it types only into the
# window it opened, waits for a real prediction, closes Notepad without saving
# and lists the clips in the order of the scenarios.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/recorder.ps1')
$One = @{ name = 'one'; caption = "Caf$([char]0xe9)"; steps = @(@{ text = 'a b'; delay = 80 }, @{ key = 'Enter' }, @{ wait = 300 }, @{ text = 'c'; delay = 85 }) }
$Two = @{ name = 'two'; caption = 'Two'; steps = @(@{ wait = 1 }) }
$Clip = { param($Name, $Caption) @{ file = "$Name.mp4"; caption = $Caption; segments = @(, @(0.3, 4.3)) } }

Test-Case 'a scenario is typed, captured, encoded and listed' {
	Set-Stage @($One)
	$Run = Start-Recorder
	Assert-Equal $Run.said ''
	Assert-Equal $Run.told @('assembly UIAutomationClient UIAutomationTypes', 'notepad', 'show 5 3', 'front 5', 'target 5', 'start powershell Hidden True', 'type a b 80 1', 'key 13', 'type c 85 2', 'captured', 'target 0', 'expand Fichier', "invoke Fermer l'onglet", 'invoke Ne pas enregistrer', 'ended 5000', 'encoded')
	Assert-Equal $World.Naps '250 800 1000 300 600 400 400 500 '
	$Frames = "$($World.Temporary)/ergopti-capture-one"
	Assert-Equal $World.Capture @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$Recorder/Capture.ps1", '-OutDir', $Frames, '-StopFile', "$Frames.stop", '-Region', '1,2,1280,720')
	$Real = [System.IO.Path]::GetDirectoryName($World.Clips)
	Assert-Equal $World.Encoded @($Frames, "$(Get-RepoPath 'video')/node_modules/@remotion/cli/remotion-cli.js", 'ffmpeg', '-y', '-loglevel', 'error', '-f', 'concat', '-safe', '0', '-i', 'frames.ffconcat', '-r', '30', '-c:v', 'libx264', '-preset', 'slow', '-crf', '18', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', "$Real/one.mp4")
	Assert-Equal $Run.clips @{ system = 'Windows 11'; aspect = 1.7778; clips = @(& $Clip 'one' $One.caption) }
	Assert-Equal @($Run.text.EndsWith("}`n"), $Run.text.Contains("`r"), $Run.text.StartsWith("{`n"), $Run.text.Contains($One.caption), [System.IO.File]::ReadAllBytes($World.Clips)[0]) @($true, $false, $true, $true, [byte]123)
	Assert-Equal $World.Formatted "$($World.Repo)/node_modules/prettier/bin/prettier.cjs --write --log-level warn $($World.Clips)"
	Assert-Equal @([System.IO.Directory]::GetFileSystemEntries($World.Temporary)) @() 'no frame is left'
	Assert-Equal @($World.Lines) @('record-screen: one', "record-screen: $Real/one.mp4 - 48 frames, 24.0 fps, 4.5 s, 1 segment(s)")
}

Test-Case 'only the clips that are asked for are taken again' {
	Set-Stage @($One, $Two) @((& $Clip 'two' 'Old'), (& $Clip 'gone' 'Gone'), $null, (& $Clip 'one' 'First'))
	Assert-Equal (Start-Recorder 'two').clips.clips @((& $Clip 'one' 'First'), (& $Clip 'two' 'Two'))
	Assert-Equal ([Stage]::Told.Contains('type a b 80 1')) $false
	Set-Stage @($One, $Two) @(& $Clip 'one' 'First')
	Assert-Equal @((Start-Recorder).clips.clips | ForEach-Object { $_.caption }) @($One.caption, 'Two')
	Set-Stage @($One, $Two) @(& $Clip 'two' 'Kept')
	Assert-Equal @((Start-Recorder 'none').clips.clips, @([Stage]::Told)) @(@(& $Clip 'two' 'Kept'), @('assembly UIAutomationClient UIAutomationTypes'))
}

Test-Case 'what an earlier recording left is removed first' {
	Set-Stage @($Two)
	Write-Fixture "$($World.Temporary)/ergopti-capture-two/deep/00009.jpg" 'old'; Write-Fixture "$($World.Temporary)/ergopti-capture-two.stop" 'old'
	$World.Meanwhile = { param($Wait) if ($Wait -eq 1000) { $World.Old = [System.IO.Directory]::GetFileSystemEntries($World.Temporary).Count } }
	Assert-Equal @((Start-Recorder).said, $World.Old) @('', 0)
}

$Logs = "$($World.Root)/local/$AppName/logs"
$World.Log = "$Logs/${AppName}_2030-01-02.log"
$Shown = { param($At, $Stage = 'first_visible') "$($At.ToString('yyyy-MM-dd HH:mm:ss:fff')) INFO presentation: stage=$Stage x" }
Test-Case 'a prediction is accepted once the driver has shown it' {
	$Accept = @{ name = 'ai'; caption = 'AI'; steps = @(@{ text = 'a'; delay = 1 }, @{ accept = $true }, @{ text = 'b'; delay = 1 }, @{ accept = $true }) }
	Set-Stage @($Accept)
	$World.Shows = 3
	$World.Meanwhile = { param($Wait)
		if ($Wait -eq 1000) { Write-Fixture $World.Log ((& $Shown $World.Now.AddMilliseconds(-1)) + "`nnot a line`n") }
		if ($Wait -eq 250 -and [Stage]::Told.Contains('type a 1 1')) { $World.Shows--; if ($World.Shows -in 1, 0, -2) { [System.IO.File]::AppendAllText($World.Log, (& $Shown $World.Now $(if ($World.Shows -eq 1) { 'final_visible' } else { 'first_visible' })) + "`n") } }
	}
	$Run = Start-Recorder
	Assert-Equal $Run.said ''
	Assert-Equal @($Run.told | Where-Object { $_ -match '^(?:type|accept)' }) @('type a 1 1', 'accept', 'type b 1 2', 'accept')
	Assert-Equal $World.Naps '250 800 1000 250 250 250 900 250 250 900 600 400 400 500 ' 'an older one does not count'
	Set-Stage @($Accept)
	$World.Meanwhile = { param($Wait) if ($Wait -eq 1000) { Write-Fixture $World.Log ((& $Shown $World.Now) + "`n" + ('x' * 65536)) } }
	$Run = Start-Recorder
	Assert-Equal @($Run.said, ($World.Naps -split ' ' | Where-Object { $_ -eq '250' }).Count, [Stage]::Told.Contains('target 0')) @("No prediction was shown within 30000 ms; check the driver's AI backend", 121, $true) 'only the end of the log is read, for thirty seconds; Notepad is closed all the same'
	Set-Stage @($Accept)
	$World.Meanwhile = { param($Wait) if ($Wait -eq 1000) { $Line = & $Shown $World.Now.AddMinutes(1); Write-Fixture $World.Log "$Line`n".PadRight(65536) } }
	Assert-Equal (Start-Recorder).said '' 'a log of exactly that size is read whole'
	[System.IO.File]::Open($World.Log, 'Open', 'ReadWrite', 'None').Dispose()
	Assert-Equal @([System.IO.Directory]::GetFiles('/proc/self/fd') | Where-Object { [System.IO.FileInfo]::new($_).LinkTarget -eq $World.Log }).Count 0 'the log is let go'
}

$Late = "No prediction was shown within 30000 ms; check the driver's AI backend"
Test-Case 'the first line of a long log may be cut, and is never read' {
	$Ask = { param($Text) $World.Given = $Text; Set-Stage @(@{ name = 'ai'; caption = 'AI'; steps = @(@{ text = 'a'; delay = 1 }, @{ accept = $true }) }); $World.Meanwhile = { param($Wait) if ($Wait -eq 1000) { Write-Fixture $World.Log $World.Given } }; (Start-Recorder).said }
	$Line = & $Shown ([datetime]'2030-01-02T04:00:00')
	$Tail = "$Line`n".PadRight(65536)
	Assert-Equal @((& $Ask "x$Tail"), (& $Ask "xx`n$Tail"), (& $Ask "x`n$Line`n$('x' * 65536)"), (& $Ask "$Tail ")) @($Late, $Late, $Late, $Late)
	Assert-Equal (& $Ask "xx`n$("$Line`n".PadRight(65535))") '' 'a line that starts after the cut is read'
}

Test-Case 'a prediction answers what was typed last' {
	$Ask = { param($Steps, $After) $World.After = $After; Set-Stage @(@{ name = 'ai'; caption = 'AI'; steps = $Steps }); $World.Meanwhile = { param($Wait) if ($Wait -eq 1000) { Write-Fixture $World.Log ((& $Shown $World.Now.AddMilliseconds($World.After)) + "`n") } }; (Start-Recorder).said }
	$Type = @{ text = 'a'; delay = 1 }; $Accept = @{ accept = $true }
	Assert-Equal (& $Ask @($Type, $Accept) 0) '' 'shown in the same thousandth of a second'
	Assert-Equal @((& $Ask @(@{ wait = 300 }, $Type, $Accept) 100), (& $Ask @(@{ wait = 300 }, $Type, $Accept) 300)) @($Late, '')
	Assert-Equal @((& $Ask @($Type, $Accept, $Accept) 0), @([Stage]::Told | Where-Object { $_ -eq 'accept' }).Count) @($Late, 1) 'one prediction is accepted once'
}

Test-Case 'the notes of the user are never typed into' {
	Set-Stage @($Two); $World.Windows = @($World.Notepad)
	$Run = Start-Recorder
	Assert-Equal @($Run.said, $Run.told) @('Close Notepad before recording: the capture opens its own window', @('assembly UIAutomationClient UIAutomationTypes'))
	Set-Stage @($Two); $World.Windows = @($World.Hidden)
	Assert-Equal (Start-Recorder).said '' 'one without a window is no note'
	Set-Stage @($Two); $World.OpensAt = 40
	Assert-Equal @((Start-Recorder).said, $World.Naps.StartsWith('250 ' * 40)) @('', $true)
	Set-Stage @($Two); $World.Others = @([pscustomobject]@{ MainWindowHandle = [IntPtr]6; Id = 32 })
	Assert-Equal @((Start-Recorder).said, @([Stage]::Told | Where-Object { $_ -match '^(?:show|front|target)' })) @('', @('show 5 3', 'front 5', 'target 5', 'target 0')) 'one window alone, when Windows opens two'
	Set-Stage @($Two); $World.OpensAt = 42
	Assert-Equal @((Start-Recorder).said, $World.Naps) @('Notepad did not open a window', ('250 ' * 41))
}

Test-Case 'Notepad is closed in English too, and its refusal is said' {
	$English = { foreach ($Row in @('Fichier', 'File'), @("Fermer l'onglet", 'Close tab'), @('Ne pas enregistrer', "Don't save")) { foreach ($Item in [Stage]::Elements) { if ($Item.Name -eq $Row[0]) { $Item.Name = $Row[1] } } } }
	Set-Stage @($Two); & $English
	Assert-Equal @((Start-Recorder).said, [Stage]::Told.Contains("invoke Don't save")) @('', $true)
	foreach ($Change in { }, $English) {
		Set-Stage @($Two); foreach ($Item in @([Stage]::Elements)) { [Stage]::Elements.Add([Shown]@{ Name = $Item.Name; Kind = $Item.Kind; Owner = $Item.Owner; From = $Item.From; Inside = $Item.Inside }) }; & $Change
		Assert-Equal @((Start-Recorder).said, @([Stage]::Told | Where-Object { $_ -match '^(?:expand|invoke)' }).Count) @('', 3) 'one of each is used, when two are shown'
	}
	$Hide = { param($Pattern, $From) foreach ($Item in [Stage]::Elements) { if ($Item.Name -match $Pattern -and $Item.Owner -eq 31) { $Item.From = $From } } }
	Set-Stage @($Two); & $Hide 'Fichier' 999; Assert-Equal (Start-Recorder).said 'Notepad File menu not found'
	Set-Stage @($Two); & $Hide 'onglet' 999; Assert-Equal @((Start-Recorder).said, $World.Naps.EndsWith('600 ' + '400 ' * 13)) @('Notepad Close tab command not found', $true)
	Set-Stage @($Two); & $Hide 'onglet' 999; $World.Meanwhile = { param($Wait) if ($Wait -eq 400 -and -not $World.Naps.Contains('400 400')) { $World.Now = $World.Now.AddMilliseconds(200) } }
	Assert-Equal @((Start-Recorder).said, $World.Naps.EndsWith('600 ' + '400 ' * 13)) @('Notepad Close tab command not found', $true) 'five seconds are waited whole'
	Set-Stage @($Two); & $Hide 'onglet' 13; & $Hide 'enreg' 14; Assert-Equal @((Start-Recorder).said, $World.Naps.EndsWith('600 ' + '400 ' * 12 + '500 ')) @('', $true) 'a menu that opens late'
	Set-Stage @($Two); & $Hide 'enreg' 999; $Run = Start-Recorder
	Assert-Equal @($Run.said, $World.Naps.EndsWith('400 400 ' + '500 ' * 17), [Stage]::Told.Contains('ended 5000')) @('', $true, $true) 'nothing to discard'
	Set-Stage @($Two); & $Hide 'enreg' 999; $World.Meanwhile = { param($Wait) if ($Wait -eq 500) { $World.Notepad.HasExited = $true } }
	Assert-Equal @((Start-Recorder).said, $World.Naps.EndsWith('400 400 500 ')) @('', $true) 'a window that closed by itself'
	Set-Stage @($Two); $World.Notepad.Ends = $false
	Assert-Equal (Start-Recorder).said 'Notepad did not close; close it without saving'
}

Test-Case 'a shared file that names less than it should stops the recording, and is named' {
	$Named = 'ergoptia.shared'
	$Shared = Get-RepoPath $Named 'core', 'fs', 'data', 'paths', 'app_dirs.toml'
	foreach ($Row in @($Shared, '[logs.files]', '[logs.other]', 'app_dirs.toml names no logs.files.unified_prefix'), @("$($World.Repo)/manifest/paths.json", "`"$Named`"", '"other"', "manifest/paths.json has no id $Named"), @("$($World.Repo)/manifest/products.json", '"file_stem"', '"other"', 'manifest/products.json names no file_stem of the app'), @($Shared, '[app]', "[not.app]`nfolder_name_field = `"other`"`n[app]", '')) {
		Set-Stage @($Two)
		Write-Fixture "$($World.Folder)/less" ([System.IO.File]::ReadAllText($Row[0]).Replace($Row[1], $Row[2]))
		$World.Swapped = @{ ($Row[0].Substring($World.Repo.Length)) = "$($World.Folder)/less" }
		try { $Run = Start-Recorder } finally { $World.Swapped = @{} }
		Assert-Equal @($Run.said, [Stage]::Told.Contains('notepad')) @($Row[3], ($Row[3] -eq ''))
	}
	Set-Stage @($Two); [System.IO.Directory]::Delete([System.IO.Path]::GetDirectoryName($World.Clips), $true)
	Set-StrictMode -Off
	$Said = ''; try { & "$Recorder/record-screen.ps1" } catch { $Said = $_.Exception.Message }
	Assert-Equal ($Said -match 'Could not find file .*clips\.json') $true "the list itself is what is missing: $Said"
}

Test-Case 'a recording that failed is no clip' {
	$Kept = & $Clip 'two' 'Kept'
	foreach ($Row in @({ $World.CaptureCode = 1 }, 'Screen capture failed for two'), @({ $World.EncodeCode = 1 }, 'ffmpeg failed for two')) { Set-Stage @($Two) @($Kept); & $Row[0]; $Run = Start-Recorder; Assert-Equal @($Run.said, $Run.clips.clips) @($Row[1], @($Kept)) }
	Assert-Equal (Get-Location).Path $World.Repo 'the folder it was started in'
	Set-Stage @($Two); $World.FormatCode = 1
	Assert-Equal (Start-Recorder).said 'Prettier could not format clips.json'
	Set-Stage @(@{ name = 'x'; steps = @(@{ jump = 1 }) })
	$Run = Start-Recorder
	Assert-Equal @($Run.said, [Stage]::Told.Contains('ended 5000')) @('Unknown scenario step: {"jump":1}', $true)
}

Complete-Test
