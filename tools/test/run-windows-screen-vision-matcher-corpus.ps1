# tools/test/run-windows-screen-vision-matcher-corpus.ps1
<#
==============================================================================
MODULE: Windows Screen Vision Matcher Corpus Replay
DESCRIPTION:
Replays _shared/tests/corpus/keep_awake/auto_click_match_vectors.json through
the C# matcher of vendor/ergopti_screen_vision.dll (the build of
tools/build/build_windows_screen_vision.ps1), the code the screen vision worker
runs on a 700 ms tick. The AutoHotkey twin, the Lua module (macOS, Linux) and
the Swift port replay the same corpus; this is the missing fourth replay, so a
change to the C# arithmetic that moves a match, a score or a resized pixel
fails the Windows CI instead of drifting from the other drivers.

FEATURES & RATIONALE:
1. Windows PowerShell 5.1 (powershell.exe), the host the worker itself runs in:
   the assembly targets .NET Framework 4 and references WPF assemblies.
2. The scene recipe is the corpus' own: Park-Miller noise, pastes resized by
   Matcher.Scale (so a fractional paste pins the rational resize), then an
   optional overlay noise; no random number or clock enters.
3. Every vector family is replayed: match_vectors ("vectors"),
   resize_vectors and fractional_vectors. A family that is missing or empty
   fails the run, so a renamed key cannot turn the replay into a pass.
4. Fail fast: the first diverging vector is reported with its id, all of them
   are collected, and the script exits 1 if any diverged.
==============================================================================
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$Corpus = Join-Path $RepoRoot "static\ergopti_plus\_shared\tests\corpus\keep_awake\auto_click_match_vectors.json"
$Dll = Join-Path $RepoRoot "static\ergopti_plus\windows\vendor\ergopti_screen_vision.dll"
foreach ($Path in @($Corpus, $Dll)) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "The replay input is missing: $Path." }
}
[void][System.Reflection.Assembly]::LoadFrom($Dll)
$Data = [System.IO.File]::ReadAllText($Corpus, (New-Object System.Text.UTF8Encoding($false))) | ConvertFrom-Json

$Failures = New-Object System.Collections.Generic.List[string]
function Add-Failure {
	param([string]$Message)
	$Failures.Add($Message)
	Write-Host "not ok - $Message"
}

function ConvertTo-Gray {
	param($Image)
	return New-Object Ergopti.ScreenVision.GrayImage($Image.Width, $Image.Height, [int[]]$Image.Pixels)
}

function Get-Template {
	param([string]$Name)
	$Rows = @($Data.templates.$Name)
	$Palette = $Data.palette
	$Pixels = New-Object System.Collections.Generic.List[int]
	foreach ($Row in $Rows) {
		foreach ($Char in $Row.ToCharArray()) { $Pixels.Add([int]$Palette.([string]$Char)) }
	}
	return New-Object Ergopti.ScreenVision.GrayImage($Rows[0].Length, $Rows.Count, $Pixels.ToArray())
}

function Get-Clamped {
	param([long]$Value)
	if ($Value -lt 0) { return 0 }
	if ($Value -gt 255) { return 255 }
	return [int]$Value
}

# The corpus noise: Park-Miller, one draw per pixel in row-major order.
function Add-Noise {
	param($Image, $Noise)
	if ($null -eq $Noise -or [int]$Noise.amplitude -eq 0) { return }
	[long]$State = $Noise.seed
	[long]$Span = 2 * [int]$Noise.amplitude + 1
	for ($Index = 0; $Index -lt $Image.Pixels.Length; $Index++) {
		$State = ($State * 16807) % 2147483647
		$Image.Pixels[$Index] = Get-Clamped ($Image.Pixels[$Index] + ($State % $Span) - [int]$Noise.amplitude)
	}
}

function Get-Scene {
	param($Scene)
	$Pixels = New-Object int[] ([int]$Scene.width * [int]$Scene.height)
	for ($Index = 0; $Index -lt $Pixels.Length; $Index++) { $Pixels[$Index] = [int]$Scene.background }
	$Image = New-Object Ergopti.ScreenVision.GrayImage([int]$Scene.width, [int]$Scene.height, $Pixels)
	Add-Noise $Image $Scene.noise
	foreach ($Paste in @($Scene.pastes)) {
		$Scaled = [Ergopti.ScreenVision.Matcher]::Scale((Get-Template $Paste.template), [double]$Paste.scale)
		if ($null -eq $Scaled) { throw "A paste scale of $($Paste.scale) is not supported." }
		for ($Y = 0; $Y -lt $Scaled.Height; $Y++) {
			for ($X = 0; $X -lt $Scaled.Width; $X++) {
				$Image.Pixels[([int]$Paste.y + $Y) * $Image.Width + [int]$Paste.x + $X] =
					Get-Clamped ($Scaled.Pixels[$Y * $Scaled.Width + $X] + [long]$Paste.delta)
			}
		}
	}
	if ($Scene.PSObject.Properties.Name -contains "overlay_noise") { Add-Noise $Image $Scene.overlay_noise }
	return $Image
}

function Get-Options {
	param($Vector, [double]$Threshold)
	$Options = New-Object Ergopti.ScreenVision.MatchOptions
	$Raw = $Data.options
	$Options.Threshold = [double]$Raw.threshold
	$Options.Scales = [double[]]@($Raw.scales)
	if ($Vector.PSObject.Properties.Name -contains "options" -and
		$Vector.options.PSObject.Properties.Name -contains "scales") {
		$Options.Scales = [double[]]@($Vector.options.scales)
	}
	$Options.CoarseMinPx = [int]$Raw.coarse_min_px
	$Options.CoarseMargin = [double]$Raw.coarse_margin
	$Options.CoarseCandidates = [int]$Raw.coarse_candidates
	if ($Vector.PSObject.Properties.Name -contains "threshold") { $Options.Threshold = [double]$Vector.threshold }
	if ($Threshold -gt 0) { $Options.Threshold = $Threshold }
	return $Options
}

function Test-MatchVector {
	param($Vector)
	$Image = Get-Scene $Vector.scene
	$Template = Get-Template $Vector.template
	if ($Vector.PSObject.Properties.Name -contains "template_scale") {
		$Template = [Ergopti.ScreenVision.Matcher]::Scale($Template, [double]$Vector.template_scale)
	}
	$Uniform = $false
	$Hit = [Ergopti.ScreenVision.Matcher]::Find($Image, $Template, (Get-Options $Vector 0), [ref]$Uniform)
	$Expect = $Vector.expect
	if ($null -eq $Expect) {
		if ($null -ne $Hit) { Add-Failure "$($Vector.id) must not match" }
	} elseif ($null -eq $Hit) {
		Add-Failure "$($Vector.id) must match"
	} else {
		foreach ($Pair in @(@("x", "X"), @("y", "Y"), @("width", "Width"), @("height", "Height"), @("scale", "Scale"))) {
			if ([double]$Expect.($Pair[0]) -ne [double]$Hit.($Pair[1])) {
				Add-Failure "$($Vector.id) $($Pair[0]): expected $($Expect.($Pair[0])), got $($Hit.($Pair[1]))"
			}
		}
	}
	if ($Vector.PSObject.Properties.Name -contains "reason") {
		$Reason = if ($Uniform) { "template_uniform" } else { "" }
		if ($Vector.reason -ne $Reason) { Add-Failure "$($Vector.id) reason: expected $($Vector.reason), got '$Reason'" }
	}
	if ($Vector.PSObject.Properties.Name -contains "score_near") {
		$Best = [Ergopti.ScreenVision.Matcher]::Find($Image, $Template, (Get-Options $Vector 0.01), [ref]$Uniform)
		if ($null -eq $Best -or [Math]::Abs($Best.Score - [double]$Vector.score_near) -ge 1e-6) {
			Add-Failure "$($Vector.id) score: expected $($Vector.score_near)"
		}
	}
}

function Test-ResizeVector {
	param($Vector)
	$Rows = @($Vector.rows)
	$Flat = New-Object System.Collections.Generic.List[int]
	foreach ($Row in $Rows) { foreach ($Value in @($Row)) { $Flat.Add([int]$Value) } }
	$Source = New-Object Ergopti.ScreenVision.GrayImage(@($Rows[0]).Count, $Rows.Count, $Flat.ToArray())
	$Got = [Ergopti.ScreenVision.Matcher]::Scale($Source, [double]$Vector.factor)
	$Expect = @($Vector.expect)
	if ($null -eq $Got -or $Got.Height -ne $Expect.Count -or $Got.Width -ne @($Expect[0]).Count) {
		Add-Failure "$($Vector.id) size"
		return
	}
	for ($Y = 0; $Y -lt $Got.Height; $Y++) {
		for ($X = 0; $X -lt $Got.Width; $X++) {
			if ([int]@($Expect[$Y])[$X] -ne $Got.Pixels[$Y * $Got.Width + $X]) {
				Add-Failure "$($Vector.id) pixel ($X, $Y): expected $(@($Expect[$Y])[$X]), got $($Got.Pixels[$Y * $Got.Width + $X])"
			}
		}
	}
}

$Families = @(
	@{ Name = "vectors"; Min = 9; Run = ${function:Test-MatchVector} },
	@{ Name = "fractional_vectors"; Min = 2; Run = ${function:Test-MatchVector} },
	@{ Name = "resize_vectors"; Min = 6; Run = ${function:Test-ResizeVector} }
)
foreach ($Family in $Families) {
	$List = @($Data.($Family.Name))
	if ($List.Count -lt $Family.Min) { Add-Failure "the corpus holds $($List.Count) $($Family.Name), expected at least $($Family.Min)" }
	foreach ($Vector in $List) { & $Family.Run $Vector }
	Write-Host "[matcher-corpus] $($Family.Name): $($List.Count) vector(s) replayed."
}

if ($Failures.Count -gt 0) { throw "$($Failures.Count) corpus divergence(s) in the C# matcher." }
Write-Host "ok - the C# matcher replays the corpus."
