# tools/test/test_screen_vision_matcher_replay.ps1
# Replay the shared auto-click match corpus through the built C# matcher.
# The Lua and AutoHotkey ports replay the same file in their own suites; this
# one pins the port the Windows worker actually loads, the compiled
# vendor/ergopti_screen_vision.dll. It runs in Windows PowerShell 5.1, the
# worker's own host, after {tools.build}/windows/build_windows_screen_vision.ps1.
param(
	[string]$AssemblyPath = '',
	[string]$CorpusPath = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../lib/RepoPaths.psm1')

$RepoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if ($AssemblyPath -eq '') {
	$AssemblyPath = Join-Path $RepoRoot (Get-RepoRel -Id 'ergoptia.windows' -Child 'vendor/ergopti_screen_vision.dll')
}
if ($CorpusPath -eq '') {
	$CorpusPath = Join-Path $RepoRoot (Get-RepoRel -Id 'ergoptia.shared' -Child 'tests/corpus/keep_awake/auto_click_match_vectors.json')
}
foreach ($Path in @($AssemblyPath, $CorpusPath)) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "The replay input is missing: $Path." }
}
$null = [Reflection.Assembly]::LoadFrom($AssemblyPath)
$Corpus = Get-Content -LiteralPath $CorpusPath -Raw -Encoding UTF8 | ConvertFrom-Json
$Known = [double[]]@($Corpus.options.display_scales)

function Get-Clamped([long]$Value) {
	if ($Value -lt 0) { return 0 }
	if ($Value -gt 255) { return 255 }
	return [int]$Value
}

# A template image from its character rows, through the corpus palette.
function New-Template([string]$Name) {
	$Rows = @($Corpus.templates.$Name)
	$Width = $Rows[0].Length
	$Pixels = New-Object 'int[]' ($Width * $Rows.Count)
	for ($Y = 0; $Y -lt $Rows.Count; $Y++) {
		if ($Rows[$Y].Length -ne $Width) { throw "Template $Name has a ragged row $Y." }
		for ($X = 0; $X -lt $Width; $X++) {
			$Char = [string]$Rows[$Y][$X]
			$Gray = $Corpus.palette.PSObject.Properties[$Char]
			if ($null -eq $Gray) { throw "Template $Name uses '$Char', which the palette does not define." }
			$Pixels[$Y * $Width + $X] = [int]$Gray.Value
		}
	}
	return New-Object Ergopti.ScreenVision.GrayImage($Width, $Rows.Count, $Pixels)
}

# Park-Miller noise added to a scene in place, as the corpus describes it.
function Add-Noise($Image, $Noise) {
	if ($null -eq $Noise -or [int]$Noise.amplitude -eq 0) { return }
	[long]$State = $Noise.seed
	$Span = 2 * [int]$Noise.amplitude + 1
	for ($I = 0; $I -lt $Image.Pixels.Length; $I++) {
		$State = ($State * 16807) % 2147483647
		$Image.Pixels[$I] = Get-Clamped ($Image.Pixels[$I] + ($State % $Span) - [int]$Noise.amplitude)
	}
}

function New-Scene($Scene) {
	$Pixels = New-Object 'int[]' ([int]$Scene.width * [int]$Scene.height)
	for ($I = 0; $I -lt $Pixels.Length; $I++) { $Pixels[$I] = [int]$Scene.background }
	$Image = New-Object Ergopti.ScreenVision.GrayImage([int]$Scene.width, [int]$Scene.height, $Pixels)
	Add-Noise $Image $Scene.noise
	foreach ($Paste in @($Scene.pastes)) {
		$Template = [Ergopti.ScreenVision.Matcher]::Scale((New-Template $Paste.template), [double]$Paste.scale, $Known)
		if ($null -eq $Template) { throw "A paste of $($Paste.template) at scale $($Paste.scale) is not a valid image." }
		for ($Y = 0; $Y -lt $Template.Height; $Y++) {
			for ($X = 0; $X -lt $Template.Width; $X++) {
				$Image.Pixels[([int]$Paste.y + $Y) * $Image.Width + [int]$Paste.x + $X] =
					Get-Clamped ($Template.Pixels[$Y * $Template.Width + $X] + [int]$Paste.delta)
			}
		}
	}
	if ($null -ne $Scene.PSObject.Properties['overlay_noise']) { Add-Noise $Image $Scene.overlay_noise }
	return $Image
}

# The corpus options, then those a vector replaces (its own scales, capture_scale, display_scale).
function New-Options([double]$Threshold, $Overrides = $null) {
	$Options = New-Object Ergopti.ScreenVision.MatchOptions
	$Options.Threshold = $Threshold
	$Options.Scales = [double[]]@($Corpus.options.scales)
	$Options.DisplayScales = $Known
	$Options.CoarseMinPx = [int]$Corpus.options.coarse_min_px
	$Options.CoarseMargin = [double]$Corpus.options.coarse_margin
	$Options.CoarseCandidates = [int]$Corpus.options.coarse_candidates
	if ($null -ne $Overrides) {
		if ($null -ne $Overrides.PSObject.Properties['scales']) { $Options.Scales = [double[]]@($Overrides.scales) }
		if ($null -ne $Overrides.PSObject.Properties['capture_scale']) { $Options.CaptureScale = [double]$Overrides.capture_scale }
		if ($null -ne $Overrides.PSObject.Properties['display_scale']) { $Options.DisplayScale = [double]$Overrides.display_scale }
	}
	return $Options
}

function Assert-Equal($Expected, $Actual, [string]$What) {
	if ($Expected -ne $Actual) { throw "$What : expected $Expected, got $Actual." }
}

# One match vector of the corpus: its scene, its template and its expected hit.
function Test-Vector($Vector) {
	$Id = [string]$Vector.id
	$Image = New-Scene $Vector.scene
	$Template = New-Template $Vector.template
	if ($null -ne $Vector.PSObject.Properties['template_scale']) {
		$Template = [Ergopti.ScreenVision.Matcher]::Scale($Template, [double]$Vector.template_scale, $Known)
	}
	$Threshold = [double]$Corpus.options.threshold
	if ($null -ne $Vector.PSObject.Properties['threshold']) { $Threshold = [double]$Vector.threshold }
	$Overrides = $null
	if ($null -ne $Vector.PSObject.Properties['options']) { $Overrides = $Vector.options }
	$Uniform = $false
	$Hit = [Ergopti.ScreenVision.Matcher]::Find($Image, $Template, (New-Options $Threshold $Overrides), [ref]$Uniform)
	if ($null -eq $Vector.expect) {
		if ($null -ne $Hit) { throw "$Id must not match." }
	} else {
		if ($null -eq $Hit) { throw "$Id must match." }
		Assert-Equal $Vector.expect.x $Hit.X "$Id x"
		Assert-Equal $Vector.expect.y $Hit.Y "$Id y"
		Assert-Equal $Vector.expect.width $Hit.Width "$Id width"
		Assert-Equal $Vector.expect.height $Hit.Height "$Id height"
		Assert-Equal ([double]$Vector.expect.scale) $Hit.Scale "$Id scale"
	}
	$ExpectedUniform = ($null -ne $Vector.PSObject.Properties['reason'] -and $Vector.reason -ceq 'template_uniform')
	Assert-Equal $ExpectedUniform $Uniform "$Id uniform template"
	if ($null -ne $Vector.PSObject.Properties['score_near']) {
		$Uniform = $false
		$Best = [Ergopti.ScreenVision.Matcher]::Find($Image, $Template, (New-Options 0.01), [ref]$Uniform)
		if ($null -eq $Best) { throw "$Id has no best candidate." }
		if ([math]::Abs($Best.Score - [double]$Vector.score_near) -ge 1e-6) { throw "$Id score $($Best.Score) is not near $($Vector.score_near)." }
	}
}

$Checked = 0
foreach ($Vector in @($Corpus.vectors)) {
	Test-Vector $Vector
	$Checked++
}
if ($Checked -ne @($Corpus.vectors).Count -or $Checked -eq 0) { throw "Replayed $Checked vectors." }
Write-Output "PASS: the built C# matcher replayed $Checked corpus vectors"

# The fractional vectors: a button at 125 %, 150 % or any ratio of two known display scales.
$Fractional = 0
foreach ($Vector in @($Corpus.fractional_vectors)) {
	Test-Vector $Vector
	$Fractional++
}
if ($Fractional -ne @($Corpus.fractional_vectors).Count -or $Fractional -eq 0) { throw "Replayed $Fractional fractional vectors." }

# The resize is the corpus' integer rule, byte for byte, for every factor.
$Resized = 0
foreach ($Vector in @($Corpus.resize_vectors)) {
	$Rows = @($Vector.rows)
	$Width = @($Rows[0]).Count
	$Pixels = New-Object 'int[]' ($Width * $Rows.Count)
	for ($Y = 0; $Y -lt $Rows.Count; $Y++) {
		for ($X = 0; $X -lt $Width; $X++) { $Pixels[$Y * $Width + $X] = [int](@($Rows[$Y])[$X]) }
	}
	$Source = New-Object Ergopti.ScreenVision.GrayImage($Width, $Rows.Count, $Pixels)
	$Out = [Ergopti.ScreenVision.Matcher]::Scale($Source, [double]$Vector.factor, $Known)
	if ($null -eq $Out) { throw "$($Vector.id) does not resize." }
	$Expect = @($Vector.expect)
	Assert-Equal $Expect.Count $Out.Height "$($Vector.id) height"
	Assert-Equal @($Expect[0]).Count $Out.Width "$($Vector.id) width"
	for ($Y = 0; $Y -lt $Expect.Count; $Y++) {
		for ($X = 0; $X -lt $Out.Width; $X++) {
			Assert-Equal ([int](@($Expect[$Y])[$X])) $Out.Pixels[$Y * $Out.Width + $X] "$($Vector.id) pixel $X,$Y"
		}
	}
	$Resized++
}
if ($Resized -ne @($Corpus.resize_vectors).Count -or $Resized -eq 0) { throw "Replayed $Resized resize vectors." }

# The ratio of a capture scale to a display scale, for every pair of the registry.
$Ratios = 0
foreach ($Vector in @($Corpus.ratio_vectors)) {
	[int]$P = 0
	[int]$Q = 0
	$Found = [Ergopti.ScreenVision.Matcher]::Ratio([double]$Vector.capture_scale, [double]$Vector.display_scale, $Known, [ref]$P, [ref]$Q)
	if ($null -eq $Vector.expect) {
		if ($Found) { throw "$($Vector.id) must be refused." }
	} else {
		if (-not $Found) { throw "$($Vector.id) must have a ratio." }
		Assert-Equal ([int](@($Vector.expect)[0])) $P "$($Vector.id) p"
		Assert-Equal ([int](@($Vector.expect)[1])) $Q "$($Vector.id) q"
	}
	$Ratios++
}
if ($Ratios -ne @($Corpus.ratio_vectors).Count -or $Ratios -eq 0) { throw "Replayed $Ratios ratio vectors." }
Write-Output "PASS: the built C# matcher replayed $Fractional fractional, $Resized resize and $Ratios ratio vectors"
