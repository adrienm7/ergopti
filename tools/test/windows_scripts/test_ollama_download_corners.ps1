# tools/test/windows_scripts/test_ollama_download_corners.ps1

# ==============================================================================
# MODULE: The Steps of the Ollama Download
# DESCRIPTION:
# ollama_download_archive.ps1 when its inputs are the smallest it takes, when a
# digest is none, when what it opened is not let go, and what it says then.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_download.ps1')
$Source = 'stage=source reason=refused System.Management.Automation.RuntimeException'
$Opened = { @([Drive]::Calls | Where-Object { $_ -match '^open .* C:\\app\\' }) }
$Hold = { [Drive]::Refuse('close', $ManagedFolder, 1, 6) }

Test-Case 'one millisecond is a limit' {
	New-Program
	$World.Loaded = ''
	Assert-Equal (Invoke-Program @{ ConnectTimeoutMs = 1; DeadlineMs = 1; StartedTick = 1; ProgressIntervalMs = 1 }).lines[-1].phase 'downloaded'
}

Test-Case 'a digest that is none opens nothing it would vouch for' {
	foreach ($Name in 'ManagedHelperSha256', 'AcquisitionHelperSha256', 'ProxyPolicySha256', 'UpdaterDefaultsSha256') {
		New-Program
		$Run = Invoke-Program @{ $Name = 'x' }
		Assert-Equal @($Run.code, $Run.lines[0].failure_evidence, @(& $Opened)) @(1, $Source, @()) $Name
	}
	New-Program
	$Run = Invoke-Program @{ VendorSha256 = 'x' }
	Assert-Equal @($Run.code, $Run.lines[0].failure_evidence, @(& $Opened | Where-Object { $_ -match 'vendor' })) @(1, $Source, @())
}

Test-Case 'a path that is not whole is refused as such, before Windows is asked' {
	foreach ($Change in @{ ManagedHelperPath = 'app\ollama_managed_files.ps1' }, @{ VendorDirectory = 'app\vendor' }) { New-Program; $Run = Invoke-Program $Change; Assert-Equal @($Run.code, $Run.lines[0].failure_evidence) @(1, $Source) (Format-Value $Change) }
}

Test-Case 'scripts of the network that changed load nothing' {
	New-Program
	[System.IO.File]::AppendAllText([Drive]::At('C:\app\vendor\ergopti_network_pac.ps1'), ' ')
	$Run = Invoke-Program
	Assert-Equal @($Run.code, $Run.lines[0].failure_evidence, $World.Loaded) @(1, $Source, '')
}

Test-Case 'a script in another encoding is not read as one' {
	New-Program
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\app\ollama_managed_files.ps1'), [byte[]](@(0xff, 0xfe) + [System.Text.Encoding]::Unicode.GetBytes('$World.Loaded += "utf-16 "')))
	Assert-Equal @((Invoke-Program).code, $World.Loaded) @(1, '')
}

Test-Case 'nothing is downloaded unless it is asked for' {
	New-Program
	$Run = Invoke-Program @{ Action = $null }
	Assert-Equal @($Run.code, $Run.lines[0].failure_evidence, $World.Loaded) @(1, $Source, '')
	New-Program
	& { $Given = Get-Given; . $Program @Given }
	Assert-Equal @([Spoken]::Out(), $World.Loaded) @('', '') 'reading its functions starts nothing'
}

Test-Case 'an archive that is not the pinned one is told as such' {
	New-Program
	$World.Transfer = { param($Path, $Size, $State, $Open) $Owner = & $Open $Path $Size; $Owner.stream.Dispose(); return $Size }
	Assert-Equal ((Invoke-Program).lines[-1].failure_evidence -cmatch ' reason=verify ') $true
}

Test-Case 'a folder not let go after a whole download is owed, with its journal' {
	New-Program
	$World.Transfer = { param($Path, $Size, $State, $Open) $Owner = & $Open $Path $Size; $Owner.stream.Write($World.Zip, 0, $World.Zip.Length); $Owner.stream.Dispose(); & $Hold; return $Size }
	$Run = Invoke-Program
	$Said = $Run.lines[-1]
	Assert-Equal @($Run.code, $Run.said, $Said.ok, $Said.error, $Said.creation_receipt.phase) @(1, '', $false, 'native_archive_download_refused', 'downloaded')
}

Test-Case 'a failure stays the first one, whatever happens after it' {
	New-Program
	$World.Transfer = { param($Path, $Size, $State, $Open) [Drive]::Refuse('close', $ManagedFolder, -1, 6); throw 'first' }
	$World.Abandons = $true
	try { $Run = Invoke-Program } finally { $World.Abandons = $false }
	Assert-Equal @($Run.code, $Run.said, $Run.lines[-1].error) @(1, 'Archive entry retains exact final closure debt.', 'native_archive_download_refused')
	New-Program
	$World.Transfer = { $World.ExpiresAt = $World.Looks + 1; throw 'first' }
	$Run = Invoke-Program
	Assert-Equal @($Run.code, $Run.said) @(1, '') 'nor is the time told once it failed'
}

Test-Case 'what it prints is text that refuses what is none' {
	New-Program
	('Console' -as [type])::OutputEncoding = $null
	[void](Invoke-Program)
	$Encoding = ('Console' -as [type])::OutputEncoding
	Assert-Equal @($Encoding.WebName, $Encoding.GetPreamble().Length) @('utf-8', 0)
	$Said = ''; try { [void]$Encoding.GetString([byte[]](0xff)) } catch { $Said = $_.Exception.InnerException.GetType().Name }
	Assert-Equal $Said 'DecoderFallbackException'
}

Test-Case 'a file that breaks as it is closed is owed too' {
	foreach ($File in 'releases.json', 'policy.json', 'ergopti_network_pac.ps1') {
		New-Program
		$World.File = $File
		$World.Transfer = { [Drive]::Refuse('break', $World.File, 1, 0); throw 'first' }
		$Run = Invoke-Program
		Assert-Equal @($Run.code, $Run.said) @(1, 'Archive entry retains exact final closure debt.') $File
	}
}

Test-Case 'a script that starts with a mark, or that does not read, is refused' {
	New-Program
	$File = [Drive]::At('C:\app\ollama_managed_files.ps1')
	[System.IO.File]::WriteAllText($File, [System.IO.File]::ReadAllText($File), [System.Text.UTF8Encoding]::new($true))
	Assert-Equal (Invoke-Program).code 1
	New-Program
	Write-WindowsFile 'C:\app\ollama_managed_acquisition.ps1' 'if ('
	Assert-Equal (Invoke-Program).lines[0].failure_evidence.EndsWith(' Captured acquisition source cannot be parsed.') $true
	New-Program
	Assert-Equal (Invoke-Program @{ VendorDirectory = 'vendor|x' }).lines[0].failure_evidence $Source 'nor a folder Windows cannot name'
}

Complete-Test
