# tools/test/windows_scripts/test_record_screen_edges.ps1

# ==============================================================================
# MODULE: The Clips of the Film on a Difficult Day
# DESCRIPTION:
# record-screen.ps1 over a repository whose names moved, a log cut at the wrong
# place, several windows and menus alike, and a Windows that only writes its
# refusals and ends its lines its own way.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/recorder.ps1')
$Two = @{ name = 'two'; caption = 'Two'; steps = @(@{ wait = 1 }) }
$World.Edits = @{}
$World.Start = ${function:Start-Process}
# A file of the repository as a case changes it.
function Get-Content([Parameter(Position = 0)][Alias('LiteralPath')][string]$Path, [switch]$Raw, [string]$Encoding) {
	$Text = Microsoft.PowerShell.Management\Get-Content -LiteralPath $Path -Raw
	$Name = [System.IO.Path]::GetFileName($Path)
	if ($World.Edits.ContainsKey($Name)) { return & $World.Edits[$Name] $Text }
	return $Text
}
# Windows ends its lines with two characters.
function ConvertTo-Json([Parameter(ValueFromPipeline)]$InputObject, [int]$Depth = 2, [switch]$Compress) { process { return ($InputObject | Microsoft.PowerShell.Utility\ConvertTo-Json -Depth $Depth -Compress:$Compress).Replace("`n", "`r`n") } }

Test-Case 'a name the repository does not declare is said' {
	$Shared = 'ergoptia.shared'
	$Folder = (Microsoft.PowerShell.Management\Get-Content -LiteralPath (Get-RepoPath $Shared 'core', 'fs', 'data', 'paths', 'app_dirs.toml') -Raw | Select-String '(?m)^folder_name_field = "([^"]+)"').Matches[0].Groups[1].Value
	foreach ($Row in @('app_dirs.toml', { param($Text) $Text.Replace('folder_name_field', 'other') }, 'app_dirs.toml names no app.folder_name_field'),
		@('paths.json', { param($Text) $Text.Replace("`"$Shared`"", '"other"') }, "manifest/paths.json has no id $Shared"),
		@('products.json', { param($Text) $Text.Replace("`"$Folder`"", '"other"') }, "manifest/products.json names no $Folder of the app")) {
		Set-Stage @($Two); $World.Edits = @{ $Row[0] = $Row[1] }
		Assert-Equal @((Start-Recorder).said, [Stage]::Told.Contains('notepad')) @($Row[2], $false)
	}
	$World.Edits = @{}
}

$World.Log = "$($World.Root)/local/$AppName/logs/${AppName}_2030-01-02.log"
$Shown = { param($At) "$($At.ToString('yyyy-MM-dd HH:mm:ss:fff')) INFO presentation: stage=first_visible x" }
$Ask = @{ name = 'ai'; caption = 'AI'; steps = @(@{ text = 'a'; delay = 1 }, @{ accept = $true }) }
$NoAnswer = "No prediction was shown within 30000 ms; check the driver's AI backend"

<#
.SYNOPSIS
Records a scenario that waits for a prediction, over a log written before it types; gives what it refused with.
#>
function Read-Log([scriptblock]$Text, $Scenario = $Ask) {
	Set-Stage @($Scenario); $World.Text = $Text
	$World.Meanwhile = { param($Wait) if ($Wait -eq 1000) { Write-Fixture $World.Log (& $World.Text) } }
	return (Start-Recorder).said
}

Test-Case 'the log is read where its name says, whatever another section holds' {
	$World.Edits = @{ 'app_dirs.toml' = { param($Text) "[logs.windows.logs.files]`nunified_prefix = `"wrong_`"`n`n$Text" } }
	Assert-Equal (Read-Log { & $Shown $World.Now }) ''
	$World.Edits = @{}
}

Test-Case 'only the last 64 KB of the log are read, by whole lines' {
	$Late = { & $Shown $World.Now.AddMinutes(1) }
	Assert-Equal (Read-Log { ((& $Late) + "`n").PadRight(65536) }) '' 'a log of that size, from its first line'
	Assert-Equal (Read-Log { ((& $Late) + "`n").PadRight(65537) }) $NoAnswer 'one character more, and its first line is cut'
	Assert-Equal (Read-Log { "first`n" + (& $Late) + "`n" + ('x' * 65536) }) $NoAnswer 'a line before the last 64 KB'
	Assert-Equal (Read-Log { "ab`n" + ((& $Late) + "`n").PadRight(65535) }) '' 'a line that starts right after the cut'
	Assert-Equal (Read-Log { 'ab' + ((& $Late) + "`n").PadRight(65536) }) $NoAnswer 'the end of a longer line is no line'
}

Test-Case 'a prediction counts from the last key on' {
	Assert-Equal (Read-Log { & $Shown $World.Now }) '' 'shown as the key was typed'
	$Pause = @{ name = 'ai'; caption = 'AI'; steps = @(@{ wait = 5000 }, @{ text = 'a'; delay = 1 }, @{ accept = $true }) }
	Assert-Equal (Read-Log { & $Shown $World.Now.AddSeconds(2) } $Pause) $NoAnswer 'one shown before the text was typed'
	$Twice = @{ name = 'ai'; caption = 'AI'; steps = @(@{ text = 'a'; delay = 1 }, @{ accept = $true }, @{ accept = $true }) }
	Assert-Equal @((Read-Log { & $Shown $World.Now } $Twice), @([Stage]::Told | Where-Object { $_ -eq 'accept' }).Count) @($NoAnswer, 1) 'the one that was just accepted'
}

Test-Case 'the log is let go' {
	Assert-Equal ([System.GC]::TryStartNoGCRegion(200MB)) $true
	# A collected stream closes its file: that would hide one the script forgot.
	try {
		Assert-Equal (Read-Log { & $Shown $World.Now }) ''
		Assert-Equal @([System.IO.Directory]::GetFiles('/proc/self/fd') | ForEach-Object { [string][System.IO.File]::ResolveLinkTarget($_, $false) } | Where-Object { $_ -eq $World.Log }) @()
	} finally { if ([System.Runtime.GCSettings]::LatencyMode -eq 'NoGCRegion') { [System.GC]::EndNoGCRegion() } }
}

Test-Case 'the first of several windows or menus alike is the one' {
	function Start-Process([Parameter(Position = 0)][string]$Name, [string]$WindowStyle, [switch]$PassThru, [string[]]$ArgumentList) {
		$Process = & $World.Start @PSBoundParameters
		if ($Name -eq 'notepad') { $World.Windows += [pscustomobject]@{ MainWindowHandle = [IntPtr]6; Id = 32; HasExited = $false } }
		return $Process
	}
	Set-Stage @($Two)
	Assert-Equal @((Start-Recorder).said, [Stage]::Told.Contains('front 5'), [Stage]::Told.Contains('front 6')) @('', $true, $false)
	foreach ($English in $false, $true) {
		Set-Stage @($Two)
		if ($English) { foreach ($Item in [Stage]::Elements) { if ($Item.Name -eq 'Ne pas enregistrer') { $Item.Name = "Don't save" } } }
		foreach ($Item in @([Stage]::Elements)) { [Stage]::Elements.Add([Shown]@{ Name = $Item.Name; Kind = $Item.Kind; Owner = $Item.Owner; From = $Item.From; Inside = $Item.Inside }) }
		$Run = Start-Recorder
		Assert-Equal @($Run.said, @($Run.told | Where-Object { $_ -match '^(?:expand|invoke)' }).Count) @('', 3) "English: $English"
	}
}
Test-Case 'a menu is looked for once more when its time is just over' {
	Set-Stage @($Two)
	foreach ($Item in [Stage]::Elements) { if ($Item.Name -match 'onglet') { $Item.From = 999 } }
	$World.Meanwhile = { param($Wait) if ($Wait -eq 400) { $World.Now = $World.Now.AddMilliseconds(600) } }
	Assert-Equal @((Start-Recorder).said, $World.Naps.EndsWith('600 ' + '400 ' * 6)) @('Notepad Close tab command not found', $true)
}

Test-Case 'the list of the clips is plain text with plain line ends' {
	Set-Stage @($Two)
	Assert-Equal (Start-Recorder).said ''
	$Bytes = [System.IO.File]::ReadAllBytes($World.Clips)
	$Text = [System.Text.Encoding]::UTF8.GetString($Bytes)
	Assert-Equal @($Bytes[0], $Text.StartsWith("{`n  `"system`""), $Text.Contains("`r")) @([byte][char]'{', $true, $false)
}

Test-Case 'a refusal Windows only writes ends the recording' {
	function Start-Process([Parameter(Position = 0)][string]$Name) { Write-Error "No $Name here." }
	Set-Stage @($Two)
	Assert-Equal @((Start-Recorder).said, $World.Naps) @('No notepad here.', '')
}

Complete-Test
