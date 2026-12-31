# tools/test/windows_scripts/test_network_route_corners.ps1

# ==============================================================================
# MODULE: The Corners of a Route
# DESCRIPTION:
# ergopti_network_routes.ps1 where a small slip would send a request the wrong way:
# a list that is read to its end, a range that ends inside a byte, a time that has
# just run out, and the hop that is loaded only when a relay needs it.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/planned_clock.ps1')
. (Join-Path $PSScriptRoot 'lib/network.ps1')
$World.Manifest = "$($World.Root)/pac.json"
Write-Fixture $World.Manifest ('{"schema_version":1,"exe_sha256":"' + ('a' * 64) + '","source_fingerprint":"' + ('b' * 64) + '"}')
function Join-Path([string]$Path, [string]$ChildPath) {
	if ($ChildPath -eq 'ergopti_network_pac.json') { return $World.Manifest }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}

<#
.SYNOPSIS
Asks for a route over « name=value » variables and the settings of Windows; gives « source kind endpoint », or the refusal.
#>
function Find-Route([string]$Url, [string[]]$Variables = @(), [hashtable]$Settings = @{}, [int]$Budget = 60000, [long[]]$Times = @(0), [hashtable]$Files = @{ PolicyPath = $PolicyFile; UpdaterDefaultsPath = $DefaultsFile }) {
	[Net1]::Clear(); [Clock]::Plan($Times)
	$World.Table = [Collections.Hashtable]::new([StringComparer]::Ordinal)
	foreach ($Pair in $Variables) { $Name, $Value = $Pair.Split('=', 2); $World.Table[$Name] = $Value }
	$World.Settings = [pscustomobject]@{ Ok = $true; Absent = $false; AutoDetect = $false; PacUrl = ''; Proxy = ''; Bypass = ''; NativeError = 0; FailureOrigin = '' }
	foreach ($Key in $Settings.Keys) { $World.Settings.$Key = $Settings[$Key] }
	$global:Error.Clear()
	$Answer = Resolve-ErgoptiNativeNetworkRoutes $Url $Budget { [Net1]::Asked.Add('settings'); $World.Settings } { param($Name) $World.Table[$Name] } @Files
	$World.Why = if ($global:Error.Count) { $global:Error[0].Exception.Message }
	if (-not $Answer.Ok) { return "refused $($Answer.Receipt.backend) $($Answer.Receipt.proxy_resolution_status)" }
	return @($Answer.Routes | ForEach-Object { "$($_.Source) $($_.Kind) $($_.Endpoint)".TrimEnd() }) -join '; '
}
$Never = 'refused winhttp unavailable'
$Broken = 'refused wininet invalid_configuration'

Test-Case 'a list of what needs no relay is read to its end' {
	$Reads = { param($Url, $List) Test-ErgoptiEnvironmentBypass $Url $List $Rules }
	foreach ($List in ',a.example', ' , a.example', '10.0.0.0/8,a.example', '10.0.0.1,a.example', '::1,a.example', '*,b.example') { Assert-Equal (& $Reads 'https://a.example/' $List) $true $List }
	Assert-Equal (& $Reads 'https://a.example./' 'a.example') $true 'a name with its last dot is the same'
	foreach ($List in '*,b*', '*,a b', '*,1') { Assert-Refused { & $Reads 'https://a.example/' $List } $(if ($List -eq '*,1') { 'Environment numeric bypass was refused.' } else { 'Environment bypass capability was refused.' }) }
}

Test-Case 'the list of Windows is read to its end, each name whole' {
	$Reads = { param($Proxy, $Bypass) (Get-ErgoptiStaticRoutes 'https://a.example/' ([pscustomobject]@{ Proxy = $Proxy; Bypass = $Bypass }) $Rules 'x').Source }
	Assert-Equal (& $Reads 'p:1' ';a.example') 'x_bypass'
	Assert-Equal (& $Reads 'p:1' 'a.ex') 'x_proxy' 'the start of a name is another name'
	Assert-Equal (& $Reads ';p:1' '') 'x_proxy'
}

Test-Case 'a range that ends inside a byte still compares the whole bytes before it' {
	foreach ($Name in '11.0.0.1', '10.1.0.1', '10.0.1.1') { Assert-Equal (Test-ErgoptiAddressRange $Name '10.0.0.0/25') $false $Name }
	Assert-Equal (Test-ErgoptiAddressRange '10.0.0.127' '10.0.0.0/25') $true
}

Test-Case 'a range is compared the same by a caller that is stricter' {
	Set-StrictMode -Version Latest
	Assert-Equal (Test-ErgoptiAddressRange '127.0.0.1' '127.0.0.0/8') $true 'as the download of Ollama does'
}

Test-Case 'an address needs a name, which a mark no one sees is not' {
	$Unseen = "http://$([char]0x200e)/"
	Assert-Refused { Get-ErgoptiDestination $Unseen } 'Private destination was refused.'
	Assert-Refused { Get-ErgoptiHttpRelay $Unseen $Rules } 'Private relay capability was refused.'
	$Suffix = New-Rules { $args[0].loopback.dns_suffixes = @('corp') }
	Assert-Equal @((Test-ErgoptiLoopback 'http://corp/' $Suffix), (Test-ErgoptiLoopback 'http://a.corp/' $Suffix)) @($false, $true) 'an ending alone is not a name before it'
}

Test-Case 'the settings of Windows are taken as they are, or refused' {
	$Good = @{ Ok = $true; Absent = $false; AutoDetect = $false; PacUrl = ''; Proxy = ''; Bypass = '' }
	Assert-Equal (Get-ErgoptiProxyConfigIdentity ([pscustomobject]$Good)) '[false,false,"","",""]'
	foreach ($Change in @{ Ok = 1 }, @{ Ok = $false }, @{ Absent = 0 }, @{ AutoDetect = 0 }, @{ PacUrl = 7 }, @{ Proxy = 7 }, @{ Bypass = 7 }) {
		$Settings = $Good.Clone(); foreach ($Key in $Change.Keys) { $Settings[$Key] = $Change[$Key] }
		Assert-Refused { Get-ErgoptiProxyConfigIdentity ([pscustomobject]$Settings) } 'Native current-user configuration was refused.'
	}
}

Test-Case 'the exceptions of the environment are the first that are written' {
	Assert-Equal (Find-Route 'https://a.example/' 'https_proxy=p:1', 'no_proxy=', 'NO_PROXY=a.example') 'environment_bypass direct'
	$World.Real = ${function:Test-ErgoptiEnvironmentBypass}
	function Test-ErgoptiEnvironmentBypass($Url, $Bypass, $Policy) { $World.Bypass = $Bypass; & $World.Real $Url $Bypass $Policy }
	Assert-Equal @((Find-Route 'https://a.example/' 'https_proxy=p:1'), $World.Bypass) @('environment proxy http://p:1/', '') 'none, when none is written'
	$Answer = Resolve-ErgoptiNativeNetworkRoutes 'https://a.example/' 60000 { } { param($Name) @{ https_proxy = 'p:1'; no_proxy = 7 }[$Name] } $PolicyFile $DefaultsFile
	Assert-Equal @($Answer.Ok, $global:Error[0].Exception.Message) @($false, 'Explicit environment bypass was refused.')
}

Test-Case 'the files of the rules are named, and the time they give is one' {
	foreach ($Files in @{}, @{ PolicyPath = $PolicyFile }, @{ UpdaterDefaultsPath = $DefaultsFile }) { Assert-Equal @((Find-Route 'https://a.example/' -Files $Files), $World.Why) @($Broken, 'Canonical private policy paths are required.') }
	$File = "$($World.Folder)/d.json"
	Write-Fixture $File '{"release_sources":{"proxy_resolve_timeout_sec":1}}'
	Assert-Equal (Find-Route 'https://a.example/' -Files @{ PolicyPath = $PolicyFile; UpdaterDefaultsPath = $File }) 'system_direct direct' 'one second'
	Write-Fixture $File '{"release_sources":{"proxy_resolve_timeout_sec":0}}'
	Assert-Equal @((Find-Route 'https://a.example/' -Files @{ PolicyPath = $PolicyFile; UpdaterDefaultsPath = $File }), $World.Why) @($Broken, 'Canonical proxy lookup budget was refused.')
}

Test-Case 'a time that has just run out is no time' {
	$Choice = 'ERGOPTI_PROXY_OVERRIDE=direct'
	Assert-Equal (Find-Route 'https://a.example/' $Choice -Budget 1) 'override direct' 'one instant is enough for what is known'
	foreach ($Budget in 0, -1) { Assert-Equal (Find-Route 'https://a.example/' $Choice -Budget $Budget) $Never "$Budget" }
	Assert-Equal (Find-Route 'https://a.example/' $Choice -Budget 5 -Times 5) $Never 'at the start'
	Assert-Equal (Find-Route 'http://127.0.0.1/' -Budget 5 -Times 4, 4) 'loopback direct'
	Assert-Equal (Find-Route 'http://127.0.0.1/' -Budget 5 -Times 4, 5) $Never 'for this machine'
	$Exported = 'https_proxy=p:1'
	Assert-Equal (Find-Route 'https://a.example/' $Exported -Budget 5 -Times 4, 4, 4) 'environment proxy http://p:1/'
	Assert-Equal (Find-Route 'https://a.example/' $Exported -Budget 5 -Times 4, 5, 4) $Never 'before the exceptions are read'
	Assert-Equal (Find-Route 'https://a.example/' $Exported -Budget 5 -Times 4, 4, 5) $Never 'after they were'
	Assert-Equal @((Find-Route 'https://a.example/' -Budget 5 -Times 4, 5), @([Net1]::Asked)) @($Never, @()) 'before Windows is asked'
	Assert-Equal (Find-Route 'https://a.example/' -Budget 5 -Times 4, 4, 4) 'system_direct direct'
	Assert-Equal (Find-Route 'https://a.example/' -Budget 5 -Times 4, 4, 5) $Never 'after its settings are read again'
}

Test-Case 'a PAC is asked while there is time for its answer' {
	$Pac = @{ PacUrl = 'http://pac.example/' }
	Assert-Equal (Find-Route 'https://a.example/' @() $Pac -Budget 1500) 'native_direct direct'
	Assert-Equal @(([Net1]::Asked[1] -split ' ')[5]) @('101500') 'all that is left, to the instant'
	Assert-Equal (Find-Route 'https://a.example/' @() $Pac -Budget 1499) 'pac_unavailable_direct direct'
	Assert-Equal (Find-Route 'https://a.example/' @() @{ PacUrl = 'ftp://x/' } -Budget 1400) $Broken 'one whose address is wrong is not passed over for want of time'
}

Test-Case 'a number of an error is told with the system it comes from' {
	$Policy = "$($World.Folder)/policy.json"
	Write-Fixture $Policy ((New-Rules { $args[0].pac_unavailable_fallback.route = 'none' }) | ConvertTo-Json -Depth 9)
	foreach ($Left in $true, $false) {
		foreach ($Pair in @('posix', 'posix'), @('winsock', 'winsock'), @('win32', 'win32'), @('', 'win32'), @('x', 'win32')) {
			[Net1]::Clear(); [Clock]::Plan(0)
			[Net1]::Pac.Ok = $false; [Net1]::Pac.OwnersRetired = $Left; [Net1]::Pac.NativeError = 7; [Net1]::Pac.FailureOrigin = 'native'; [Net1]::Pac.NativeErrorDomain = $Pair[0]
			$Said = (Resolve-ErgoptiNativeNetworkRoutes 'https://a.example/' 60000 { [pscustomobject]@{ Ok = $true; Absent = $false; AutoDetect = $false; PacUrl = 'http://pac.example/'; Proxy = ''; Bypass = '' } } { } $Policy $DefaultsFile).Receipt
			Assert-Equal @($Said.native_errno_domain, $Said.native_errno) @($Pair[1], '7') "« $($Pair[0]) », let go: $Left"
		}
	}
}

Complete-Test
