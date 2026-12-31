# tools/test/windows_scripts/test_network_routes.ps1

# ==============================================================================
# MODULE: The Route to an Address
# DESCRIPTION:
# What Resolve-ErgoptiNativeNetworkRoutes answers for each source of a route, in
# their order: this machine, the user's own choice, the environment, the settings
# of Windows, its PAC and its WPAD; and what a slow or failing one becomes.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/network.ps1')

# The identity of the PAC program is built with it: the test writes its own.
$World.Manifest = "$($World.Root)/pac.json"
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_network_pac.json') { return $World.Manifest }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}
$Good = '{"schema_version":1,"exe_sha256":"' + ('a' * 64) + '","source_fingerprint":"' + ('b' * 64) + '"}'

<#
.SYNOPSIS
The settings of Windows, as its native reader gives them.
#>
function New-Settings([hashtable]$Change = @{}) {
	$Settings = [ordered]@{ Ok = $true; Absent = $false; AutoDetect = $false; PacUrl = ''; Proxy = ''; Bypass = ''; NativeError = 0; FailureOrigin = '' }
	foreach ($Key in $Change.Keys) { $Settings[$Key] = $Change[$Key] }
	return [pscustomobject]$Settings
}

<#
.SYNOPSIS
Asks for a route over an environment and settings; gives « source kind endpoint ... », or the refusal.
#>
function Find-Route([string]$Url = 'https://a.example/', $Environment = @{}, $Settings = (New-Settings), [int]$Budget = 60000, [string]$Policy = $PolicyFile, [string]$Defaults = $DefaultsFile) {
	[Net1]::Asked.Clear()
	Write-Fixture $World.Manifest $(if ($World.Text) { $World.Text } else { $Good })
	if ($World.Raw) { [System.IO.File]::WriteAllBytes($World.Manifest, $World.Raw) }
	$World.Settings = $Settings
	$World.Table = [Collections.Hashtable]::new([StringComparer]::Ordinal); if ($Environment -is [hashtable]) { foreach ($Key in $Environment.Keys) { $World.Table[$Key] = $Environment[$Key] } }
	# Two names that differ by their case alone cannot stand in one literal: « name=value ».
	else { foreach ($Pair in $Environment) { $Name, $Value = $Pair.Split('=', 2); $World.Table[$Name] = $Value } }
	$Answer = Resolve-ErgoptiNativeNetworkRoutes $Url $Budget { param($Bytes) [Net1]::Asked.Add("settings $Bytes"); if ($World.Settings -is [scriptblock]) { & $World.Settings } else { $World.Settings } } { param($Name) $World.Table[$Name] } $Policy $Defaults
	$World.Answer = $Answer
	if (-not $Answer.Ok) { return "refused $($Answer.Receipt.backend) $($Answer.Receipt.proxy_resolution_status) $($Answer.Receipt.failure_provenance) $($Answer.Receipt.native_errno_domain) $($Answer.Receipt.native_errno)".TrimEnd() }
	Assert-Equal @($Answer.MaxRoutes, $Answer.MaxRedirects) @([long]128, [long]50) 'the limits of the shared file'
	return @($Answer.Routes | ForEach-Object { "$($_.Source) $($_.Kind) $($_.Endpoint) $($_.Authentication)" }) -join '; '
}

Test-Case 'this machine is always reached directly' {
	Assert-Equal (Find-Route 'http://127.0.0.1:11434/' @{ http_proxy = 'p:1'; ERGOPTI_PROXY_OVERRIDE = 'http://p:1' }) 'loopback direct  none'
	Assert-Equal @([Net1]::Asked) @() 'without asking Windows'
}

Test-Case 'the choice of the user comes before all else' {
	Assert-Equal (Find-Route 'https://a.example/' @{ ERGOPTI_PROXY_OVERRIDE = 'direct'; https_proxy = 'p:1' }) 'override direct  none'
	Assert-Equal (Find-Route 'https://a.example/' @{ ERGOPTI_PROXY_OVERRIDE = 'http://relay.example:8080'; https_proxy = 'p:1' }) 'override proxy http://relay.example:8080/ current_user_proxy_only'
	Assert-Equal $World.Answer.Routes[0].Relay 'http://relay.example:8080'
	Assert-Equal (Find-Route 'https://a.example/' @{ ERGOPTI_PROXY_OVERRIDE = 'socks5://me:x@relay.example:1080' }) 'override proxy http://127.0.0.1:40001/ current_user_proxy_only'
	Assert-Equal $World.Answer.Routes[0].Relay 'socks5://me:x@relay.example:1080' 'the real relay, for a client that reads it'
	foreach ($Wrong in 'refused', 'Direct', 'http://a') { Assert-Equal (Find-Route 'https://a.example/' @{ ERGOPTI_PROXY_OVERRIDE = $Wrong }) 'refused dotnet invalid_configuration verified' $Wrong }
	Assert-Equal (Find-Route 'https://a.example/' @{ ERGOPTI_PROXY_OVERRIDE = '' }) 'system_direct direct  none'
	Assert-Equal @([Net1]::Asked) @('settings 65536', 'settings 65536')
}

Test-Case 'the environment is read in its order, for its scheme, less its bypass' {
	$Relay = { param($Name) "environment proxy http://${Name}:1/ current_user_proxy_only" }
	Assert-Equal (Find-Route 'https://a.example/' @('https_proxy=one:1', 'HTTPS_PROXY=two:1', 'all_proxy=three:1', 'ALL_PROXY=four:1')) (& $Relay 'one')
	Assert-Equal (Find-Route 'https://a.example/' @('https_proxy=', 'HTTPS_PROXY=two:1', 'all_proxy=three:1')) (& $Relay 'two')
	Assert-Equal (Find-Route 'https://a.example/' @{ http_proxy = 'one:1'; ALL_PROXY = 'four:1' }) (& $Relay 'four')
	Assert-Equal (Find-Route 'http://a.example/' @{ http_proxy = 'one:1'; https_proxy = 'two:1' }) (& $Relay 'one')
	Assert-Equal (Find-Route 'https://a.example/' @{ https_proxy = 'one:1'; no_proxy = 'a.example' }) 'environment_bypass direct  none'
	Assert-Equal (Find-Route 'https://a.example/' @{ https_proxy = 'one:1'; NO_PROXY = 'a.example' }) 'environment_bypass direct  none'
	Assert-Equal (Find-Route 'https://a.example/' @('https_proxy=one:1', 'no_proxy=b.example', 'NO_PROXY=a.example')) (& $Relay 'one') 'the first bypass that is written'
	Assert-Equal (Find-Route 'https://a.example/' @('https_proxy=one:1', 'no_proxy=', 'NO_PROXY=a.example')) 'environment_bypass direct  none' 'a list that is empty is none'
	Assert-Equal (Find-Route 'https://mutated/' @{ https_proxy = 'one:1' }) (& $Relay 'one')
	Assert-Equal @([Net1]::Asked) @() 'Windows is not asked'
	Assert-Equal (Find-Route 'https://a.example/' @{ https_proxy = 7 }) 'refused dotnet invalid_configuration unknown'
	foreach ($Table in @{ https_proxy = 'socks5://a:1' }, @{ https_proxy = 'a:1'; no_proxy = 7 }, @{ https_proxy = 'a:1'; no_proxy = 0 }, @{ https_proxy = 'a:1'; no_proxy = '*.x' }) { Assert-Equal (Find-Route 'https://a.example/' $Table) 'refused wininet invalid_configuration unknown' }
	$env:https_proxy = 'mine:1'
	try { $Answer = Resolve-ErgoptiNativeNetworkRoutes 'https://a.example/' 60000 { throw 'never' } $null $PolicyFile $DefaultsFile } finally { $env:https_proxy = $null }
	Assert-Equal $Answer.Routes[0].Endpoint 'http://mine:1/' 'that of the process, when no other is given'
}

Test-Case 'the settings of Windows are followed while they stay the same' {
	Assert-Equal (Find-Route) 'system_direct direct  none'
	Assert-Equal (Find-Route -Settings (New-Settings @{ Absent = $true })) 'system_config_absent_direct direct  none'
	Assert-Equal (Find-Route -Settings (New-Settings @{ Proxy = 'p:1' })) 'system_proxy proxy http://p:1/ current_user_proxy_only'
	Assert-Equal (Find-Route -Settings (New-Settings @{ Proxy = 'p:1'; Bypass = 'a.example' })) 'system_bypass direct  none'
	Assert-Equal (Find-Route -Settings (New-Settings @{ Proxy = 'socks=p:1' })) 'refused wininet invalid_configuration unknown'
	foreach ($Name in 'Absent', 'AutoDetect') { Assert-Equal (Find-Route -Settings (New-Settings @{ $Name = 1 })) 'refused wininet invalid_configuration unknown' $Name }
	foreach ($Name in 'PacUrl', 'Proxy', 'Bypass') { Assert-Equal (Find-Route -Settings (New-Settings @{ $Name = $null })) 'refused wininet invalid_configuration unknown' $Name }
	$World.Turn = 0
	Assert-Equal (Find-Route -Settings { $World.Turn++; New-Settings @{ Proxy = $(if ($World.Turn -eq 1) { 'old:1' } else { 'new:1' }) } }) 'system_proxy proxy http://new:1/ current_user_proxy_only' 'settings that changed are read again'
	Assert-Equal $World.Turn 4
	$World.Turn = 0
	Assert-Equal (Find-Route -Settings { $World.Turn++; New-Settings @{ Ok = $World.Turn -eq 1 } }) 'refused wininet invalid_configuration unknown' 'settings that cannot be read a second time'
	Assert-Equal (Find-Route -Settings (New-Settings @{ Ok = 1 })) 'refused wininet invalid_configuration unknown'
	[Net1]::Settings = { param($Bytes) New-Settings @{ Proxy = "own${Bytes}:1" } }
	Assert-Equal (Resolve-ErgoptiNativeNetworkRoutes 'https://a.example/' 60000 $null { } $PolicyFile $DefaultsFile).Routes[0].Endpoint 'http://own65536:1/' 'the reader of Windows, when no other is given'
}

Test-Case 'settings that cannot be read are told with their number' {
	Assert-Equal (Find-Route -Settings (New-Settings @{ Ok = $false; NativeError = 5; FailureOrigin = 'native' })) 'refused wininet unavailable verified win32 5'
	Assert-Equal (Find-Route -Settings (New-Settings @{ Ok = $false; NativeError = 5; FailureOrigin = 'other' })) 'refused wininet unavailable unknown'
	Assert-Equal (Find-Route -Settings { $null }) 'refused wininet unavailable unknown'
}

$Pac = New-Settings @{ PacUrl = 'http://pac.example/proxy.pac' }
$Wpad = New-Settings @{ AutoDetect = $true }

Test-Case 'a PAC is asked with the whole address, inside its limits' {
	[Net1]::Clear(); [Net1]::Pac.Proxy = 'PROXY p:1; DIRECT'
	Assert-Equal (Find-Route 'https://a.example/x?y' -Settings $Pac) 'native_proxy proxy http://p:1/ current_user_proxy_only; native_direct direct  none'
	$Asked = @([Net1]::Asked)
	$Wait = (Get-Content $DefaultsFile -Raw | ConvertFrom-Json).release_sources.proxy_resolve_timeout_sec * 1000
	Assert-Equal @($Asked[0], ($Asked[1] -replace ' \d+ 250 ', ' <deadline> 250 '), $Asked.Count) @('settings 65536', "ergopti_network_pac.exe $('a' * 64) https://a.example/x?y a.example http://pac.example/proxy.pac <deadline> 250 1048576 65536 67108864 128 50", 3)
	Assert-Equal ([long]($Asked[1] -split ' ')[5]) ([long](100000 + $Wait)) 'the time a lookup may take'
	[void](Find-Route 'https://[::2]/' -Settings $Pac -Budget 1700)
	$Asked = [Net1]::Asked[1] -split ' '
	Assert-Equal @($Asked[3], ([long]$Asked[5] -gt 101500 -and [long]$Asked[5] -le 101700)) @('::2', $true) 'the time that is left, when it is shorter'
	Assert-Equal (Find-Route -Settings $Wpad) 'native_proxy proxy http://p:1/ current_user_proxy_only; native_direct direct  none'
	Assert-Equal @([Net1]::Asked | ForEach-Object { $_ -replace ' \d+ 250', ' <deadline> 250' })[1] 'discover 65536 <deadline> 250'
	Assert-Equal ([Net1]::Asked[2] -match ' http://wpad\.example/wpad\.dat ') $true 'the PAC that was found'
	Assert-Equal (Find-Route -Settings (New-Settings @{ PacUrl = 'ftp://x/' })) 'refused wininet invalid_configuration unknown'
	Assert-Equal (Find-Route -Settings (New-Settings @{ PacUrl = 'ftp://x/' }) -Budget 1400) 'refused wininet invalid_configuration unknown' 'a wrong address is told, however little time is left'
}

Test-Case 'a PAC that cannot be used leaves the direct route, and says at which step' {
	foreach ($Pair in @(@{ Ok = $false; FailureOrigin = 'pac_download' }, 'native_pac_download'), @(@{ Ok = $false; FailureOrigin = 'application_budget' }, 'native_proxy_budget'), @(@{ Kind = 'other' }, 'native_pac_evaluation')) {
		[Net1]::Clear(); foreach ($Key in $Pair[0].Keys) { [Net1]::Pac.$Key = $Pair[0][$Key] }
		Assert-Equal @((Find-Route -Settings $Pac), $World.Answer.PacFallbackStage) @('pac_unavailable_direct direct  none', $Pair[1])
	}
	[Net1]::Clear(); [Net1]::Wpad.Ok = $false; [Net1]::Wpad.Backend = 'winhttp'
	Assert-Equal @((Find-Route -Settings $Wpad), $World.Answer.PacFallbackStage) @('pac_unavailable_direct direct  none', 'native_wpad_discovery')
	[Net1]::Clear()
	Assert-Equal @((Find-Route -Settings $Pac -Budget 1400), $World.Answer.PacFallbackStage, @([Net1]::Asked).Count) @('pac_unavailable_direct direct  none', 'native_proxy_budget', 1) 'too little time to ask'
	Write-Fixture "$($World.Folder)/strict.json" ([System.IO.File]::ReadAllText($PolicyFile).Replace('"route": "direct",
		"stages"', '"route": "none",
		"stages"'))
	$Strict = "$($World.Folder)/strict.json"
	Assert-Equal (Find-Route -Settings $Pac -Budget 1400 -Policy $Strict) 'refused winhttp unavailable unknown'
	foreach ($Case in @($Pac, 'pac_failed'), @($Wpad, 'wpad_failed')) {
		[Net1]::Clear(); [Net1]::Pac.Ok = $false; [Net1]::Pac.NativeError = 7; [Net1]::Pac.FailureOrigin = 'native'; [Net1]::Pac.NativeErrorDomain = 'winsock'; [Net1]::Pac.Backend = 'native_socket'
		Assert-Equal (Find-Route -Settings $Case[0] -Policy $Strict) "refused native_socket $($Case[1]) verified winsock 7"
		[Net1]::Pac.NativeErrorDomain = 'else'
		Assert-Equal (Find-Route -Settings $Case[0] -Policy $Strict) "refused native_socket $($Case[1]) verified win32 7"
	}
}

Test-Case 'a lookup that still holds something is never followed, direct or not' {
	foreach ($Case in @($Pac, 'pac_failed'), @($Wpad, 'wpad_failed')) {
		[Net1]::Clear(); [Net1]::Pac.OwnersRetired = $false; [Net1]::Pac.NativeError = 7; [Net1]::Pac.FailureOrigin = 'native'; [Net1]::Pac.NativeErrorDomain = 'posix'
		Assert-Equal @((Find-Route -Settings $Case[0]), $World.Answer.CleanupDebt) @("refused native_socket $($Case[1]) verified posix 7", $true)
		[Net1]::Pac.NativeErrorDomain = ''; [Net1]::Pac.FailureOrigin = 'x'
		Assert-Equal (Find-Route -Settings $Case[0]) "refused native_socket $($Case[1]) unknown"
	}
	[Net1]::Clear(); [Net1]::Wpad.OwnersRetired = $false
	Assert-Equal @((Find-Route -Settings $Wpad), $World.Answer.CleanupDebt, @([Net1]::Asked).Count) @('refused native_socket wpad_failed unknown', $true, 2)
}

Test-Case 'a network without WPAD falls back on the written proxy' {
	$Settings = New-Settings @{ AutoDetect = $true; Proxy = 'p:1' }
	[Net1]::Clear(); [Net1]::Wpad.Ok = $false; [Net1]::Wpad.Kind = 'no_auto_proxy'; [Net1]::Wpad.NativeError = 12180
	Assert-Equal (Find-Route -Settings $Settings) 'wpad_absent_proxy proxy http://p:1/ current_user_proxy_only'
	[Net1]::Wpad.NativeError = 12181
	Assert-Equal (Find-Route -Settings $Settings) 'pac_unavailable_direct direct  none'
	[Net1]::Clear(); [Net1]::Pac.Ok = $false; [Net1]::Pac.Kind = 'no_auto_proxy'; [Net1]::Pac.NativeError = 12180
	Assert-Equal (Find-Route -Settings (New-Settings @{ PacUrl = 'http://pac.example/'; AutoDetect = $true; Proxy = 'p:1' })) 'pac_unavailable_direct direct  none' 'a PAC that is written is no missing WPAD'
}

Test-Case 'the PAC program must be the one that was built' {
	[Net1]::Clear()
	try {
		foreach ($Text in $Good.Replace('"schema_version":1', '"schema_version":2'), $Good.Replace('a' * 64, 'a' * 63), $Good.Replace('b' * 64, 'B' * 64), 'not json', $Good.PadRight(65537)) {
			$World.Text = $Text
			Assert-Equal @((Find-Route -Settings $Pac), @([Net1]::Asked).Count) @('refused wininet invalid_configuration unknown', 1)
		}
		$World.Text = $Good.PadRight(65536)
		Assert-Equal (Find-Route -Settings $Pac) 'native_direct direct  none'
		$World.Text = $Good.Replace('{', '{"note":"~",')
		foreach ($Bytes in @([byte]0xff), [byte[]](0xc3, 0xa9)) {
			$World.Raw = [byte[]]@(foreach ($Byte in [System.Text.Encoding]::ASCII.GetBytes($World.Text)) { if ($Byte -eq 126) { $Bytes } else { $Byte } })
			Assert-Equal (Find-Route -Settings $Pac) $(if ($Bytes.Count -eq 1) { 'refused wininet invalid_configuration unknown' } else { 'native_direct direct  none' }) 'letters that are not UTF-8'
		}
		$World.Raw = [byte[]](@(0xef, 0xbb, 0xbf) + [System.Text.Encoding]::ASCII.GetBytes($Good))
		Assert-Equal (Find-Route -Settings $Pac) 'refused wininet invalid_configuration unknown' 'nor a file with a mark the build never writes'
	} finally { $World.Text = $null; $World.Raw = $null }
}

Test-Case 'what names the PAC program is held while it runs, then let go' {
	[Net1]::Clear()
	$Taken = { try { [System.IO.File]::Open($World.Manifest, 'Open', 'ReadWrite', 'None').Dispose(); 'free' } catch { 'held' } }
	[Net1]::During = [Action] { $World.Then = & $Taken }
	Assert-Equal @((Find-Route -Settings $Pac), $World.Then, (& $Taken)) @('native_direct direct  none', 'held', 'free')
	[Net1]::Clear()
}

Test-Case 'the rules of a PAC are those the program was made for' {
	[Net1]::Clear(); Write-Fixture $World.Manifest $Good
	$Ask = { param($Given) Resolve-ErgoptiFullUrlPac 'https://a.example/' 'http://pac.example/' $false 5 $Given }
	Assert-Equal (& $Ask $Rules).Kind 'pac_routes'
	$Source = 'source_acquisition'
	foreach ($Change in { $args[0].native_pac.$Source.route = 'proxy' }, { $args[0].native_pac.$Source.route = 1 }, { $args[0].native_pac.$Source.credentials = 'x' }, { $args[0].native_pac.$Source.credential_scope = 'x' }, { $args[0].native_pac.$Source.allowed_schemes = @('http') }, { $args[0].native_pac.$Source.allowed_schemes = @('https', 'http') }, { $args[0].native_pac.$Source.allowed_schemes = 'http,https' },
		{ $args[0].native_pac.$Source.encodings = @('utf-8') }, { $args[0].native_pac.$Source.encodings = @('utf-8', 'utf-8-bom', 'utf-16be-bom', 'utf-16le-bom') }, { $args[0].native_pac.$Source.encodings = 'x' }, { $args[0].native_pac.$Source.required_status = 201 }, { $args[0].native_pac.$Source.required_status = '200' }, { $args[0].native_pac.$Source.strict_decoding = $false }, { $args[0].native_pac.$Source.strict_decoding = 1 },
		{ $args[0].native_pac.$Source.forbid_https_downgrade = $false }, { $args[0].native_pac.$Source.forbid_https_downgrade = 'true' }, { $args[0].native_pac.$Source = 'x' }, { $args[0].native_pac.$Source | Add-Member more 1 }, { $args[0].native_pac.$Source.PSObject.Properties.Remove('route') }) {
		Assert-Refused { & $Ask (New-Rules $Change) } 'Canonical PAC source acquisition was refused.'
	}
	foreach ($Name in 'max_script_bytes', 'max_heap_bytes', 'max_native_queries') { $World.Name = $Name; foreach ($Value in 0, 'x') { $World.Value = $Value; Assert-Refused { & $Ask (New-Rules { param($Copy) $Copy.native_pac.($World.Name) = $World.Value }) } 'Canonical PAC bounds were refused.' }; $World.Value = 1; [void](& $Ask (New-Rules { param($Copy) $Copy.native_pac.($World.Name) = $World.Value })) }
	Assert-Refused { Resolve-ErgoptiFullUrlPac 'https://a.example/' '' $false 5 $Rules } 'Automatic configuration authority was refused.'
	[Net1]::Asked.Clear(); [Net1]::Wpad.Ok = $false
	Assert-Equal @((Resolve-ErgoptiFullUrlPac 'https://a.example/' '' $true 5 $Rules).Ok, @([Net1]::Asked)) @($false, @('discover 65536 5 250')) 'nothing more is asked'
}

Test-Case 'a request without its limits is refused' {
	foreach ($Given in @{ Budget = 0 }, @{ Budget = -1 }) { Assert-Equal (Find-Route @Given) 'refused winhttp unavailable unknown' }
	foreach ($Given in @{ Policy = '' }, @{ Defaults = '' }, @{ Url = 'ftp://a/' }, @{ Policy = "$($World.Folder)/absent" }) { Assert-Equal (Find-Route @Given) 'refused wininet invalid_configuration unknown' (Format-Value $Given) }
	foreach ($Value in '0', '"5"', '2147484', '-1') { Write-Fixture "$($World.Folder)/d.json" ('{"release_sources":{"proxy_resolve_timeout_sec":' + $Value + '}}'); Assert-Equal (Find-Route -Defaults "$($World.Folder)/d.json") 'refused wininet invalid_configuration unknown' "a lookup of $Value" }
	Write-Fixture "$($World.Folder)/d.json" '{"release_sources":{"proxy_resolve_timeout_sec":2147483}}'
	Assert-Equal (Find-Route -Defaults "$($World.Folder)/d.json") 'system_direct direct  none'
	Write-Fixture "$($World.Folder)/d.json" '{"release_sources":{"proxy_resolve_timeout_sec":1}}'
	Assert-Equal (Find-Route -Defaults "$($World.Folder)/d.json") 'system_direct direct  none' 'one second is a time'
}

Complete-Test
