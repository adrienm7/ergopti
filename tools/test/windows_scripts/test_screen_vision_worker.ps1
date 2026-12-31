# tools/test/windows_scripts/test_screen_vision_worker.ps1

# ==============================================================================
# MODULE: What the App Sees on Screen
# DESCRIPTION:
# ergopti_screen_vision_worker.ps1 run whole over a screen in memory: each request
# has one whole answer, a list stays a list, no picture is left behind, and the
# worker ends with its parent.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/vision.ps1')
$Options = @{ threshold = 0.8; scales = @(1, 0.5); display_scales = @(1.25); coarse_min_px = 12; coarse_margin = 0.1; coarse_candidates = 4 }
$Told = { param($Pattern) [See]::Told | Where-Object { $_ -cmatch $Pattern } }
$Region = @{ x = -5; y = 7; width = 30; height = 11 }

Test-Case 'the worker says what it can do, once' {
	$Say = { param($File) $Files = Start-Session; Assert-Equal @($Files.Keys) @('ready.json'); $File = $Files['ready.json'] | ConvertFrom-Json -AsHashtable; @($World.Status, $File.ok, $File.capture.ok, $File.ocr.ok, $File.ocr['reason']) }
	[See]::Clear()
	Assert-Equal (& $Say) @(0, $true, $true, $true, $null)
	Assert-Equal @(& $Told '^assembly Windows\.') @('Windows.Foundation', 'Windows.Graphics', 'Windows.Storage', 'Windows.Storage.Streams', 'Windows.Globalization' | ForEach-Object { "assembly $_" }) 'each part of Windows it reads with'
	Assert-Equal @(@(& $Told 'dpi').Count, @(& $Told '^assembly (?!Windows\.)')) @(1, @('assembly PresentationCore', 'assembly System.Xaml', 'assembly System.Runtime.WindowsRuntime'))
	[See]::Clear(); [See]::Engine = $false
	Assert-Equal (& $Say) @(0, $true, $true, $false, 'ocr_language_missing')
	[See]::Clear(); [See]::Fault = 'engine'
	Assert-Equal (& $Say) @(0, $true, $true, $false, 'ocr_engine_missing')
	[See]::Clear(); $World.NoLibrary = $true
	$Files = Start-Session @{ 'one.req.json' = @{ op = 'availability' } }
	$World.NoLibrary = $false
	Assert-Equal @($World.Status, @($Files.Keys | Sort-Object), $World.Naps) @(1, @('one.req.json', 'ready.json'), 0)
	Assert-Equal ($Files['ready.json'] | ConvertFrom-Json -AsHashtable) @{ ok = $false; reason = 'capture_unavailable' }
	[See]::Clear()
	Assert-Equal (Ask-Worker @{ op = 'availability' }) @{ ok = $true; capture = @{ ok = $true }; ocr = @{ ok = $true } }
}

Test-Case 'the worker ends with its parent, or when it is told to' {
	[See]::Clear()
	[void](Start-Session @{} 0); Assert-Equal $World.Naps 0
	[void](Start-Session @{} 3); Assert-Equal $World.Naps 3
	[void](Start-Session @{ stop = 'x' } 3); Assert-Equal @($World.Naps, $World.Looked) @(0, 0)
	[void](Start-Session @{} 5 { if ($World.Naps -eq 2) { Write-Fixture "$($World.Queue)/stop" '' } }); Assert-Equal $World.Naps 2
}

Test-Case 'every request is answered once, in its order' {
	[See]::Clear()
	$Capture = { param($X) @{ op = 'capture'; rect = @{ x = $X; y = 0; width = 2; height = 2 }; out_path = "$($World.Folder)/$X.png" } }
	$Files = Start-Session ([ordered]@{ 'b.req.json' = & $Capture 2; 'a.req.json' = & $Capture 1; 'c.json' = 'x'; 'd.req.json.partial' = 'x' }) 3 { if ($World.Naps -eq 1) { Write-Fixture "$($World.Queue)/late.req.json" '{"op":"none"}' } }
	Assert-Equal @(& $Told '^screen') @('screen 1,0,2,2', 'screen 2,0,2,2')
	Assert-Equal @($Files.Keys | Sort-Object) @('a.res.json', 'b.res.json', 'c.json', 'd.req.json.partial', 'late.res.json', 'ready.json')
	Assert-Equal $Files['late.res.json'].Contains('invalid_request') $true
}

Test-Case 'a request that is not readable has an answer all the same' {
	[See]::Clear()
	$Failed = @{ ok = $false; reason = 'ocr_failed' }
	Assert-Equal (Ask-Worker '{') $Failed
	Assert-Equal (Ask-Worker '{"op":"none"}'.PadRight(1048576)) @{ ok = $false; reason = 'invalid_request' }
	Assert-Equal (Ask-Worker '{"op":"none"}'.PadRight(1048577)) $Failed
	[See]::Fault = 'png'
	Assert-Equal @((Ask-Worker @{ op = 'capture'; rect = $Region; out_path = "$($World.Folder)/a.png" }), @(& $Told 'released')) @($Failed, @('released')) 'a picture is let go even then'
}

Test-Case 'a window or a region is captured to a file' {
	[See]::Clear()
	Assert-Equal (Ask-Worker @{ op = 'capture'; window_id = 5000000000; out_path = "$($World.Folder)/a.png" }) @{ ok = $true; frame = @{ x = 10; y = 20; width = 30; height = 40 }; scale = 1; display_scale = 1.25; width = 30; height = 40; source = "$($World.Folder)/a.png" }
	Assert-Equal @(& $Told '^(?!assembly|dpi)') @('window 5000000000', 'screen 10,20,30,40', 'scale at 25,40', 'png a.png', 'released')
	[See]::Clear()
	Assert-Equal (Ask-Worker @{ op = 'capture'; rect = $Region; out_path = "$($World.Folder)/b.png" }).frame @{ x = -5; y = 7; width = 30; height = 11 }
	Assert-Equal @(& $Told '^(?!assembly|dpi)') @('screen -5,7,30,11', 'scale at 10,12', 'png b.png', 'released')
	foreach ($Operation in 'capture', 'scan') {
		foreach ($Size in @(0, 5), @(5, 0), @(-1, 5)) { Assert-Equal (Ask-Worker @{ op = $Operation; rect = @{ x = 0; y = 0; width = $Size[0]; height = $Size[1] } }) @{ ok = $false; reason = 'capture_empty' } }
		Assert-Equal (Ask-Worker @{ op = $Operation }) @{ ok = $false; reason = 'invalid_request' }
		[See]::NoFrame = $true
		Assert-Equal (Ask-Worker @{ op = $Operation; window_id = 1 }) @{ ok = $false; reason = 'no_foreground_window' }
		[See]::NoFrame = $false
	}
	Assert-Equal (Ask-Worker @{ op = 'capture'; rect = @{ x = 0; y = 0; width = 1; height = 1 }; out_path = "$($World.Folder)/c.png" }).ok $true
}

Test-Case 'images are looked for with their own settings' {
	[See]::Clear()
	$Found = @{ id = 'a'; x = 1; y = 2; width = 3; height = 4; score = 0.8; scale = 1.5 }
	$Answer = Ask-Worker @{ op = 'match'; source = 'here'; options = $Options; templates = @(@{ id = 'a'; path = 'a' }, $null, @{ id = 'b'; path = 'broken' }, @{ id = 'c'; path = 'plain' }, @{ id = 'd'; path = 'absent' }, @{ id = 'e'; path = 'e'; threshold = 0.5; capture_scale = 2 }) }
	Assert-Equal @($Answer.ok, $Answer.scale, $Answer.refused, $Answer.hits[0], $Answer.hits[1].id, $Answer.hits[1].score, $Answer.hits.Count) @($true, 1, @{ b = 'template_unreadable'; c = 'template_uniform' }, $Found, 'e', 0.5, 2)
	Assert-Equal @(& $Told '^find') @('find a in here 0.8 1/0.5 1.25 12 0.1 4 -1 0', 'find plain in here 0.8 1/0.5 1.25 12 0.1 4 -1 0', 'find absent in here 0.8 1/0.5 1.25 12 0.1 4 -1 0', 'find e in here 0.5 1/0.5 1.25 12 0.1 4 2 0')
	foreach ($Templates in @(), $null) { Assert-Equal @((Ask-Worker @{ op = 'match'; source = 'here'; options = $Options; templates = $Templates }).ok, $World.Answer.Contains('"hits":[]'), $World.Answer.Contains('"refused":{}')) @($true, $true, $true) }
	[void](Ask-Worker @{ op = 'match'; source = 'here'; options = $Options; templates = @(@{ id = 'a'; path = 'a' }) })
	Assert-Equal $World.Answer.Contains('"hits":[{') $true 'one hit is still a list'
}

$Words = @(@{ text = 'Hello'; x = 1; y = 3; width = 30; height = 10; confidence = 1; line = '1' }, @{ text = 'there'; x = 40; y = 2; width = 20; height = 9; confidence = 1; line = '1' }, @{ text = 'Bye'; x = 1; y = 20; width = 10; height = 9; confidence = 1; line = '2' })
Test-Case 'the text of a picture is read, word by word' {
	[See]::Clear()
	Assert-Equal (Ask-Worker @{ op = 'ocr'; source = '/x/a.png' }) @{ ok = $true; words = $Words }
	Assert-Equal @(& $Told '^(?!assembly|dpi)') @('read a.png', 'open Read', 'text by user', 'stream closed')
	foreach ($Row in @(@('xx', 'fr-FR', 'en'), 'fr-FR'), @(@('xx'), 'user'), @(@(), 'user'), @($null, 'user')) { [See]::Clear(); [void](Ask-Worker @{ op = 'ocr'; source = 'a'; ocr = @{ languages = $Row[0] } }); Assert-Equal @(& $Told '^text') @("text by $($Row[1])") }
	foreach ($Row in @(100100, $true), @(101100, $false), @(100101, $false)) { [See]::Clear(); [See]::Side = $Row[0]; $Answer = Ask-Worker @{ op = 'ocr'; source = 'a' }; Assert-Equal @($Answer.ok, @(& $Told 'stream')) @($Row[1], @('stream closed')); if (-not $Row[1]) { Assert-Equal @($Answer.reason, @(& $Told '^text')) @('ocr_failed', @()) } }
	[See]::Clear(); [See]::Fault = 'decode'
	Assert-Equal @((Ask-Worker @{ op = 'ocr'; source = 'a' }), @(& $Told 'stream')) @(@{ ok = $false; reason = 'ocr_failed' }, @('stream closed'))
	[See]::Clear(); [See]::Fault = 'text'
	Assert-Equal @((Ask-Worker @{ op = 'ocr'; source = 'a' }), @(& $Told 'stream')) @(@{ ok = $false; reason = 'ocr_failed' }, @('stream closed')) 'a reading that fails is no empty text'
	[See]::Clear(); [See]::Engine = $false
	Assert-Equal (Ask-Worker @{ op = 'ocr'; source = 'a' }) @{ ok = $false; reason = 'ocr_language_missing' }
}

Test-Case 'a window is searched for images and words at once' {
	[See]::Clear()
	$Scan = @{ op = 'scan'; window_id = 3; options = $Options; templates = @(@{ id = 'a'; path = 'a' }, @{ id = 'b'; path = 'broken' }); ocr = @{ languages = @('fr') } }
	$Base = @{ ok = $true; frame = @{ x = 10; y = 20; width = 30; height = 40 }; scale = 1; display_scale = 1.25; width = 30; height = 40; refused = @{ b = 'template_unreadable' }; hits = @(@{ id = 'a'; x = 1; y = 2; width = 3; height = 4; score = 0.8; scale = 1.5 }) }
	$With = $Base.Clone(); $With.words = $Words
	Assert-Equal (Ask-Worker $Scan) $With
	Assert-Equal @(& $Told '^(?!assembly|dpi)') @('window 3', 'screen 10,20,30,40', 'scale at 25,40', 'gray a', 'find a in screen 0.8 1/0.5 1.25 12 0.1 4 -1 1.25', 'gray broken', 'png one.scan.png', 'read one.scan.png', 'open Read', 'text by fr', 'stream closed', 'released')
	[See]::Fault = 'png'
	Assert-Equal (Ask-Worker $Scan) @{ ok = $false; reason = 'ocr_failed' }
	[See]::Clear(); $Scan.Remove('ocr')
	Assert-Equal @((Ask-Worker $Scan), @(& $Told '^(?:png|text|released)')) @($Base, @('released')) 'nothing is read unless asked'
}

Test-Case 'the words of a window are a list, however many it shows' {
	foreach ($Row in @('One,1,2,3,4', '"words":[{'), @('', '"words":[]')) {
		[See]::Clear(); [See]::Lines = $Row[0]
		[void](Ask-Worker @{ op = 'scan'; rect = $Region; options = $Options; templates = @(); ocr = @{} })
		Assert-Equal $World.Answer.Contains($Row[1]) $true "$($Row[1]) in $($World.Answer)"
	}
	[See]::Clear(); [See]::Engine = $false
	$Answer = Ask-Worker @{ op = 'scan'; rect = $Region; options = $Options; templates = @(); ocr = @{} }
	Assert-Equal @($Answer.ok, $Answer.text_reason, $World.Answer.Contains('"words":[]')) @($true, 'ocr_language_missing', $true)
}

Test-Case 'a picture of the user becomes one of the library' {
	[See]::Clear()
	Assert-Equal @((Ask-Worker @{ op = 'import'; path = 'mine'; out_path = 'out' }), @(& $Told '^import')) @(@{ ok = $true; width = 7; height = 8 }, @('import out'))
	Assert-Equal (Ask-Worker @{ op = 'import'; path = 'text'; out_path = 'out' }) @{ ok = $false; reason = 'import_unsupported_format' }
	Assert-Equal (Ask-Worker @{ op = 'import'; path = 'plain'; out_path = 'out' }) @{ ok = $false; reason = 'template_uniform' }
	[See]::Fault = 'import'
	Assert-Equal (Ask-Worker @{ op = 'import'; path = 'mine'; out_path = 'out' }) @{ ok = $false; reason = 'import_write_failed' }
}

Complete-Test
