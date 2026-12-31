# tools/test/windows_scripts/test_route_plan.ps1

# ==============================================================================
# MODULE: One Relay for a Whole Download
# DESCRIPTION:
# The rules of ergopti_route_plan.ps1 at their limits: what a plan may name, the
# relay the owned server is given, and what the sign-in relay is asked and says.
# The cases every system shares are replayed by test-windows-route-plan.cjs.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Set-StrictMode -Off
. (Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_route_plan.ps1')

Test-Case 'a plan names plain hosts alone' {
	foreach ($Pair in @('A.Example.', 'a.example'), @('mutated', 'mutated'), @(('a' * 253), ('a' * 253)), @(('a' * 254), $null), @('', $null), @('a_b', $null), @('a..b', $null)) { Assert-Equal (ConvertTo-ErgoptiRoutePlanHost $Pair[0]) $Pair[1] $Pair[0] }
	foreach ($Pair in @('https://a.example', 'a.example'), @('http://a.example', $null), @('https://a.example/', $null), @(7, $null), @(@('https://a.example'), $null)) { Assert-Equal (Get-ErgoptiRoutePlanOriginHost $Pair[0]) $Pair[1] (Format-Value $Pair[0]) }
}

Test-Case 'a route is direct, or a relay with a port' {
	foreach ($Route in 'direct', 'http://p:1', 'https://p:65535', 'socks5h://me:x@p:00080', 'http://[::1]:1') { Assert-Equal (Test-ErgoptiRoutePlanRoute $Route) $true $Route }
	foreach ($Route in 'Direct', 'http://p', 'http://p:0', 'http://p:65536', 'http://p:000080', 'http://a!b:80', 'http://[zz]:1', 'http://@p:1', 'http://m e@p:1', 'ftp://p:1', 7, @('http://p:1')) { Assert-Equal (Test-ErgoptiRoutePlanRoute $Route) $false (Format-Value $Route) }
}

Test-Case 'a plan holds one relay, and the hosts that need none' {
	$Row = { param($Name, $Route) @{ origin = "https://$Name"; route = $Route } }
	$Plan = New-ErgoptiRoutePlan @((& $Row 'a' 'http://p:1'), (& $Row 'b' 'direct'), (& $Row 'c' 'direct'))
	Assert-Equal @($Plan.Ok, $Plan.Proxy, $Plan.NoProxy) @($true, 'http://p:1', 'b,c')
	Assert-Equal (New-ErgoptiRoutePlan @([pscustomobject](& $Row 'a' 'direct'))).Proxy 'direct'
	foreach ($Entry in $null, 7, [pscustomobject]@{ origin = 'https://a' }, [pscustomobject]@{ route = 'direct' }) { Assert-Equal (New-ErgoptiRoutePlan @((& $Row 'a' 'direct'), $Entry)) @{ Ok = $false; Reason = 'route-plan-invalid' } (Format-Value $Entry) }
	foreach ($Pair in @('https://a/x', 'proxy'), @('https://me@B:8443/x', 'direct')) { Assert-Equal (Resolve-ErgoptiRoutePlanRedirect $Plan $Pair[0]) @{ Ok = $true; Route = $Pair[1] } $Pair[0] }
	foreach ($Url in 7, @('https://a/'), 'https://a/x y', 'http://a/', 'https://me@/', 'https://a_b/') { Assert-Equal (Resolve-ErgoptiRoutePlanRedirect $Plan $Url) @{ Ok = $false; Reason = 'route-plan-invalid' } (Format-Value $Url) }
	foreach ($Url in 'https://d/', 'https://mutated/') { Assert-Equal (Resolve-ErgoptiRoutePlanRedirect $Plan $Url).Reason 'route-plan-unplanned-host' }
}

<#
.SYNOPSIS
What the owned server is given when these are the ways found, some relays answering.
#>
function Find-Owned([object[]]$Routes, [string[]]$Reached = @(), $Answer = @{ Ok = $true; Routes = $Routes }) {
	$World.Asked = @(); $World.Reached = $Reached; $World.Found = $Answer
	$Given = Get-ErgoptiOwnedProxyEnvironment @('https://a.example') { $World.Found } { } { param($Relay) $World.Asked += $Relay; $World.Reached -contains $Relay }
	if (-not $Given.Ok) { return $Given.Reason }
	return "$($Given.Mode) [$($Given.Proxy)] $(@($Given.Environment.Keys | ForEach-Object { "$_=$($Given.Environment[$_])" }) -join ' ')".TrimEnd()
}

Test-Case 'the server gets the first way that works, as a browser would' {
	$Direct = @{ Kind = 'direct'; Endpoint = ''; Source = 'native_direct' }
	$One = @{ Kind = 'proxy'; Endpoint = 'http://one:1/'; Source = 'native_proxy' }
	$Two = @{ Kind = 'proxy'; Endpoint = 'http://two:1/'; Source = 'native_proxy' }
	$Chosen = @{ Kind = 'proxy'; Endpoint = 'http://127.0.0.1:9/'; Relay = 'socks5://me:x@far:1'; Source = 'override' }
	$By = { param($Relay) "relay [$Relay] HTTPS_PROXY=$Relay" }
	Assert-Equal @((Find-Owned @($Direct, $One)), $World.Asked) @('direct []', @()) 'what needs no relay is not tried'
	Assert-Equal @((Find-Owned @($One, $Two, $Direct) 'http://one:1/', 'http://two:1/'), $World.Asked) @((& $By 'http://one:1'), @('http://one:1/'))
	Assert-Equal @((Find-Owned @($One, $Two, $Direct) 'http://two:1/'), $World.Asked) @((& $By 'http://two:1'), @('http://one:1/', 'http://two:1/'))
	Assert-Equal @((Find-Owned @($One, $Two)), $World.Asked) @((& $By 'http://two:1'), @('http://one:1/')) 'the last is taken untried'
	Assert-Equal @((Find-Owned @($Chosen, $Direct)), $World.Asked) @((& $By 'socks5://me:x@far:1'), @()) 'the relay of the user is given as it was written'
	foreach ($Source in 'environment', 'environment_bypass') { Assert-Equal @((Find-Owned @(@{ Kind = 'proxy'; Endpoint = 'http://one:1/'; Source = $Source }, $Direct)), $World.Asked) @('inherit []', @()) $Source }
	Assert-Equal (Find-Owned @([pscustomobject]$One)) (& $By 'http://one:1')
	Assert-Equal (Find-Owned @(@{ Kind = 'direct'; Endpoint = ''; Source = 'override' })) 'direct [] NO_PROXY=*' 'a direct way the user chose beats a relay of the environment'
	foreach ($Wrong in @{ Kind = 'socks'; Endpoint = 'http://one:1/'; Source = 'x' }, @{ Kind = 'proxy'; Endpoint = 7; Source = 'x' }) { Assert-Equal (Find-Owned @($Wrong)) 'route-plan-invalid' (Format-Value $Wrong) }
	Assert-Equal @((Find-Owned @(@{ Kind = 'proxy'; Endpoint = 7; Source = 'x' }, $One)), $World.Asked) @('route-plan-invalid', @())
	foreach ($Answer in $null, @{ Ok = $false; Routes = @($One) }, @{ Ok = $true; Routes = @() }) { Assert-Equal (Find-Owned @() @() $Answer) 'route-lookup-refused' (Format-Value $Answer) }
}

Test-Case 'an address that is not whole stops the start, and is not guessed' {
	$Said = 'nothing'; try { $Said = Find-Owned @(@{ Kind = 'proxy'; Endpoint = 'http://p:1/' }) } catch { }
	Assert-Equal $Said 'nothing'
}

<#
.SYNOPSIS
Asks a relay that answers this for a tunnel; gives the verdict, what was read and the limits it kept.
#>
function Open-Tunnel([string]$Said, [bool]$Answers = $true, [string]$Target = 'a.example:443') {
	$World.Said = $Said; $World.At = 0; $World.Closed = 0; $World.Answers = $Answers; $World.Waited = @(); $World.Sent = ''
	$World.Stream = [pscustomobject]@{ ReadTimeout = 0; WriteTimeout = 0 }
	$World.Stream | Add-Member ScriptMethod Write { param($Bytes, $From, $Count) $World.Sent += [System.Text.Encoding]::ASCII.GetString($Bytes, $From, $Count) }
	$World.Stream | Add-Member ScriptMethod Read { param($Into, $From, $Count) if ($World.At -ge $World.Said.Length) { $World.At++; return 0 }; $Into[$From] = [byte][char]$World.Said[$World.At++]; return $Count }
	$World.Client = [pscustomobject]@{ }
	$World.Client | Add-Member ScriptMethod BeginConnect { param($Name, $Port) $World.Near = "${Name}:$Port"; $Handle = [pscustomobject]@{ }; $Handle | Add-Member ScriptMethod WaitOne { param($Limit) $World.Waited += $Limit; return $World.Answers }; return [pscustomobject]@{ AsyncWaitHandle = $Handle } }
	$World.Client | Add-Member ScriptMethod EndConnect { }
	$World.Client | Add-Member ScriptMethod GetStream { return $World.Stream }
	$World.Client | Add-Member ScriptMethod Close { $World.Closed++ }
	function New-Object([string]$TypeName, $ArgumentList) { if ($TypeName -eq 'System.Net.Sockets.TcpClient') { return $World.Client }; return Microsoft.PowerShell.Utility\New-Object @PSBoundParameters }
	return Test-ErgoptiRelayTunnel 'http://[::1]:8080' $Target 70
}

Test-Case 'a relay is asked for a tunnel, for a time and a length' {
	$End = "`r`n`r`n"
	Assert-Equal @((Open-Tunnel "HTTP/1.1 200 OK${End}more"), $World.At, $World.Near, $World.Sent) @('open', 19, '::1:8080', "CONNECT a.example:443 HTTP/1.1`r`nHost: a.example:443$End") 'what follows is not read'
	Assert-Equal @($World.Waited, $World.Stream.ReadTimeout, $World.Stream.WriteTimeout, $World.Closed) @(@(70), 70, 70, 1)
	Assert-Equal @((Open-Tunnel '' $false), $World.Sent, $World.Closed) @('unreachable', '', 1) 'one that does not answer in time'
	Assert-Equal @((Open-Tunnel 'HTTP/1.1 200'), $World.At) @('open', 13) 'one that hangs up is not read again'
	Assert-Equal @((Open-Tunnel ('x' * 20000)), $World.At) @('refused', 16384)
	Assert-Equal (Open-Tunnel "HTTP/1.1 407 x`r`nProxy-Authenticate: NTLM$End") 'windows_login'
	Assert-Equal (Open-Tunnel "HTTP/1.1 407 x`r`nProxy-Authenticate: Basic$End") 'credentials'
	foreach ($Target in 'a.example', 'A:1', 'a:123456', "a:1`r`nx") { Assert-Refused { Open-Tunnel '' $true $Target } 'The tunnel target must be host:port.' }
}

Test-Case 'only a plain relay is signed in to' {
	foreach ($Pair in @('http://Relay.Example:8080/', 'http://relay.example:8080'), @('http://p:1', 'http://p:1'), @('http://p:65535', 'http://p:65535'), @("http://$('a' * 253):1", "http://$('a' * 253):1")) { Assert-Equal (New-ErgoptiRelayUpstream $Pair[0]) $Pair[1] }
	foreach ($Relay in "http://$('a' * 254):1", 'http://a..b:1', 'http://p:0', 'http://p:65536', 'https://p:1', 'http://me@p:1', 7, $null) { Assert-Equal (New-ErgoptiRelayUpstream $Relay) '' (Format-Value $Relay) }
	Assert-Equal (New-ErgoptiRelayProbeArguments 'http://p:1' 'a.example:443' 5 6) 'probe --upstream http://p:1 --authority a.example:443 --dial-timeout-ms 5 --handshake-timeout-ms 6'
	Assert-Equal (New-ErgoptiRelayRunPrefix 'http://p:1' 'HTTPS_PROXY' 5 6 7) 'run --upstream http://p:1 --variable HTTPS_PROXY --dial-timeout-ms 5 --handshake-timeout-ms 6 --idle-timeout-ms 7 --'
	foreach ($Pair in @('http://P:1', 'a:1'), @('http://p:1', 'a'), @('http://p:1', 'a:1 --x')) { Assert-Refused { New-ErgoptiRelayProbeArguments $Pair[0] $Pair[1] 5 6 } 'The relay probe requires a plain upstream and authority.' }
	foreach ($Pair in @('http://P:1', 'A'), @('http://p:1', '1A'), @('http://p:1', 'A --x')) { Assert-Refused { New-ErgoptiRelayRunPrefix $Pair[0] $Pair[1] 5 6 7 } 'The relay run requires a plain upstream and variable.' }
}

Test-Case 'the answer of the relay is taken whole, with the status that goes with it' {
	$Contract = [pscustomobject]@{ exit_codes = [pscustomobject]@{ ok = 0; refused = 3; invalid_arguments = 2 }; schemes = @('ntlm'); refusals = [pscustomobject]@{ refused_here = 'x'; relay_unavailable = 'x' } }
	$Read = { param($Exit, $Text) $Said = Read-ErgoptiRelayProbe $Exit $Text $Contract; "$($Said.Status) $($Said['Scheme'])$($Said['Reason'])".TrimEnd() }
	$None = '{"schema":1,"status":"not_needed"}'; $Needed = '{"schema":1,"status":"required","scheme":"ntlm"}'; $No = { param($Why) '{"schema":1,"status":"refused","reason":"' + $Why + '"}' }
	Assert-Equal @((& $Read 0 $None), (& $Read 0 "$Needed`r`n"), (& $Read 3 (& $No 'refused_here')), (& $Read 2 (& $No 'refused_here'))) @('not_needed', 'required ntlm', 'refused refused_here', 'refused refused_here')
	foreach ($Pair in @(3, $None), @('0', $None), @($null, $None), @(0, @($None)), @(0, $null), @(3, $Needed), @(0, $Needed.Replace('ntlm', 'basic')), @(0, (& $No 'refused_here')), @(3, (& $No 'other')), @(3, (& $No 'relay_unavailable')), @(0, 'x')) { Assert-Equal (& $Read $Pair[0] $Pair[1]) 'refused relay_unavailable' (Format-Value $Pair) }
}

Complete-Test
