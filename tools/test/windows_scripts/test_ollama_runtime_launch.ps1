# tools/test/windows_scripts/test_ollama_runtime_launch.ps1

# ==============================================================================
# MODULE: The Ollama Server as the Driver Starts It
# DESCRIPTION:
# ollama-runtime-launch.ps1 run whole over a published version: the receipt it
# signs once its own server answers, the proxy it gives to it or keeps from it, and
# that all is let go at the end.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_launch.ps1')

Test-Case 'its own server answers, and it signs for it until it ends' {
	New-Launch
	$env:PROBE_ME = 'seen'
	try { $Run = Invoke-Launch } finally { $env:PROBE_ME = $null }
	Assert-Equal @($Run.code, $Run.said) @(5, '') "the status is that of the server; $($World.Why)"
	$Start = $World.Start
	Assert-Equal @($Start.FileName, $Start.Arguments, $Start.EnvironmentVariables['OLLAMA_MODELS'], $Start.EnvironmentVariables['OLLAMA_HOST'], $Start.EnvironmentVariables['NO_PROXY'], $Start.EnvironmentVariables['OLLAMA_NO_CLOUD']) @("$($World.Published.version_path)\ollama.exe", 'serve', "$ManagedFolder\models", '127.0.0.1:11434', '127.0.0.1', '1')
	Assert-Equal @($World.Asked) @('origins https://registry.example/ https://files.example/', 'https://asked/ True [] [] C:\app\policy.json C:\app\defaults.json', 'read seen', 'reach http://p/ 15')
	Assert-Equal @([Scene]::Told | Where-Object { $_ -notmatch '^handle' }) @("start $($Start.FileName) serve", 'get http://127.0.0.1:11434/api/version 59900 59900', 'answered', 'wait 7', 'dispose 7')
	Assert-Equal ([Drive]::List("$ManagedFolder\models")) $Private 'the models are private'
	Assert-Equal $World.Slept '50 ' 'it looked again a little later'
	Assert-Equal ([System.IO.File]::Exists([Drive]::At($ReceiptFile))) $false 'the receipt goes with the server'
	Assert-Equal @([Drive]::Calls | Where-Object { $_.EndsWith($ReceiptFile) } | ForEach-Object { $_.Split(' ')[0] }) @('look', 'create', 'write', 'keep', 'read', 'lease', 'erase') 'written whole before it is shown'
}

Test-Case 'the receipt names the server, the version and the way out' {
	New-Launch
	$World.Child.Ends = $false
	$Run = Invoke-Launch
	Assert-Equal @($Run.code, $World.Slept) @(1, '50 ') 'a wait that fails is a refusal'
	New-Launch
	[Scene]::Starts = { param($Start) $World.Start = $Start; $World.Child }
	$World.Port = { if ($World.Glances -gt 2) { if ($World.Glances -eq 6) { $World.Signed = Read-Signed }; & $Listen 7 } }
	$World.Glances = 0
	Assert-Equal (Invoke-Launch).code 5 "the status; $($World.Why); looks $($World.Glances)"
	$Signed = $World.Signed
	Assert-Equal @($Signed.runtime_ticket, $Signed.ticket, $Signed.root_identity, $Signed.version_identity, $Signed.manifest_sha256, $Signed.origin, $Signed.launcher_pid, $Signed.child_pid, $Signed.child_created_filetime, $Signed.leases_held, $Signed.proxy_mode, $Signed.proxy_tunnel, $Signed.proxy_relay) @(
		$Runtime, $Ticket, $World.Receipt.root_identity, $World.Receipt.stage_identity, $World.Receipt.manifest_sha256, 'http://127.0.0.1:11434', $PID, 7, 1007, 1, 'direct', 'none', 'not_applicable')
	Assert-Equal ($Signed.ready_file_identity -cmatch '^[0-9a-f]{8}:[0-9a-f]{16}$') $true
}

Test-Case 'a proxy the server can use is given to it, another one never' {
	$World.Way = { param($Proxy = 'http://relay.example:8080', $Tunnel = 'open', $Given = @{}) New-Launch; $World.Owned = @{ Ok = $true; Mode = 'relay'; Proxy = $Proxy; Environment = [ordered]@{ HTTPS_PROXY = $Proxy; NO_PROXY = 'files.example' } }; $World.Tunnel = $Tunnel
		$World.Port = { if ($World.Glances -gt 2) { if ($World.Glances -eq $World.At) { $World.Signed = Read-Signed }; & $Listen 7 } }; $World.At = 6; [void](Invoke-Launch $Given)
		$Seen = $World.Start.EnvironmentVariables; return "$($World.Signed.proxy_mode) $($World.Signed.proxy_tunnel) $($World.Signed.proxy_relay) [$($Seen['HTTPS_PROXY'])] [$($Seen['NO_PROXY'])]" }
	Assert-Equal (& $World.Way) 'relay open not_applicable [http://relay.example:8080] [files.example]'
	Assert-Equal ($World.Asked -ccontains 'tunnel http://relay.example:8080 registry.example:443 5000') $true "the tunnel: $($World.Asked -join ' / ')"
	Assert-Equal (& $World.Way 'http://me:secret@relay.example:8080') 'relay unprobed not_applicable [http://me:secret@relay.example:8080] [files.example]'
	Assert-Equal @($World.Asked | Where-Object { $_ -match '^tunnel' }) @() 'a relay with its own password needs no question'
	Assert-Equal (& $World.Way 'http://relay.example:8080' 'windows_login') 'relay windows_login relay_not_installed [] []'
}

Test-Case 'the sign-in relay stands between the server and such a proxy' {
	New-Launch
	$World.Owned = @{ Ok = $true; Mode = 'relay'; Proxy = 'http://relay.example:8080'; Environment = [ordered]@{ HTTPS_PROXY = 'http://relay.example:8080'; NO_PROXY = 'files.example' } }; $World.Tunnel = 'windows_login'
	[void](New-Program 8 "$($World.Published.version_path)\ollama.exe"); $World.Parents = @{ 8 = 7 }
	$World.Port = { if ($World.Glances -gt 2) { if ($World.Glances -eq 7) { $World.Signed = Read-Signed }; & $Listen 8 } }
	$Run = Invoke-Launch $Relays
	Assert-Equal @($Run.code, $Run.said) @(5, '')
	Assert-Equal @($World.Start.FileName, $World.Start.Arguments, $World.Start.EnvironmentVariables.ContainsKey('HTTPS_PROXY'), $World.Start.EnvironmentVariables['NO_PROXY']) @('C:\app\relay.exe', "run relay.example:8080 HTTPS_PROXY 11 12 13 `"$($World.Published.version_path)\ollama.exe`" serve", $false, 'files.example')
	Assert-Equal @($World.Signed.child_pid, $World.Signed.proxy_tunnel, $World.Signed.proxy_relay) @(8, 'relay', 'required_ntlm') 'the receipt names the server, not the relay'
	Assert-Equal @($World.Asked)[-2, -1] @('upstream http://relay.example:8080', 'reply 0 said 1')
	Assert-Equal ([Scene]::Told -ccontains 'start C:\app\relay.exe probe relay.example:8080 registry.example:443 11 12' -and [Scene]::Told -ccontains 'wait 5 14') $true "the question: $([Scene]::Told -join ' / ')"
}

Test-Case 'a relay that refuses, or is not needed, is named' {
	foreach ($Pair in @(@{ Status = 'refused'; Reason = 'login_denied' }, 'relay_refused login_denied []'), @(@{ Status = 'not_needed' }, 'open not_needed [http://relay.example:8080]')) {
		New-Launch
		$World.Owned = @{ Ok = $true; Mode = 'relay'; Proxy = 'http://relay.example:8080'; Environment = [ordered]@{ HTTPS_PROXY = 'http://relay.example:8080' } }; $World.Tunnel = 'windows_login'; $World.Reply = $Pair[0]
		$World.Port = { if ($World.Glances -gt 2) { if ($World.Glances -eq 6) { $World.Signed = Read-Signed }; & $Listen 7 } }
		[void](Invoke-Launch $Relays)
		Assert-Equal "$($World.Signed.proxy_tunnel) $($World.Signed.proxy_relay) [$($World.Start.EnvironmentVariables['HTTPS_PROXY'])]" $Pair[1]
	}
	New-Launch
	$World.Owned = @{ Ok = $true; Mode = 'relay'; Proxy = 'http://relay.example:8080'; Environment = [ordered]@{ HTTPS_PROXY = 'x' } }; $World.Tunnel = 'windows_login'; $World.Upstream = ''
	$World.Port = { if ($World.Glances -gt 2) { if ($World.Glances -eq 6) { $World.Signed = Read-Signed }; & $Listen 7 } }
	[void](Invoke-Launch $Relays)
	Assert-Equal @($World.Signed.proxy_tunnel, $World.Signed.proxy_relay) @('relay_refused', 'upstream_invalid')
}

Complete-Test
