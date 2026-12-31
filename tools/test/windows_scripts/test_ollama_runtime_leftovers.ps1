# tools/test/windows_scripts/test_ollama_runtime_leftovers.ps1

# ==============================================================================
# MODULE: An Ollama Server Whose Files Are Not Let Go
# DESCRIPTION:
# ollama-runtime-launch.ps1 when Windows keeps a folder it closes, when another
# program takes the place of its receipt before it is shown, and over a version
# without its program: none of these runs is said to have gone well.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_launch.ps1')

Test-Case 'a folder Windows does not close is no good end' {
	foreach ($Folder in { "$ManagedFolder\models" }, { $World.Published.version_path }) {
		New-Launch
		# What stays open ends with the process, at once.
		$World.Abandons = $true
		[Drive]::Refuse('close', (& $Folder), -1, 6)
		$Run = Invoke-Launch
		Assert-Equal @($Run.code, $Run.said, ($null -ne $World.Start)) @(1, $Refused, $true) "$Folder"
	}
}

Test-Case 'a receipt replaced before it is shown is refused' {
	New-Launch
	$World.Abandons = $true
	[Drive]::Before = "read $ReceiptFile"
	[Drive]::Meanwhile = { $Real = [Drive]::At($ReceiptFile); [System.IO.File]::Move($Real, "$Real.old"); [System.IO.File]::WriteAllText($Real, 'theirs') }
	$Run = Invoke-Launch
	Assert-Equal @($Run.code, [System.IO.File]::ReadAllText([Drive]::At($ReceiptFile))) @(1, 'theirs')
	Assert-Equal @([Scene]::Told | Where-Object { $_ -eq 'wait 7' }) @() 'the server is not left to run'
}

Complete-Test
