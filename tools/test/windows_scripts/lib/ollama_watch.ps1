# tools/test/windows_scripts/lib/ollama_watch.ps1

# ==============================================================================
# MODULE: Why the Ollama Scripts Refuse
# DESCRIPTION:
# Lets a case act just before a file is read back, and reads the rule behind a
# refusal. Dot-sourced after ollama_runtime.ps1, with held_readers.ps1 before it.
# ==============================================================================

# Appended to the helper a script is given: what a case does before a file is read back.
$Hooks = @'

function Open-OllamaReadFile([string]$Path, [bool]$Retire = $false) { & $World.BeforeRead $Path $Retire; return [Ergopti.Ollama.ManagedNative]::OpenRegularFile($Path, $Retire) }
function Initialize-OllamaRuntimeObservation([string]$Directory) { $World.Directory = $Directory }
'@

<#
.SYNOPSIS
Gives the helper of a script its hooks; gives its new digest.
#>
function Add-Hooks {
	$World.BeforeRead = { }; $World.Directory = $null
	[System.IO.File]::AppendAllText([Drive]::At('C:\app\ollama_managed_files.ps1'), $Hooks)
	return Get-FileDigest 'C:\app\ollama_managed_files.ps1'
}

<#
.SYNOPSIS
Requires the last run to have been refused for this reason, with its digests and readers closed.
#>
function Assert-Reason([string]$Reason, [string]$What = '') {
	$Said = [string]$World.Why
	if (-not $Said.StartsWith("$Reason ", [System.StringComparison]::Ordinal)) { throw "$What was refused for « $Said » instead of « $Reason »" }
	Assert-Unheld $What
}
