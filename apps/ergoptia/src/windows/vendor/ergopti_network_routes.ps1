# vendor/ergopti_network_routes.ps1
# Closed native routing admission for updater HttpWebRequest transport.
# Shared inventories define portable policy; WinINet formats remain native inputs.
. (Join-Path $PSScriptRoot 'ergopti_windows_proxy_config.ps1')
. (Join-Path $PSScriptRoot 'ergopti_native_proxy_ex.ps1')
. (Join-Path $PSScriptRoot 'ergopti_network_pac.ps1')

function Test-ErgoptiNetworkInt32 {
    param($Value)
    # JSON integer storage may be Int32 or Int64; never coerce other JSON kinds.
    return (($Value -is [int] -or $Value -is [long]) -and
        $Value -ge [int]::MinValue -and $Value -le [int]::MaxValue)
}

function New-ErgoptiRouteRefusal {
    param([string]$Backend = 'winhttp', [string]$Status = 'unavailable',
        [int]$NativeError = 0, [bool]$ObservedNative = $false, [ValidateSet('win32','winsock','posix')][string]$NativeErrorDomain = 'win32')
    $Receipt = @{ backend = $Backend; stage = 'proxy_resolve';
        failure_provenance = $(if ($ObservedNative) { 'verified' } else { 'unknown' });
        proxy_resolution_status = $Status }
    if ($ObservedNative -and $NativeError -ne 0) {
        $Receipt.native_errno_domain = $NativeErrorDomain
        $Receipt.native_errno = [string]$NativeError
    }
    return @{ Ok = $false; Routes = @(); Receipt = $Receipt }
}

# Closed lookup stage of a PAC or WPAD that could not be used; never route text.
function Get-ErgoptiPacFailureStage {
    param($Native)
    if ($Native.Backend -ceq 'winhttp') { return 'native_wpad_discovery' }
    if ($Native.FailureOrigin -ceq 'pac_download') { return 'native_pac_download' }
    if ($Native.FailureOrigin -ceq 'application_budget') { return 'native_proxy_budget' }
    if ($Native.Backend -ceq 'native_socket') { return 'native_pac_evaluation' }
    return 'native_proxy_lookup'
}

# proxy_policy.json pac_unavailable_fallback owns which stages go direct. A PAC
# that answered is a route decision and never reaches this: its list is followed,
# and a relay it names that then fails is not retried direct.
function New-ErgoptiPacDirectFallback {
    param($Policy, [string]$Stage)
    if ($Policy.pac_unavailable_fallback.route -cne 'direct' -or
        $Policy.pac_unavailable_fallback.stages -cnotcontains $Stage) { return $null }
    return @{ Ok = $true; MaxRoutes = $Policy.max_selections; MaxRedirects = $Policy.redirects.max_hops; PacFallbackStage = $Stage;
        Routes = @(@{ Kind = 'direct'; Endpoint = ''; Source = 'pac_unavailable_direct'; Authentication = 'none' }) }
}

function Get-ErgoptiNetworkPolicy {
    param([Parameter(Mandatory=$true)][string]$Path)
    $Policy = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not (Test-ErgoptiNetworkInt32 $Policy.schema_version) -or $Policy.schema_version -ne 1 -or -not (Test-ErgoptiNetworkInt32 $Policy.max_selections) -or
        $Policy.max_selections -lt 1 -or $Policy.max_selections -gt 4096 -or
        -not (Test-ErgoptiNetworkInt32 $Policy.max_proxy_bytes) -or $Policy.max_proxy_bytes -lt 2 -or
        $Policy.max_proxy_bytes -gt 1048576 -or $Policy.missing_native_capability -cne 'environment' -or
        -not (Test-ErgoptiNetworkInt32 $Policy.redirects.max_hops) -or $Policy.redirects.max_hops -lt 1) {
        throw 'Canonical proxy inventory was refused.'
    }
    foreach ($Inventory in @($Policy.allowed_proxy_schemes,
        $Policy.environment_precedence.http, $Policy.environment_precedence.https,
        $Policy.environment_bypass_precedence, $Policy.pac_unavailable_fallback.stages,
        $Policy.loopback.dns_hosts, $Policy.loopback.dns_suffixes,
        $Policy.loopback.ipv4_cidrs, $Policy.loopback.ipv6_addresses)) {
        if ($Inventory -isnot [array] -or $Inventory.Count -eq 0) { throw 'Invalid canonical proxy inventory.' }
        $Seen = [Collections.Generic.Dictionary[string,bool]]::new([StringComparer]::Ordinal)
        foreach ($Name in $Inventory) {
            if ($Name -isnot [string] -or $Name -eq '' -or $Seen.ContainsKey($Name)) {
                throw 'Invalid canonical proxy inventory member.'
            }
            $Seen[$Name] = $true
        }
    }
    return $Policy
}

function Get-ErgoptiDestination {
    param([string]$Url)
    [Uri]$Parsed = $null
    if ($Url -match '[\x00-\x20\x7f]' -or -not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$Parsed) -or
        $Parsed.Scheme -notin @('http', 'https') -or $Parsed.Host -eq '' -or
        $Parsed.UserInfo -ne '' -or $Parsed.Fragment -ne '') { throw 'Private destination was refused.' }
    return $Parsed
}

function Test-ErgoptiAddressRange {
    param([string]$HostName, [string]$Range)
    $Parts = $Range.Split('/')
    if ($Parts.Count -ne 2 -or $Parts[1] -notmatch '^\d+$') { throw 'Canonical address range was refused.' }
    [Net.IPAddress]$Address = $null
    [Net.IPAddress]$Base = $null
    if (-not [Net.IPAddress]::TryParse($Parts[0], [ref]$Base)) { throw 'Canonical address range was refused.' }
    $Bits = [int]$Parts[1]
    $BaseBytes = $Base.GetAddressBytes()
    if ($BaseBytes.Length -eq 4 -and $Parts[0] -cne $Base.ToString()) { throw 'Canonical numeric address range was refused.' }
    if ($Bits -lt 0 -or $Bits -gt $BaseBytes.Length * 8) { throw 'Canonical address range was refused.' }
    if (-not [Net.IPAddress]::TryParse($HostName, [ref]$Address)) { return $false }
    $AddressBytes = $Address.GetAddressBytes()
    if ($AddressBytes.Length -ne $BaseBytes.Length) { return $false }
    for ($Index = 0; $Index -lt $BaseBytes.Length; $Index++) {
        $Remain = $Bits - $Index * 8
        $Mask = if ($Remain -ge 8) { 255 } elseif ($Remain -le 0) { 0 } else { (255 -shl (8 - $Remain)) -band 255 }
        if (($BaseBytes[$Index] -band $Mask) -ne ($AddressBytes[$Index] -band $Mask)) { return $false }
    }
    return $true
}

function Test-ErgoptiLoopback {
    param([Uri]$Destination, $Policy)
    $HostName = $Destination.DnsSafeHost.Trim('[', ']').TrimEnd('.').ToLowerInvariant()
    if ($Policy.loopback.dns_hosts -contains $HostName) { return $true }
    foreach ($Suffix in $Policy.loopback.dns_suffixes) {
        if ($HostName.Length -gt $Suffix.Length -and $HostName.EndsWith($Suffix, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    foreach ($Range in $Policy.loopback.ipv4_cidrs) {
        if (Test-ErgoptiAddressRange $HostName $Range) { return $true }
    }
    [Net.IPAddress]$Address = $null
    if ([Net.IPAddress]::TryParse($HostName, [ref]$Address)) {
        foreach ($Name in $Policy.loopback.ipv6_addresses) {
            [Net.IPAddress]$Candidate = $null
            if (-not [Net.IPAddress]::TryParse($Name, [ref]$Candidate)) { throw 'Canonical loopback address was refused.' }
            if ($Address.Equals($Candidate)) { return $true }
        }
    }
    return $false
}

function Get-ErgoptiHttpRelay {
    param([string]$Value, $Policy)
    if ($Value -eq '' -or [Text.Encoding]::UTF8.GetByteCount($Value) -gt $Policy.max_proxy_bytes -or
        $Value -match '[\x00-\x20\x7f]') { throw 'Private relay was refused.' }
    if ($Value -notmatch '^[A-Za-z][A-Za-z0-9+.-]*://') { $Value = 'http://' + $Value }
    [Uri]$Proxy = $null
    if (-not [Uri]::TryCreate($Value, [UriKind]::Absolute, [ref]$Proxy) -or
        $Policy.allowed_proxy_schemes -cnotcontains $Proxy.Scheme -or
        # .NET Framework HttpWebRequest supports this admitted transport only.
        $Proxy.Scheme -cne 'http' -or $Proxy.Host -eq '' -or $Proxy.UserInfo -ne '' -or
        $Proxy.Port -lt 1 -or $Proxy.Port -gt 65535 -or $Proxy.Query -ne '' -or
        $Proxy.Fragment -ne '' -or $Proxy.AbsolutePath -ne '/') { throw 'Private relay capability was refused.' }
    return $Proxy.AbsoluteUri
}

# The owned loopback hop: what lets WinHTTP and HttpWebRequest, which reach a plain
# http relay only, use an https relay, a socks5 relay or credentials in the address.
# The client talks HTTP or CONNECT to 127.0.0.1 in this same process; the hop speaks
# the real relay's protocol, so the client's TLS to the origin stays end to end.
# 1. It lives in this process and dies with it: a worker's request, nothing else.
# 2. It answers only this process (the peer's owner is read from the TCP table): a
#    credentialed relay must not become an open door for the machine.
# 3. Credentials stay in this process's memory. No exception text, receipt or
#    argument carries them; a refusal is one closed status line.
# 4. An https relay is checked like any TLS peer, by the Windows trust store, and
#    nothing shipped can widen that: a test's self-signed relay is trusted by an
#    assembly built from a patched copy of the hop's source in the test's own
#    folder, never by a shipped input.
# 5. Its C# (windows/platform/script_native/script_assemblies/ergopti_relay_hop.cs) is built into
#    ergopti_relay_hop.dll at build time and loaded from beside this file.
$script:ErgoptiRelayHopTimeoutMs = 10000
$script:ErgoptiRelayHops = @{}

# Reads one override relay: the grammar of route_plan.lua. Returns $null for
# anything else; never an exception, whose text could quote a credential.
function Get-ErgoptiRelayParts {
    param([string]$Relay)
    if ($Relay -cnotmatch '^(https?|socks5h?)://(?:([^@/\s]+)@)?(\[[0-9A-Fa-f:]+\]|[A-Za-z0-9._\-]+):([0-9]{1,5})\z') { return $null }
    $Parts = @{ Scheme = $Matches[1]; Host = $Matches[3].Trim('[', ']'); Port = [int]$Matches[4]; User = $null; Password = '' }
    $UserInfo = $Matches[2]
    if ($Parts.Port -lt 1 -or $Parts.Port -gt 65535) { return $null }
    if ($null -ne $UserInfo) {
        $Colon = $UserInfo.IndexOf(':')
        $Name = if ($Colon -lt 0) { $UserInfo } else { $UserInfo.Substring(0, $Colon) }
        $Parts.User = [Uri]::UnescapeDataString($Name)
        if ($Colon -ge 0) { $Parts.Password = [Uri]::UnescapeDataString($UserInfo.Substring($Colon + 1)) }
    }
    return $Parts
}

# The address the clients of this process use for one relay: the relay itself when
# they can reach it, else the loopback hop, started once. Returns the normalized
# relay URI, or throws a text that quotes nothing.
function Resolve-ErgoptiRelayEndpoint {
    param([string]$Relay, $Policy)
    $Parts = Get-ErgoptiRelayParts $Relay
    if ($null -eq $Parts) { throw 'The relay was refused.' }
    if ($Parts.Scheme -ceq 'http' -and $null -eq $Parts.User) { return (Get-ErgoptiHttpRelay $Relay $Policy) }
    if (-not $script:ErgoptiRelayHops.ContainsKey($Relay)) {
        if (-not ('ErgoptiRelayHop' -as [type])) { [void][Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'ergopti_relay_hop.dll')) }
        $Hop = [ErgoptiRelayHop]::new($Parts.Scheme, $Parts.Host, $Parts.Port, $Parts.User, $Parts.Password,
            $script:ErgoptiRelayHopTimeoutMs)
        $Hop.Start()
        $script:ErgoptiRelayHops[$Relay] = $Hop
    }
    return ('http://127.0.0.1:' + $script:ErgoptiRelayHops[$Relay].Port + '/')
}

function Test-ErgoptiEnvironmentBypass {
    param([Uri]$Destination, [string]$Bypass, $Policy)
    if ([Text.Encoding]::UTF8.GetByteCount($Bypass) -gt $Policy.max_proxy_bytes) { throw 'Environment bypass bound was refused.' }
    # The list is curl's: an entry curl cannot use names nothing, and the address
    # takes the relay. Refusing it instead made one odd entry stop every download.
    $HostName = $Destination.DnsSafeHost.Trim('[', ']').TrimEnd('.').ToLowerInvariant()
    [Net.IPAddress]$Target = $null
    $Numeric = [Net.IPAddress]::TryParse($HostName, [ref]$Target)
    foreach ($Part in $Bypass.Split(',')) {
        $Pattern = $Part.Trim().ToLowerInvariant()
        # Equals and not -ceq, which passes over the characters a culture ignores.
        if ($Pattern.Equals('*')) { return $true }
        if ($Pattern.Contains('/')) {
            $InRange = try { Test-ErgoptiAddressRange $HostName $Pattern } catch { $false }
            if ($InRange) { return $true }
        } elseif ($Numeric) {
            # An address is compared whole. IPAddress also reads an IPv6 address in
            # brackets and short or octal IPv4 ones, which curl does not.
            [Net.IPAddress]$Address = $null
            if (-not $Pattern.StartsWith('[') -and [Net.IPAddress]::TryParse($Pattern, [ref]$Address) -and $Target.Equals($Address) -and
                ($Address.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork -or $Pattern -ceq $Address.ToString())) { return $true }
        } else {
            $Name = $Pattern -replace '^\.|\.$', ''
            if ($HostName.Equals($Name) -or $HostName.EndsWith('.' + $Name, [StringComparison]::Ordinal)) { return $true }
        }
    }
    return $false
}

# Whether one exception of the Windows proxy settings covers an address; $null when it
# cannot be read. The driver reads the same list (core/network/adapters/
# system_proxy_exceptions.ahk) and both replay the shared cases of
# tests/corpus/network/system_proxy_exception_vectors.json. The scheme is not looked
# at: an address excluded for one is direct for both. A port and a range are applied.
function Test-ErgoptiSystemException {
    param([Uri]$Destination, [string]$Exception)
    $HostName = $Destination.DnsSafeHost.ToLowerInvariant()
    if ($Exception -ceq '<local>') { return -not $HostName.Contains('.') }
    $Exception = $Exception -creplace '^[a-z]+://|/\z', ''
    if ($Exception.Contains('/')) {
        if ($Exception -cnotmatch '^(?:[0-9.]+|[0-9a-f:]+)/\d{1,3}\z') { return $null }
        try { return Test-ErgoptiAddressRange $HostName $Exception } catch { return $null }
    }
    if ($Exception -cmatch '^([a-z0-9.*_-]+)(?::(\d{1,5}|\*))?\z') {
        $Port = $Matches[2]
        $Covers = $HostName -cmatch ('^' + $Matches[1].Replace('.', '\.').Replace('*', '.*') + '\z')
    } elseif ($Exception -cmatch '^\[([0-9a-f:]+)\](?::(\d{1,5}|\*))?\z' -or $Exception -cmatch '^([0-9a-f:]+)\z') {
        $Port = $Matches[2]
        [Net.IPAddress]$Address = $null
        if (-not [Net.IPAddress]::TryParse($Matches[1], [ref]$Address)) { return $null }
        [Net.IPAddress]$Target = $null
        $Covers = [Net.IPAddress]::TryParse($HostName, [ref]$Target) -and $Target.Equals($Address)
    } else { return $null }
    return $Covers -and ($null -eq $Port -or $Port -ceq '*' -or [int]$Port -eq $Destination.Port)
}

# The one route the settings of Windows give. An exception that cannot be read is left
# out and counted in ExceptionsLeftOut: refusing it stopped every download over a list
# that says nothing of their addresses.
function Get-ErgoptiStaticRoutes {
    param([Uri]$Destination, $Config, $Policy, [string]$Source)
    $Bypassed = $false
    $LeftOut = @{}
    foreach ($Part in ($Config.Bypass -split '[;, ]+')) {
        $Exception = $Part.Trim().ToLowerInvariant()
        if ($Exception -eq '') { continue }
        $Covers = Test-ErgoptiSystemException $Destination $Exception
        if ($null -eq $Covers) { $LeftOut.ExceptionsLeftOut += 1 } elseif ($Covers) { $Bypassed = $true }
    }
    if ($Config.Proxy -eq '' -or $Bypassed) {
        return ,@(@{ Kind = 'direct'; Endpoint = ''; Authentication = 'none'; Source = $Source + $(if ($Bypassed) { '_bypass' } else { '_direct' }) } + $LeftOut)
    }
    $Specific = @()
    $Generic = @()
    $SeenSchemes = @{}
    foreach ($Part in ($Config.Proxy -split '[; ]+')) {
        if ($Part -eq '') { continue }
        $Endpoint = $Part
        $Name = ''
        if ($Part -match '^([A-Za-z]+)=(.+)$') {
            $Name = $Matches[1].ToLowerInvariant()
            $Endpoint = $Matches[2]
            if ($Name -notin @('http', 'https') -or $SeenSchemes.ContainsKey($Name)) { throw 'WinINet scheme map was refused.' }
            $SeenSchemes[$Name] = $true
        }
        $Relay = Get-ErgoptiHttpRelay $Endpoint $Policy
        if ($Name -eq $Destination.Scheme) { $Specific += $Relay }
        elseif ($Name -eq '') { $Generic += $Relay }
    }
    $Chosen = @(if ($Specific.Count -gt 0) { $Specific } else { $Generic })
    # WinHTTP leaves an unmapped protocol direct; every declared endpoint has
    # already been admitted above, so malformed maps cannot take this branch.
    if ($Chosen.Count -eq 0 -and $SeenSchemes.Count -gt 0) {
        return ,@(@{ Kind = 'direct'; Endpoint = ''; Authentication = 'none'; Source = $Source + '_direct' } + $LeftOut)
    }
    if ($Chosen.Count -ne 1) { throw 'WinINet static route capability was refused.' }
    return ,@(@{ Kind = 'proxy'; Endpoint = [string]$Chosen[0]; Source = $Source + '_proxy'; Authentication = 'current_user_proxy_only' } + $LeftOut)
}

function Get-ErgoptiProxyConfigIdentity {
    param($Config)
    if ($Config.Ok -isnot [bool] -or -not $Config.Ok -or $Config.Absent -isnot [bool] -or $Config.AutoDetect -isnot [bool] -or
        $Config.PacUrl -isnot [string] -or $Config.Proxy -isnot [string] -or $Config.Bypass -isnot [string]) {
        throw 'Native current-user configuration was refused.'
    }
    return (@($Config.Absent, $Config.AutoDetect, $Config.PacUrl, $Config.Proxy, $Config.Bypass) | ConvertTo-Json -Compress)
}

function Resolve-ErgoptiNativeNetworkRoutes {
    param([string]$DestinationUrl, [int]$BudgetMs, [scriptblock]$ReadConfig = $null,
        [scriptblock]$ReadEnvironment = $null,
        [string]$PolicyPath = '', [string]$UpdaterDefaultsPath = '')
    $Clock = [Diagnostics.Stopwatch]::StartNew()
    try {
        if ($PolicyPath -eq '' -or $UpdaterDefaultsPath -eq '') { throw 'Canonical private policy paths are required.' }
        $Policy = Get-ErgoptiNetworkPolicy $PolicyPath
        $Defaults = Get-Content -LiteralPath $UpdaterDefaultsPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $LookupBudget = $Defaults.release_sources.proxy_resolve_timeout_sec
        if (-not (Test-ErgoptiNetworkInt32 $LookupBudget) -or $LookupBudget -le 0 -or $LookupBudget -gt [int]::MaxValue / 1000) {
            throw 'Canonical proxy lookup budget was refused.'
        }
        $LookupBudget *= 1000
        $Destination = Get-ErgoptiDestination $DestinationUrl
        if ($Clock.ElapsedMilliseconds -ge $BudgetMs) { return New-ErgoptiRouteRefusal }
        if (Test-ErgoptiLoopback $Destination $Policy) {
            if ($Clock.ElapsedMilliseconds -ge $BudgetMs) { return New-ErgoptiRouteRefusal }
            return @{ Ok = $true; MaxRoutes = $Policy.max_selections; MaxRedirects = $Policy.redirects.max_hops; Routes = @(@{ Kind = 'direct'; Endpoint = ''; Source = 'loopback'; Authentication = 'none' }) }
        }
        if ($null -eq $ReadEnvironment) { $ReadEnvironment = { param($Name) [Environment]::GetEnvironmentVariable($Name, 'Process') } }
        # The user's proxy override: the driver sets it on this worker's own environment
        # (core/network/adapters/proxy_override.ahk). It wins over an exported relay and the PAC or
        # WPAD lookup never runs.
        $Override = & $ReadEnvironment 'ERGOPTI_PROXY_OVERRIDE'
        if ($Override -is [string] -and $Override -ne '') {
            if ($Override -ceq 'direct') {
                return @{ Ok = $true; MaxRoutes = $Policy.max_selections; MaxRedirects = $Policy.redirects.max_hops; Routes = @(@{ Kind = 'direct'; Endpoint = ''; Source = 'override'; Authentication = 'none' }) }
            }
            # Anything but a relay, the refused token included, refuses the download
            # and is never read as automatic. Relay names the real relay for a client
            # that reads it from its environment (the daemon); Endpoint is what this
            # process's own WinHTTP and HttpWebRequest clients can reach.
            if ($null -eq (Get-ErgoptiRelayParts $Override)) { return New-ErgoptiRouteRefusal 'dotnet' 'invalid_configuration' 0 $true }
            return @{ Ok = $true; MaxRoutes = $Policy.max_selections; MaxRedirects = $Policy.redirects.max_hops; Routes = @(@{ Kind = 'proxy';
                Endpoint = (Resolve-ErgoptiRelayEndpoint $Override $Policy); Relay = $Override; Source = 'override'; Authentication = 'current_user_proxy_only' }) }
        }
        foreach ($Name in $Policy.environment_precedence.($Destination.Scheme)) {
            $Value = & $ReadEnvironment $Name
            if ($null -ne $Value -and $Value -isnot [string]) { return New-ErgoptiRouteRefusal 'dotnet' 'invalid_configuration' }
            if ($Value -ne '' -and $null -ne $Value) {
                $Endpoint = Get-ErgoptiHttpRelay $Value $Policy
                $Bypass = ''
                foreach ($BypassName in $Policy.environment_bypass_precedence) {
                    $Candidate = & $ReadEnvironment $BypassName
                    if ($null -ne $Candidate -and $Candidate -isnot [string]) { throw 'Explicit environment bypass was refused.' }
                    if ($null -ne $Candidate -and $Candidate -ne '') { $Bypass = $Candidate; break }
                }
                if ($Clock.ElapsedMilliseconds -ge $BudgetMs) { return New-ErgoptiRouteRefusal }
                $EnvironmentBypassed = Test-ErgoptiEnvironmentBypass $Destination $Bypass $Policy
                if ($Clock.ElapsedMilliseconds -ge $BudgetMs) { return New-ErgoptiRouteRefusal }
                if ($EnvironmentBypassed) {
                    return @{ Ok = $true; MaxRoutes = $Policy.max_selections; MaxRedirects = $Policy.redirects.max_hops; Routes = @(@{ Kind = 'direct'; Endpoint = ''; Source = 'environment_bypass'; Authentication = 'none' }) }
                }
                return @{ Ok = $true; MaxRoutes = $Policy.max_selections; MaxRedirects = $Policy.redirects.max_hops; Routes = @(@{ Kind = 'proxy'; Endpoint = $Endpoint;
                    Source = 'environment'; Authentication = 'current_user_proxy_only' }) }
            }
        }
        if ($null -eq $ReadConfig) { $ReadConfig = { param($MaxBytes) [ErgoptiWindowsProxyConfig]::Read($MaxBytes) } }
        while ($Clock.ElapsedMilliseconds -lt $BudgetMs) {
            $Config = & $ReadConfig $Policy.max_proxy_bytes
            if ($null -eq $Config -or $Config.Ok -ne $true) {
                return New-ErgoptiRouteRefusal 'wininet' 'unavailable' $Config.NativeError ($Config.FailureOrigin -ceq 'native')
            }
            $Identity = Get-ErgoptiProxyConfigIdentity $Config
            if ($Config.PacUrl -eq '' -and -not $Config.AutoDetect) {
                $StaticSource = if ($Config.Absent) { 'system_config_absent' } else { 'system' }
                $Routes = Get-ErgoptiStaticRoutes $Destination $Config $Policy $StaticSource
            } else {
                if ($Config.PacUrl -ne '') { $null = Get-ErgoptiDestination $Config.PacUrl }
                $Remaining = [int][Math]::Min($LookupBudget, $BudgetMs - $Clock.ElapsedMilliseconds)
                if ($Remaining -lt 1500) {
                    $Fallback = New-ErgoptiPacDirectFallback $Policy 'native_proxy_budget'
                    return $(if ($null -ne $Fallback) { $Fallback } else { New-ErgoptiRouteRefusal })
                }
                $Native = Resolve-ErgoptiFullUrlPac -DestinationUrl $DestinationUrl -PacUrl $Config.PacUrl -AutoDetect $Config.AutoDetect `
                    -Deadline ([ErgoptiNetworkPac]::CurrentTick() + $Remaining) -Policy $Policy
                if (-not $Native.OwnersRetired) {
                    $Status = if ($Config.PacUrl -ne '') { 'pac_failed' } else { 'wpad_failed' }
                    $Refusal = New-ErgoptiRouteRefusal $Native.Backend $Status $Native.NativeError ($Native.FailureOrigin -ceq 'native') $(if($Native.NativeErrorDomain -cin @('winsock','posix')){$Native.NativeErrorDomain}else{'win32'})
                    $Refusal.CleanupDebt = $true
                    return $Refusal
                }
                if ($Native.Kind -ceq 'no_auto_proxy' -and $Native.NativeError -eq 12180 -and
                    $Config.PacUrl -eq '' -and $Config.AutoDetect) {
                    $Routes = Get-ErgoptiStaticRoutes $Destination $Config $Policy 'wpad_absent'
                } elseif (-not $Native.Ok -or $Native.Kind -cne 'pac_routes') {
                    $Fallback = New-ErgoptiPacDirectFallback $Policy (Get-ErgoptiPacFailureStage $Native)
                    if ($null -ne $Fallback) { return $Fallback }
                    $Status = if ($Config.PacUrl -ne '') { 'pac_failed' } else { 'wpad_failed' }
                    return New-ErgoptiRouteRefusal $Native.Backend $Status $Native.NativeError ($Native.FailureOrigin -ceq 'native') $(if($Native.NativeErrorDomain -cin @('winsock','posix')){$Native.NativeErrorDomain}else{'win32'})
                } else {
                    $Routes = ConvertFrom-ErgoptiPacRoutes $Native.Proxy $Policy
                }
            }
            $Current = & $ReadConfig $Policy.max_proxy_bytes
            if ((Get-ErgoptiProxyConfigIdentity $Current) -cne $Identity) { continue }
            if ($Clock.ElapsedMilliseconds -ge $BudgetMs) { return New-ErgoptiRouteRefusal }
            return @{ Ok = $true; MaxRoutes = $Policy.max_selections; MaxRedirects = $Policy.redirects.max_hops; Routes = @($Routes) }
        }
    } catch {
        # Raw input and managed/native exception text may contain credentials.
        return New-ErgoptiRouteRefusal 'wininet' 'invalid_configuration'
    }
    return New-ErgoptiRouteRefusal
}
