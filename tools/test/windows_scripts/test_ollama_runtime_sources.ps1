# tools/test/windows_scripts/test_ollama_runtime_sources.ps1

# ==============================================================================
# MODULE: What the Ollama Launcher Reads, to the Byte
# DESCRIPTION:
# The code and the settings ollama-runtime-launch.ps1 was given: held from their
# first byte, read as they were written, refused when they are no text, and every
# digest and reader closed.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/held_readers.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_watch.ps1')
[Spoken]::Clear()
. (Join-Path $PSScriptRoot 'lib/ollama_launcher_functions.ps1')
$World.Loaded = [Spoken]::Error()
$Utf8 = [System.Text.UTF8Encoding]::new($false)
$Mark = [byte[]](0xef, 0xbb, 0xbf)

<#
.SYNOPSIS
Writes these bytes to a file of the Windows disk; gives their digest.
#>
function Set-Bytes([string]$Path, [byte[]]$Bytes) {
	Write-WindowsFile $Path ''
	[System.IO.File]::WriteAllBytes([Drive]::At($Path), $Bytes)
	return Get-FileDigest $Path
}

<#
.SYNOPSIS
Requires a body to refuse bytes that are no text, and to close all it opened.
#>
function Assert-NoText([scriptblock]$Body) {
	$Said = ''
	try { [void](& $Body) } catch { $Said = $_.Exception.Message }
	Assert-Equal @(($Said -match 'Unable to translate bytes'), @([Drive]::Held)) @($true, @()) "the refusal: $Said"
	Assert-Unheld
}

Test-Case 'the helper is held at its first byte, with the words it was written in' {
	New-Scene
	$Read = Read-OllamaRuntimeSource 'C:\app\a.ps1' (Set-Bytes 'C:\app\a.ps1' $Utf8.GetBytes("'$([char]0xe9)'"))
	Assert-Equal @((& $Read.block), $Read.stream.Position) @([string][char]0xe9, 0)
	$Read.stream.Dispose(); Assert-Unheld
	$Read = Read-OllamaRuntimeSource 'C:\app\a.ps1' (Set-Bytes 'C:\app\a.ps1' ($Mark + $Utf8.GetBytes("'ran'")))
	Assert-Equal ([int]$Read.block.ToString()[0]) 0xfeff 'a mark is a part of the captured code'
	$Read.stream.Dispose()
	Assert-NoText { Read-OllamaRuntimeSource 'C:\app\a.ps1' (Set-Bytes 'C:\app\a.ps1' ([byte[]](0x27, 0xe9, 0x27))) }
}

Test-Case 'the scripts of the proxy are held the same way' {
	New-Scene
	$Names = Get-OllamaRuntimeVendorNames
	$Set = { param([byte[]]$First) $Text = ''; foreach ($Name in $Names) { $Text += "$Name`n$(Set-Bytes "C:\vendor\$Name" $(if ($Name -eq $Names[0]) { $First } else { $Utf8.GetBytes("'$Name'") }))`n" }; Get-Digest $Utf8.GetBytes($Text) }
	$Sources = Open-OllamaRuntimeVendor 'C:\vendor' (& $Set $Utf8.GetBytes("'$([char]0xe9)'"))
	Assert-Equal @((& $Sources[$Names[0]].block), @($Sources.Values | ForEach-Object { $_.stream.Position }), @($Sources.Values | ForEach-Object { $_.stream.CanRead })) @([string][char]0xe9, @(0, 0, 0, 0, 0), @($true, $true, $true, $true, $true))
	foreach ($Source in $Sources.Values) { $Source.stream.Dispose() }
	Assert-Unheld
	$Sources = Open-OllamaRuntimeVendor 'C:\vendor' (& $Set ($Mark + $Utf8.GetBytes("'ran'")))
	Assert-Equal ([int]$Sources[$Names[0]].block.ToString()[0]) 0xfeff
	foreach ($Source in $Sources.Values) { $Source.stream.Dispose() }
	Assert-NoText { Open-OllamaRuntimeVendor 'C:\vendor' (& $Set ([byte[]](0x27, 0xe9, 0x27))) }
}

Test-Case 'settings that are no text are refused' {
	New-Scene
	$Latin = [System.Text.Encoding]::Latin1.GetBytes('{"schema_version":1,"serve_environment":{"A":"' + [char]0xe9 + '"}}')
	Assert-NoText { Read-OllamaServeEnvironment 'C:\app\a.json' (Set-Bytes 'C:\app\a.json' $Latin) }
	Assert-NoText { Read-OllamaRuntimeJson 'C:\app\a.json' (Set-Bytes 'C:\app\a.json' $Latin) }
	$Image = Open-OllamaRelayImage 'C:\app\a.json' (Get-FileDigest 'C:\app\a.json')
	$Image.Dispose(); Assert-Unheld
}

Test-Case 'one byte is a size, though no setting' {
	New-Scene
	Assert-Refused { Read-OllamaServeEnvironment 'C:\app\a.json' (Set-Bytes 'C:\app\a.json' $Utf8.GetBytes('1')) } 'The serve environment declaration is invalid.'
}

Test-Case 'a job that says it is empty is told, and waited for' {
	New-Scene; [Spoken]::Clear(); $global:Error.Clear()
	foreach ($Count in 0, 1) { [Scene]::Members.Enqueue($Count) }
	Wait-OllamaRuntimeDescendants
	Assert-Equal @($World.Slept, [Spoken]::Error().Trim(), $global:Error[0].Exception.Message) @('50 ', 'Owned runtime retains image leases: exact job accounting is unavailable.', 'Current job accounting cannot exclude its live wrapper.')
}

Test-Case 'a script that borrows the checks starts no server, and gets them strict' {
	Assert-Equal $World.Loaded ''
	Assert-Refused { Get-OllamaRuntimeRemaining @{ deadline_ms = 5 } } "The property 'started_tick' cannot be found on this object. Verify that the property exists."
}

Complete-Test
