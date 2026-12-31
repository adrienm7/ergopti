# tools/test/windows_scripts/test_network_rules.ps1

# ==============================================================================
# MODULE: The Rules That Choose a Route
# DESCRIPTION:
# Each rule of ergopti_network_routes.ps1 and ergopti_network_pac.ps1 alone: the
# shared file they read, an address, a range, a bypass list of the environment or
# of Windows, a relay and what a PAC answered.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/network.ps1')

Test-Case 'a whole number of the shared file is one that Windows can hold' {
	foreach ($Good in 0, -5, [long]7, [int]::MaxValue, [long][int]::MinValue) { Assert-Equal (Test-ErgoptiNetworkInt32 $Good) $true "$Good" }
	foreach ($Wrong in '7', 7.0, $null, $true, ([long][int]::MaxValue + 1), ([long][int]::MinValue - 1)) { Assert-Equal (Test-ErgoptiNetworkInt32 $Wrong) $false "$Wrong" }
}

Test-Case 'a refusal says no more than what was observed' {
	Assert-Equal (New-ErgoptiRouteRefusal) @{ Ok = $false; Routes = @(); Receipt = @{ backend = 'winhttp'; stage = 'proxy_resolve'; failure_provenance = 'unknown'; proxy_resolution_status = 'unavailable' } }
	Assert-Equal (New-ErgoptiRouteRefusal 'wininet' 'pac_failed' 12 $true 'winsock').Receipt @{ backend = 'wininet'; stage = 'proxy_resolve'; failure_provenance = 'verified'; proxy_resolution_status = 'pac_failed'; native_errno_domain = 'winsock'; native_errno = '12' }
	Assert-Equal (New-ErgoptiRouteRefusal 'a' 'b' 0 $true).Receipt.ContainsKey('native_errno') $false
	Assert-Equal (New-ErgoptiRouteRefusal 'a' 'b' 12 $false).Receipt.ContainsKey('native_errno') $false
	Assert-Equal (New-ErgoptiRouteRefusal 'a' 'b' 12 $true).Receipt.native_errno_domain 'win32'
	Assert-Equal (New-ErgoptiRouteRefusal -ObservedNative $true).Receipt.ContainsKey('native_errno') $false 'no number is made up'
}

Test-Case 'the step a PAC failed at is one of a closed list' {
	foreach ($Pair in @(@{ Backend = 'winhttp'; FailureOrigin = 'pac_download' }, 'native_wpad_discovery'), @(@{ Backend = 'x'; FailureOrigin = 'pac_download' }, 'native_pac_download'), @(@{ Backend = 'native_socket'; FailureOrigin = 'application_budget' }, 'native_proxy_budget'),
		@(@{ Backend = 'native_socket'; FailureOrigin = '' }, 'native_pac_evaluation'), @(@{ Backend = 'x'; FailureOrigin = '' }, 'native_proxy_lookup')) { Assert-Equal (Get-ErgoptiPacFailureStage $Pair[0]) $Pair[1] }
	Assert-Equal (New-ErgoptiPacDirectFallback $Rules 'native_pac_download') @{ Ok = $true; MaxRoutes = 128; MaxRedirects = 50; PacFallbackStage = 'native_pac_download'; Routes = @(@{ Kind = 'direct'; Endpoint = ''; Source = 'pac_unavailable_direct'; Authentication = 'none' }) }
	Assert-Equal (New-ErgoptiPacDirectFallback $Rules 'other') $null
	Assert-Equal (New-ErgoptiPacDirectFallback (New-Rules { param($Copy) $Copy.pac_unavailable_fallback.route = 'none' }) 'native_pac_download') $null
}

Test-Case 'a shared file that is not the one it knows is refused' {
	$Read = { param([scriptblock]$Change) $File = "$($World.Folder)/policy.json"; Write-Fixture $File ((New-Rules $Change) | ConvertTo-Json -Depth 9); Get-ErgoptiNetworkPolicy $File }
	foreach ($Change in { $args[0].schema_version = 2 }, { $args[0].schema_version = '1' }, { $args[0].max_selections = 0 }, { $args[0].max_selections = 4097 }, { $args[0].max_selections = 'x' }, { $args[0].max_proxy_bytes = 1 }, { $args[0].max_proxy_bytes = 1048577 }, { $args[0].max_proxy_bytes = 1.5 },
		{ $args[0].missing_native_capability = 'direct' }, { $args[0].redirects.max_hops = 0 }, { $args[0].redirects.max_hops = 'x' }) { Assert-Refused { & $Read $Change } 'Canonical proxy inventory was refused.' }
	foreach ($Change in { $args[0].max_selections = 1; $args[0].max_proxy_bytes = 2; $args[0].redirects.max_hops = 1 }, { $args[0].max_selections = 4096; $args[0].max_proxy_bytes = 1048576 }) { Assert-Equal (& $Read $Change).schema_version ([long]1) }
	$Names = @('allowed_proxy_schemes'), @('environment_precedence', 'http'), @('environment_precedence', 'https'), @('environment_bypass_precedence'), @('pac_unavailable_fallback', 'stages'), @('loopback', 'dns_hosts'), @('loopback', 'dns_suffixes'), @('loopback', 'ipv4_cidrs'), @('loopback', 'ipv6_addresses')
	foreach ($Name in $Names) {
		foreach ($Pair in @(@(), 'Invalid canonical proxy inventory.'), @('http', 'Invalid canonical proxy inventory.'), @(@('a', ''), 'Invalid canonical proxy inventory member.'), @(@('a', 'a'), 'Invalid canonical proxy inventory member.'), @(@('a', 5), 'Invalid canonical proxy inventory member.')) {
			$World.Change = $Pair[0]; $World.Path = $Name
			Assert-Refused { & $Read { param($Copy) $At = $Copy; if ($World.Path.Count -gt 1) { $At = $Copy.($World.Path[0]) }; $At.($World.Path[-1]) = $World.Change } } $Pair[1]
		}
		$World.Change = @('a', 'A')
		[void](& $Read { param($Copy) $At = $Copy; if ($World.Path.Count -gt 1) { $At = $Copy.($World.Path[0]) }; $At.($World.Path[-1]) = $World.Change })
	}
}

Test-Case 'an address to reach is a plain http one' {
	foreach ($Url in 'http://a/', 'http://mutated/', 'https://a.example:8443/b?c=d') { Assert-Equal ([string](Get-ErgoptiDestination $Url)) $Url }
	foreach ($Url in '', 'a.example', 'ftp://a/', 'https://u@a/', 'https://a/#x', 'https://a/ b', "https://a/`n", "https://a/$([char]0x7f)", 'file:///a') { Assert-Refused { Get-ErgoptiDestination $Url } 'Private destination was refused.' }
}

Test-Case 'an address is in a range by its first bits' {
	foreach ($Case in @('10.1.2.3', '10.0.0.0/8', $true), @('11.0.0.0', '10.0.0.0/8', $false), @('10.0.0.127', '10.0.0.0/25', $true), @('10.0.0.128', '10.0.0.0/25', $false), @('11.0.0.1', '10.0.0.0/25', $false), @('172.31.0.1', '172.16.0.0/12', $true), @('172.32.0.1', '172.16.0.0/12', $false), @('1.2.3.4', '0.0.0.0/0', $true), @('1.2.3.4', '1.2.3.4/32', $true), @('1.2.3.5', '1.2.3.4/32', $false),
		@('fe80::1', 'fe80::/10', $true), @('fec0::1', 'fe80::/10', $false), @('::1', '10.0.0.0/8', $false), @('10.0.0.1', '::/0', $false), @('a.example', '10.0.0.0/8', $false), @('::1', '::1/128', $true)) { Assert-Equal (Test-ErgoptiAddressRange $Case[0] $Case[1]) $Case[2] "$($Case[0]) in $($Case[1])" }
	& { Set-StrictMode -Version Latest; Assert-Equal @((Test-ErgoptiAddressRange '10.1.2.3' '10.0.0.0/8'), (Test-ErgoptiAddressRange '::1' '::1/128')) @($true, $true) 'under the strict mode of the scripts that call it' }
	foreach ($Range in '10.0.0.0', '10.0.0.0/8/9', '10.0.0.0/x', '10.0.0.0/-1', 'a/8', '10.0.0.0/33', '::/129') { Assert-Refused { Test-ErgoptiAddressRange '10.0.0.1' $Range } 'Canonical address range was refused.' }
	foreach ($Range in '10.0/8', '010.0.0.0/8', '0x0a.0.0.0/8') { Assert-Refused { Test-ErgoptiAddressRange '10.0.0.1' $Range } 'Canonical numeric address range was refused.' }
}

Test-Case 'this machine is known by its names and its addresses' {
	foreach ($Url in 'http://localhost/', 'http://LOCALHOST./', 'http://a.localhost/', 'http://127.0.0.1/', 'http://127.9.9.9/', 'http://[::1]/') { Assert-Equal (Test-ErgoptiLoopback $Url $Rules) $true $Url }
	foreach ($Url in 'http://localhost.example/', 'http://notlocalhost/', 'http://128.0.0.1/', 'http://[::2]/', 'http://a.example/') { Assert-Equal (Test-ErgoptiLoopback $Url $Rules) $false $Url }
	$Short = New-Rules { param($Copy) $Copy.loopback.dns_suffixes = @('corp') }
	Assert-Equal @((Test-ErgoptiLoopback 'http://corp/' $Short), (Test-ErgoptiLoopback 'http://a.corp/' $Short)) @($false, $true) 'a suffix alone is no name under it'
	Assert-Refused { Test-ErgoptiLoopback 'http://[::2]/' (New-Rules { param($Copy) $Copy.loopback.ipv6_addresses = @('x') }) } 'Canonical loopback address was refused.'
}

Test-Case 'a relay Windows can use is a plain http one, with a port' {
	foreach ($Pair in @('relay.example:8080', 'http://relay.example:8080/'), @('http://Relay.example:8080', 'http://relay.example:8080/'), @('http://relay.example', 'http://relay.example/'), @('http://[::1]:1', 'http://[::1]:1/'), @('http://a:65535/', 'http://a:65535/'), @('mutated:1', 'http://mutated:1/')) { Assert-Equal (Get-ErgoptiHttpRelay $Pair[0] $Rules) $Pair[1] }
	foreach ($Relay in '', 'a b:1', "a:1`n", "a$([char]0x7f):1") { Assert-Refused { Get-ErgoptiHttpRelay $Relay $Rules } 'Private relay was refused.' }
	foreach ($Relay in 'https://a:1', 'socks5://a:1', 'http://u@a:1', 'http://a:0', 'http://a:1/x', 'http://a:1/?q', 'http://a:1/#f', 'http://', 'ftp://a:1', 'http://a:99999') { Assert-Refused { Get-ErgoptiHttpRelay $Relay $Rules } 'Private relay capability was refused.' }
	$Short = New-Rules { param($Copy) $Copy.max_proxy_bytes = 3 }
	Assert-Equal (Get-ErgoptiHttpRelay 'a:1' $Short) 'http://a:1/'
	Assert-Refused { Get-ErgoptiHttpRelay 'ab:1' $Short } 'Private relay was refused.'
	Assert-Refused { Get-ErgoptiHttpRelay "$([char]0xe9):1" $Short } 'Private relay was refused.'
	Assert-Refused { Get-ErgoptiHttpRelay 'a:1' (New-Rules { param($Copy) $Copy.allowed_proxy_schemes = @('https') }) } 'Private relay capability was refused.'
}

Test-Case 'a relay the user wrote is read whole, its password too' {
	$Of = { param($Scheme, $Name, $Port, $User, $Password) @{ Scheme = $Scheme; Host = $Name; Port = $Port; User = $User; Password = $Password } }
	Assert-Equal (Get-ErgoptiRelayParts 'http://relay.example:8080') (& $Of 'http' 'relay.example' 8080 $null '')
	Assert-Equal (Get-ErgoptiRelayParts 'socks5h://[::1]:1') (& $Of 'socks5h' '::1' 1 $null '')
	Assert-Equal (Get-ErgoptiRelayParts 'https://me:p%40s%3As@a:65535') (& $Of 'https' 'a' 65535 'me' 'p@s:s')
	Assert-Equal (Get-ErgoptiRelayParts 'socks5://m%65@a:1') (& $Of 'socks5' 'a' 1 'me' '')
	Assert-Equal (Get-ErgoptiRelayParts 'http://:p@a:1') (& $Of 'http' 'a' 1 '' 'p')
	foreach ($Relay in '', 'a:1', 'http://a', 'http://a:0', 'http://a:65536', 'http://a:1/', "http://a:1`n", 'HTTP://a:1', 'socks4://a:1', 'http://a b:1', 'http://u@v@a:1') { Assert-Equal (Get-ErgoptiRelayParts $Relay) $null "« $Relay »" }
}

Test-Case 'a relay Windows cannot reach is met by one hop on this machine' {
	Assert-Equal (Resolve-ErgoptiRelayEndpoint 'http://relay.example:8080' $Rules) 'http://relay.example:8080/'
	Assert-Equal @([ErgoptiRelayHop]::Made) @() 'a plain relay needs none'
	foreach ($Pair in @('http://me:x@a:1', 40001), @('https://a:2', 40002), @('http://me:x@a:1', 40001)) { Assert-Equal (Resolve-ErgoptiRelayEndpoint $Pair[0] $Rules) "http://127.0.0.1:$($Pair[1])/" }
	Assert-Equal @([ErgoptiRelayHop]::Made) @('http a 1 [me] [x] 10000', 'https a 2 [] [] 10000') 'started once for each'
	Assert-Refused { Resolve-ErgoptiRelayEndpoint 'me:x@a:1' $Rules } 'The relay was refused.'
}

Test-Case 'the bypass list of the environment is read as its other readers do' {
	$Bypass = { param($Url, $List) Test-ErgoptiEnvironmentBypass $Url $List $Rules }
	foreach ($Case in @('http://a.example/', 'a.example', $true), @('http://a.example/', '.example', $true), @('http://a.example/', 'example', $true), @('http://a.example/', 'EXAMPLE.', $true), @('http://aexample/', 'example', $false), @('http://a.example/', 'b.example', $false), @('http://a.example/', '', $false), @('http://a.example/', ' , ', $false), @('http://a.example/', 'x, a.example ,y', $true),
		@('http://a.example/', '*', $true), @('http://a.example/', '*,b', $true), @('http://10.1.1.1/', '10.0.0.0/8', $true), @('http://a.example/', '10.0.0.0/8', $false), @('http://10.1.1.1/', '10.1.1.1', $true), @('http://10.1.1.2/', '10.1.1.1', $false), @('http://a.example/', '10.1.1.1', $false), @('http://[::1]/', '0:0::1', $true), @('http://a_b/', 'a_b', $true), @('http://a.example./', 'a.example', $true), @('http://a.example/', ',a.example', $true), @('http://a.example/', '10.0.0.0/8,a.example', $true), @('http://a.example/', '10.1.1.1,a.example', $true)) {
		Assert-Equal (& $Bypass $Case[0] $Case[1]) $Case[2] "$($Case[0]) with « $($Case[1]) »"
	}
	foreach ($List in '[::1]', 'a b', '*.example', 'a@b', 'a?b', 'a#b', 'a%b', 'a\b', '..a', 'a..b', 'a:80', "a$([char]0x7f)", 'a.example,*.b', '*,a b') { Assert-Refused { & $Bypass 'http://a.example/' $List } 'Environment bypass capability was refused.' }
	foreach ($List in '10.1', '010.1.1.1', '1') { Assert-Refused { & $Bypass 'http://a.example/' $List } 'Environment numeric bypass was refused.' }
	$Short = New-Rules { param($Copy) $Copy.max_proxy_bytes = 3 }
	Assert-Equal (Test-ErgoptiEnvironmentBypass 'http://abc/' 'abc' $Short) $true
	Assert-Refused { Test-ErgoptiEnvironmentBypass 'http://abc/' 'abcd' $Short } 'Environment bypass bound was refused.'
}

Test-Case 'the proxy written in Windows is followed for the right addresses' {
	$Way = { param($Url, $Proxy, $Bypass = '') $Found = Get-ErgoptiStaticRoutes $Url ([pscustomobject]@{ Proxy = $Proxy; Bypass = $Bypass }) $Rules 'system'; Assert-Equal $Found.Count 1; "$($Found[0].Kind) $($Found[0].Endpoint) $($Found[0].Source) $($Found[0].Authentication)" }
	$Relay = 'proxy http://p:1/ system_proxy current_user_proxy_only'
	$Alone = 'direct  system_direct none'
	$Kept = 'direct  system_bypass none'
	foreach ($Case in @('http://a.example/', 'p:1', '', $Relay), @('http://a.example/', '', '', $Alone), @('https://a.example/', 'http=q:2;https=p:1', '', $Relay), @('http://a.example/', 'HTTP=p:1 https=q:2', '', $Relay), @('https://a.example/', 'http=p:1', '', $Alone), @('https://a.example/', 'http=q:2;p:1', '', $Relay), @('https://a.example/', 'https=p:1;q:2', '', $Relay),
		@('http://a.example/', 'p:1', '*.example', $Kept), @('http://a.example/', 'p:1', 'a.*', $Kept), @('http://a.example/', 'p:1', 'example', $Relay), @('http://aXexample/', 'p:1', 'a.example', $Relay), @('http://a.example/', 'p:1', 'A.EXAMPLE', $Kept), @('http://host/', 'p:1', '<local>', $Kept), @('http://a.example/', 'p:1', '<local>', $Relay), @('http://a.example/', 'p:1', 'x; y,a.example z', $Kept), @('http://a.example/', '', 'a.example', $Kept), @('http://a.example.org/', 'p:1', 'a.example', $Relay), @('http://a.example/', 'p:1', ';a.example', $Kept), @('http://a.example/', ';p:1', '', $Relay)) {
		Assert-Equal (& $Way $Case[0] $Case[1] $Case[2]) $Case[3] "$($Case[0]) by « $($Case[1]) » less « $($Case[2]) »"
	}
	foreach ($List in 'a:80', '<x>', 'a/b') { Assert-Refused { & $Way 'http://a/' 'p:1' $List } 'WinINet bypass capability was refused.' }
	foreach ($List in 'socks=p:1', 'http=p:1;http=q:2') { Assert-Refused { & $Way 'http://a/' $List } 'WinINet scheme map was refused.' }
	foreach ($List in 'p:1 q:2', ';') { Assert-Refused { & $Way 'http://a/' $List } 'WinINet static route capability was refused.' }
	Assert-Refused { & $Way 'http://a/' 'http=p:1;https=ftp://q' } 'Private relay capability was refused.'
}

Test-Case 'what a PAC answered is followed in its order, or refused whole' {
	$Read = { param($Text, $Given = $Rules) ConvertFrom-ErgoptiPacRoutes $Text $Given }
	$Direct = @{ Kind = 'direct'; Endpoint = ''; Source = 'native_direct'; Authentication = 'none' }
	$Proxy = @{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Source = 'native_proxy'; Authentication = 'current_user_proxy_only' }
	Assert-Equal (& $Read 'PROXY p:1; DIRECT') @($Proxy, $Direct)
	Assert-Equal (& $Read ' DIRECT ') @($Direct)
	foreach ($Text in 'SOCKS p:1', 'direct', 'proxy p:1', 'PROXY p:1 q', 'PROXY p:1;', 'HTTPS p:1', 'PROXY') { Assert-Refused { & $Read $Text } 'Unsupported PAC route cannot be discarded.' }
	foreach ($Text in '', "DIRECT`n", "DIRECT$([char]0x7f)") { Assert-Refused { & $Read $Text } 'Complete native PAC answer was refused.' }
	$Short = New-Rules { param($Copy) $Copy.max_proxy_bytes = 6; $Copy.max_selections = 1 }
	Assert-Equal (& $Read 'DIRECT' $Short) @($Direct)
	Assert-Refused { & $Read 'DIRECT;' $Short } 'Complete native PAC answer was refused.'
	Assert-Refused { & $Read 'DIRECT;DIRECT' (New-Rules { param($Copy) $Copy.max_selections = 1 }) } 'Complete PAC selection bound was refused.'
}

Complete-Test
