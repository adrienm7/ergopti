# tools/test/windows_scripts/test_network_relay_probe.ps1

# ==============================================================================
# MODULE: What a Relay Answers Before the Ollama Server Depends on It
# DESCRIPTION:
# The questions ergopti_route_plan.ps1 asks a relay: whether it is there, whether
# it opens a tunnel without a login, and what the program that signs in to it
# printed. Nothing of a relay is ever quoted by an answer.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/relay_client.ps1')
. (Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_route_plan.ps1')

<#
.SYNOPSIS
Whether a relay is reached; what was asked and what stays open must be as told.
#>
function Find-Relay([string]$Relay, [string[]]$Told) {
	$Answer = Test-ErgoptiRelayReachable -Relay $Relay -TimeoutMs 30
	Assert-Equal @(@([Wire]::Told), [Wire]::Open) @($Told, 0) 'who was asked, and what stays open'
	return $Answer
}

Test-Case 'a relay is there when it takes a connection in time' {
	[Wire]::Clear()
	Assert-Equal (Find-Relay 'http://relay.example:8080/' 'relay.example 8080') $true
	foreach ($Pair in @('http://[::1]:1/', '::1 1'), @('http://p/', 'p 80')) { [Wire]::Clear(); Assert-Equal (Find-Relay $Pair[0] $Pair[1]) $true $Pair[0] }
	foreach ($Door in 'refused', 'silent') { [Wire]::Clear(); [Wire]::Door = $Door; Assert-Equal (Find-Relay 'http://p:1/' 'p 1') $false $Door }
	[Wire]::Clear(); [Wire]::Connected = $false
	Assert-Equal (Find-Relay 'http://p:1/' 'p 1') $false 'a connection that was lost at once'
	foreach ($Relay in 'relay', 'http://p:0/', 'other://p') { [Wire]::Clear(); Assert-Equal (Find-Relay $Relay @()) $false $Relay }
}

<#
.SYNOPSIS
Asks a relay that answers with this text for a tunnel; it must let go of its connection.
#>
function Open-Tunnel([string]$Reply, [string]$Door = 'reached', [bool]$Closes = $true, [string]$Relay = 'http://relay.example:8080') {
	[Wire]::Clear(); [Wire]::Reply = $Reply; [Wire]::Door = $Door; [Wire]::Closes = $Closes
	$Answer = Test-ErgoptiRelayTunnel -Relay $Relay -Target 'registry.example:443' -TimeoutMs 30
	Assert-Equal ([Wire]::Open) 0 'what stays open'
	return $Answer
}
$Head = { param($Status, [string[]]$Lines = @()) (@("HTTP/1.1 $Status") + $Lines -join "`r`n") + "`r`n`r`n" }

Test-Case 'a tunnel is asked for as the server will, without a login' {
	Assert-Equal (Open-Tunnel ((& $Head '200 OK' 'Via: x') + 'more')) 'open'
	Assert-Equal @([System.Text.Encoding]::ASCII.GetString([Wire]::Sent.ToArray()), @([Wire]::Told), [Wire]::ReadLimit, [Wire]::WriteLimit) @("CONNECT registry.example:443 HTTP/1.1`r`nHost: registry.example:443`r`n`r`n", @('relay.example 8080'), 30, 30)
	Assert-Equal ([Wire]::Reads) (& $Head '200 OK' 'Via: x').Length 'nothing is read past the headers'
	Assert-Equal @((Open-Tunnel 'HTTP/1.0 200' -Relay 'http://[fd00::1]:3128'), @([Wire]::Told)) @('open', @('fd00::1 3128')) 'a relay that says no more than its status'
}

Test-Case 'a login the server cannot do is told apart from any other refusal' {
	foreach ($Name in 'NTLM', 'Negotiate', 'Kerberos', 'negotiate', 'NTLM abc=') { Assert-Equal (Open-Tunnel (& $Head '407 No' 'Proxy-Authenticate: Basic realm="x"', "Proxy-Authenticate: $Name")) 'windows_login' $Name }
	foreach ($Lines in @(), 'Proxy-Authenticate: Basic', 'Proxy-Authenticate: NTLMv3', 'X-Proxy-Authenticate: NTLM') { Assert-Equal (Open-Tunnel (& $Head '407 No' $Lines)) 'credentials' "$Lines" }
	foreach ($Reply in (& $Head '201 Created'), (& $Head '403 No'), (& $Head '408 Late' 'Proxy-Authenticate: NTLM'), (& $Head '502 No'), 'SSH-2.0', '', "HTTP/2 200`r`n`r`n") { Assert-Equal (Open-Tunnel $Reply) 'refused' $Reply }
}

Test-Case 'a relay that is not there, or says nothing, is not reached' {
	foreach ($Door in 'refused', 'silent') { Assert-Equal @((Open-Tunnel (& $Head '200 OK') $Door), [Wire]::Sent.Count) @('unreachable', 0) $Door }
	foreach ($Reply in '', 'HTTP/1.1 200 OK') { Assert-Equal (Open-Tunnel $Reply 'reached' $false) 'unreachable' "after « $Reply »" }
	Assert-Equal @((Open-Tunnel ((& $Head '200 OK').TrimEnd() + "`r`nX: " + 'x' * 20000)), [Wire]::Reads) @('open', 16384) 'headers without an end are read up to a limit'
}

Test-Case 'only a plain relay is asked, for one address' {
	[Wire]::Clear()
	foreach ($Relay in 'https://p:1', 'http://me@p:1', 'http://p', 'http://p:1/', 'p:1') { Assert-Refused { Test-ErgoptiRelayTunnel -Relay $Relay -Target 'a:443' -TimeoutMs 30 } 'Only a plain http relay can be probed.' }
	foreach ($Target in 'a', 'A:443', "a:443`r`nX: y", 'a:443/x', 'a:123456') { Assert-Refused { Test-ErgoptiRelayTunnel -Relay 'http://p:1' -Target $Target -TimeoutMs 30 } 'The tunnel target must be host:port.' }
	Assert-Equal @([Wire]::Told) @()
}

Test-Case 'the program that signs in is given a plain relay only' {
	$Longest = 'a' * 253
	foreach ($Pair in @('http://Proxy.Corp:3128/', 'http://proxy.corp:3128'), @('http://p:1', 'http://p:1'), @('http://p:65535', 'http://p:65535'), @("http://${Longest}:1", "http://${Longest}:1")) { Assert-Equal (New-ErgoptiRelayUpstream $Pair[0]) $Pair[1] }
	foreach ($Proxy in $null, 7, 'https://p:1', 'http://me@p:1', 'http://p', "http://p:1`n", 'http://p:0', 'http://p:65536', 'http://a..b:1', "http://a${Longest}:1", [System.Text.StringBuilder]::new('http://p:1')) { Assert-Equal (New-ErgoptiRelayUpstream $Proxy) '' "$Proxy" }
}

Test-Case 'the program that signs in is called with exact words' {
	$Probe = @{ Upstream = 'http://p:1'; Authority = 'a.example:443'; DialMs = 1; HandshakeMs = 2 }
	$Run = @{ Upstream = 'http://p:1'; Variable = 'HTTPS_PROXY'; DialMs = 1; HandshakeMs = 2; IdleMs = 3 }
	Assert-Equal (New-ErgoptiRelayProbeArguments @Probe) 'probe --upstream http://p:1 --authority a.example:443 --dial-timeout-ms 1 --handshake-timeout-ms 2'
	Assert-Equal (New-ErgoptiRelayRunPrefix @Run) 'run --upstream http://p:1 --variable HTTPS_PROXY --dial-timeout-ms 1 --handshake-timeout-ms 2 --idle-timeout-ms 3 --'
	foreach ($Change in @{ Upstream = 'http://P:1' }, @{ Upstream = 'x' }, @{ Authority = 'a.example' }, @{ Authority = "a:1`n" }, @{ Authority = 'a:1 --x' }) { $Words = $Probe.Clone(); foreach ($Key in $Change.Keys) { $Words[$Key] = $Change[$Key] }; Assert-Refused { New-ErgoptiRelayProbeArguments @Words } 'The relay probe requires a plain upstream and authority.' }
	foreach ($Change in @{ Upstream = 'http://P:1' }, @{ Upstream = 'x' }, @{ Variable = '2A' }, @{ Variable = "A`n" }, @{ Variable = 'A B' }) { $Words = $Run.Clone(); foreach ($Key in $Change.Keys) { $Words[$Key] = $Change[$Key] }; Assert-Refused { New-ErgoptiRelayRunPrefix @Words } 'The relay run requires a plain upstream and variable.' }
}

Test-Case 'the answer of that program is one exact line, and its status agrees' {
	$Contract = Get-Content (Get-RepoPath 'ergoptia.shared' 'core', 'network', 'data', 'proxy_auth_relay.json') -Raw | ConvertFrom-Json
	$Read = { param($Code, $Line) Read-ErgoptiRelayProbe $Code $Line $Contract }
	$None = @{ Status = 'refused'; Reason = 'relay_unavailable' }
	$Free = '{"schema":1,"status":"not_needed"}'; $Login = '{"schema":1,"status":"required","scheme":"ntlm"}'; $No = '{"schema":1,"status":"refused","reason":"sign_in_rejected"}'
	foreach ($End in '', "`n", "`r`n") {
		Assert-Equal (& $Read 0 "$Free$End") @{ Status = 'not_needed' }
		Assert-Equal (& $Read 0 "$Login$End") @{ Status = 'required'; Scheme = 'ntlm' }
		foreach ($Code in 2, 3) { Assert-Equal (& $Read $Code "$No$End") @{ Status = 'refused'; Reason = 'sign_in_rejected' } "status $Code" }
	}
	foreach ($Case in @(3, $Free), @(3, $Login), @(0, $No), @(1, $No), @(0, $Login.Replace('ntlm', 'basic')), @(3, $No.Replace('sign_in_rejected', 'other')), @(3, $No.Replace('sign_in_rejected', 'relay_unavailable')), @(0, "$Free`n$Free"), @(0, 'x'), @(0, ''), @('0', $Free), @($null, $Free), @(0, $null), @(0, [System.Text.StringBuilder]::new($Free))) {
		Assert-Equal (& $Read $Case[0] $Case[1]) $None "$($Case[0]) with $($Case[1])"
	}
}

Complete-Test
