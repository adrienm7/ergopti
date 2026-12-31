# vendor/ergopti_updater_download.ps1
# Download mechanics for the private tree-owned updater staging process.
# Route policy is supplied by the canonical network owner, once per exact URL.
# Defines only a native clock and functions; no input, request or file operation
# happens on load. It never publishes raw exceptions.
if (-not ('ErgoptiUpdaterMonotonicClock' -as [type])) {
    # Built at build time from windows/platform/script_native/script_assemblies (never compiled here).
    [void][Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'ergopti_updater_clock.dll'))
}

function Get-ErgoptiUpdaterNativeException {
    param([Exception]$Exception)
    while ($Exception -is [System.Management.Automation.MethodInvocationException] -and
        $null -ne $Exception.InnerException) {
        $Exception = $Exception.InnerException
    }
    return $Exception
}

function Get-ErgoptiUpdaterFailureReceipt {
    param([Exception]$Exception, [hashtable]$State)
    if ($State.Receipt -is [hashtable] -and $State.Receipt.Count -ne 0) {
        return $State.Receipt
    }
    $Native = Get-ErgoptiUpdaterNativeException $Exception
    $Stage = if ($State.Stage -in @('proxy_resolve', 'http', 'tls',
        'file_read', 'file_write', 'file_create', 'file_remove')) { $State.Stage } else { 'connect' }
    $Receipt = @{ backend = 'dotnet'; stage = $Stage; failure_provenance = 'unknown' }
    if ($State.Stage -in @('file_read', 'file_write', 'file_create', 'file_remove')) {
        if ($Native -is [ComponentModel.Win32Exception] -and $Native.NativeErrorCode -gt 0) {
            $Receipt.failure_provenance = 'verified'
            $Receipt.native_errno_domain = 'win32'
            $Receipt.native_errno = [string]$Native.NativeErrorCode
            return $Receipt
        }
        if ($Native -is [System.IO.IOException] -or
            $Native -is [UnauthorizedAccessException]) {
            # HRESULT_FROM_WIN32, not every managed IOException's low word.
            $Bits = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$Native.HResult), 0)
            if (($Bits -band 4294901760) -eq 2147942400) {
                $Receipt.failure_provenance = 'verified'
                $Receipt.native_errno_domain = 'win32'
                $Receipt.native_errno = [string]($Bits -band 65535)
            }
        }
        return $Receipt
    }
    if ($Native -is [System.Net.WebException]) {
        # Preserve the documented typed status without inventing an OS errno.
        if ([Enum]::IsDefined([System.Net.WebExceptionStatus], $Native.Status)) {
            $Receipt.dotnet_web_status = [string]$Native.Status
        }
        if ($Native.Status -eq [System.Net.WebExceptionStatus]::TrustFailure) {
            $Receipt.stage = 'tls'
            $Receipt.failure_provenance = 'verified'
            $Receipt.tls_verification = 'enforced'
            $Receipt.tls_status = 'untrusted_certificate'
        } elseif ($Native.Status -eq [System.Net.WebExceptionStatus]::SecureChannelFailure) {
            $Receipt.stage = 'tls'
            $Receipt.tls_verification = 'enforced'
        } elseif ($Native.Response -is [System.Net.HttpWebResponse]) {
            $Receipt.stage = 'http'
            $Receipt.failure_provenance = 'verified'
            $Receipt.http_status = [int]$Native.Response.StatusCode
            $Receipt.http_response_source = 'unavailable'
        }
    }
    return $Receipt
}

function Get-ErgoptiUpdaterRemainingMilliseconds {
    param([int64]$StartedTick, [int]$DeadlineMs, [hashtable]$State = $null)
    $NowTick = [ErgoptiUpdaterMonotonicClock]::GetTickCount64()
    if ($StartedTick -le 0 -or $NowTick -lt $StartedTick -or $DeadlineMs -le 0) {
        throw [ArgumentException]::new('Original updater monotonic deadline was refused.')
    }
    $Remaining = [int64]$DeadlineMs - ([int64]$NowTick - $StartedTick)
    if ($Remaining -le 0) {
        if ($null -ne $State) { $State.Reason = 'deadline' }
        throw [TimeoutException]::new('Updater download deadline expired.')
    }
    return [int][Math]::Min($Remaining, [int]::MaxValue)
}

function Add-ErgoptiUpdaterCleanupDebt {
    param([hashtable]$State, [string]$Resource, [string]$Stage, [Exception]$Exception)
    if (-not $State.ContainsKey('CleanupDebt')) { $State.CleanupDebt = @() }
    $CleanState = @{ Stage = $Stage; Receipt = @{} }
    $State.CleanupDebt += @{ resource = $Resource;
        receipt = (Get-ErgoptiUpdaterFailureReceipt $Exception $CleanState) }
}

function Close-ErgoptiUpdaterResource {
    param([IDisposable]$Resource, [string]$Name, [string]$Stage, [hashtable]$State)
    if ($null -eq $Resource) { return }
    try { $Resource.Dispose() } catch {
        # The primary error remains unchanged. The parent's private Job owner
        # must physically retire this process before publishing any retry.
        Add-ErgoptiUpdaterCleanupDebt $State $Name $Stage $_.Exception
    }
}

function Assert-ErgoptiUpdaterDestination {
    param([Uri]$Destination)
    if (-not $Destination.IsAbsoluteUri -or $Destination.Scheme -ne 'https' -or
        $Destination.UserInfo -ne '' -or $Destination.Fragment -ne '') {
        throw [ArgumentException]::new('Updater destination was refused.')
    }
}

# One redirect decision from values alone: no response, request or file is held
# here, so staged-file custody stays with the transport that owns those handles.
# Answers follow with the next absolute URL or terminal; a refused redirect throws.
function Get-ErgoptiUpdaterRedirectDecision {
    param([Uri]$Destination, [int]$Status, [string]$Location, [long]$Hop, [long]$MaximumHops)
    if ($Status -notin @(301, 302, 303, 307, 308)) { return @{ Action = 'terminal' } }
    if ($Hop -eq $MaximumHops -or [string]::IsNullOrEmpty($Location) -or
        $Location -match '[\x00-\x1f\x7f]') {
        throw [InvalidOperationException]::new('Updater redirect was refused.')
    }
    $Next = [Uri]::new($Destination, $Location)
    Assert-ErgoptiUpdaterDestination $Next
    return @{ Action = 'follow'; Next = $Next }
}

function New-ErgoptiUpdaterProxyCredentials {
    param([Parameter(Mandatory = $true)][Uri]$ProxyUri)
    # The legacy .NET path authenticates the proxy with the Negotiate package only.
    $Credentials = [System.Net.CredentialCache]::new()
    $Credentials.Add($ProxyUri, 'Negotiate', [System.Net.CredentialCache]::DefaultNetworkCredentials)
    return ,$Credentials
}

function Invoke-ErgoptiUpdaterDownload {
    param(
        [System.Net.HttpWebRequest]$InitialRequest,
        [string]$NewExe,
        [int]$TimeoutMs,
        [hashtable]$State,
        [scriptblock]$ResolveRoutes,
        [int]$DeadlineMs,
        [int64]$StartedTick
    )
    if ($null -eq $ResolveRoutes -or $TimeoutMs -le 0 -or $DeadlineMs -le 0 -or $StartedTick -le 0) {
        throw [ArgumentException]::new('Canonical updater routing owner is unavailable.')
    }
    $Destination = $InitialRequest.RequestUri
    $MaximumHops = $null
    $Response = $null
    $Input = $null
    $Output = $null
    try {
        $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
        $State.Stage = 'file_create'
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($NewExe)) | Out-Null
        $State.Stage = 'file_remove'
        [IO.File]::Delete($NewExe)
        $Hop = 0
        while ($true) {
            Assert-ErgoptiUpdaterDestination $Destination
            $State.Stage = 'proxy_resolve'
            $Remaining = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
            $Selection = & $ResolveRoutes $Destination.AbsoluteUri $Remaining
            if ($null -ne $Selection -and $Selection.CleanupDebt -is [bool] -and
                $Selection.CleanupDebt) {
                # This is native resolver retirement debt, not a filesystem or
                # HTTP receipt resource. The parent's owned Job remains the fence.
                $State.NativeCleanupDebt = $true
            }
            if ($Selection -is [hashtable] -and $Selection.ContainsKey('PacFallbackStage')) { $State.PacFallbackStage = $Selection.PacFallbackStage }
            if ($null -eq $Selection -or $Selection.Ok -isnot [bool] -or
                -not $Selection.Ok -or $Selection.Routes -isnot [array] -or
                $Selection.Routes.Count -eq 0 -or
                ($Selection.MaxRoutes -isnot [int] -and $Selection.MaxRoutes -isnot [long]) -or
                $Selection.MaxRoutes -le 0 -or $Selection.MaxRoutes -gt [int]::MaxValue -or
                $Selection.Routes.Count -gt $Selection.MaxRoutes -or
                ($Selection.MaxRedirects -isnot [int] -and $Selection.MaxRedirects -isnot [long]) -or
                $Selection.MaxRedirects -lt 0 -or $Selection.MaxRedirects -gt [int]::MaxValue) {
                # Only a canonical, validated receipt can name a resolver cause.
                if ($null -ne $Selection -and $Selection.Receipt -is [hashtable]) {
                    $State.Receipt = $Selection.Receipt
                }
                throw [InvalidOperationException]::new('Canonical updater route was refused.')
            }
            if ($null -eq $MaximumHops) { $MaximumHops = $Selection.MaxRedirects }
            elseif ($MaximumHops -ne $Selection.MaxRedirects) {
                throw [InvalidOperationException]::new('Updater route policy changed during the operation.')
            }
            # Admit the whole ordered native list before using any entry. The
            # transport cannot reinterpret SOCKS or HTTPS proxies as direct.
            foreach ($Route in $Selection.Routes) {
                if ($Route.Kind -isnot [string] -or $Route.Kind -cnotin @('direct', 'proxy') -or
                    $Route.Endpoint -isnot [string]) {
                    throw [ArgumentException]::new('Updater route descriptor was refused.')
                }
                if ($Route.Kind -eq 'direct') {
                    if ($Route.Endpoint -ne '') { throw [ArgumentException]::new('Invalid direct route.') }
                } else {
                    if ($Route.Authentication -isnot [string] -or
                        $Route.Authentication -cne 'current_user_proxy_only') {
                        throw [NotSupportedException]::new('Updater proxy authentication policy was refused.')
                    }
                    [Uri]$Endpoint = $null
                    if (-not [Uri]::TryCreate($Route.Endpoint, [UriKind]::Absolute, [ref]$Endpoint) -or
                        $Endpoint.Scheme -ne 'http' -or $Endpoint.UserInfo -ne '' -or
                        $Endpoint.AbsolutePath -ne '/' -or $Endpoint.Query -ne '' -or
                        $Endpoint.Fragment -ne '') {
                        throw [NotSupportedException]::new('Updater proxy protocol was refused.')
                    }
                }
            }
            for ($RouteIndex = 0; $RouteIndex -lt $Selection.Routes.Count; $RouteIndex++) {
                $Route = $Selection.Routes[$RouteIndex]
                $Request = if ($Hop -eq 0 -and $RouteIndex -eq 0) {
                    $InitialRequest
                } else {
                    [System.Net.HttpWebRequest]::Create($Destination)
                }
                $Request.Method = 'GET'
                # The driver names the product and its version (proxy_override.ahk).
                $Request.UserAgent = [Environment]::GetEnvironmentVariable('ERGOPTI_USER_AGENT', 'Process')
                $Request.AllowAutoRedirect = $false
                $Request.UseDefaultCredentials = $false
                $Request.Credentials = $null
                $Request.PreAuthenticate = $false
                $Request.KeepAlive = $false
                $Request.Pipelined = $false
                $Request.ConnectionGroupName = 'ErgoptiUpdater.' + [Guid]::NewGuid().ToString('N')
                $Request.Proxy = $null
                if ($Route.Kind -eq 'proxy') {
                    $ProxyUri = [Uri]$Route.Endpoint
                    $Proxy = [System.Net.WebProxy]::new($ProxyUri, $false)
                    $Credentials = New-ErgoptiUpdaterProxyCredentials $ProxyUri
                    $Proxy.Credentials = $Credentials
                    $Request.Proxy = $Proxy
                }
                $Remaining = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
                $Request.Timeout = [Math]::Min($Remaining, $TimeoutMs)
                $Request.ReadWriteTimeout = [Math]::Min($Remaining, $TimeoutMs)
                $State.Stage = 'connect'
                try {
                    $Response = $Request.GetResponse()
                    break
                } catch {
                    $Failure = $_
                    $Native = Get-ErgoptiUpdaterNativeException $Failure.Exception
                    # This GET-only retry does not claim zero previously sent
                    # bytes or CONNECT provenance under .NET's internal auth.
                    # HTTP, TLS/authentication and body failures stay terminal.
                    $RetryableGetConnection = $Native -is [System.Net.WebException] -and
                        $null -eq $Native.Response -and $Native.Status -in @(
                            [System.Net.WebExceptionStatus]::NameResolutionFailure,
                            [System.Net.WebExceptionStatus]::ProxyNameResolutionFailure,
                            [System.Net.WebExceptionStatus]::ConnectFailure)
                    $AbortFailed = $false
                    try { $Request.Abort() } catch {
                        $State.Receipt = Get-ErgoptiUpdaterFailureReceipt $Native $State
                        Add-ErgoptiUpdaterCleanupDebt $State 'request' 'connect' $_.Exception
                        $AbortFailed = $true
                    }
                    if ($AbortFailed -or -not $RetryableGetConnection -or $RouteIndex + 1 -eq $Selection.Routes.Count) {
                        if ($Native -is [System.Net.WebException] -and $null -ne $Native.Response) {
                            $State.Receipt = Get-ErgoptiUpdaterFailureReceipt $Native $State
                            Close-ErgoptiUpdaterResource $Native.Response 'response' 'http' $State
                        }
                        throw $Failure
                    }
                }
            }
            if ($null -eq $Response) { throw [InvalidOperationException]::new('No updater response.') }
            $State.Stage = 'http'
            $Status = [int]$Response.StatusCode
            $Redirect = Get-ErgoptiUpdaterRedirectDecision $Destination $Status $Response.Headers['Location'] $Hop $MaximumHops
            if ($Redirect.Action -ceq 'follow') {
                $Response.Dispose()
                $Response = $null
                $Destination = $Redirect.Next
                $Hop++
                continue
            }
            if ($Status -ne 200) {
                $State.Receipt = @{ backend = 'dotnet'; stage = 'http';
                    failure_provenance = 'verified'; http_status = $Status;
                    http_response_source = 'unavailable' }
                throw [InvalidOperationException]::new('Updater response was refused.')
            }
            break
        }
        $ExpectedSize = [int64]$Response.ContentLength
        $State.Stage = 'connect'
        $Input = $Response.GetResponseStream()
        $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
        $State.Stage = 'file_create'
        $Output = [IO.File]::Open($NewExe, [IO.FileMode]::CreateNew,
            [IO.FileAccess]::Write, [IO.FileShare]::None)
        $Bytes = New-Object byte[] 65536
        while ($true) {
            $State.Stage = 'connect'
            $Remaining = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
            $Input.ReadTimeout = [Math]::Min($Remaining, $TimeoutMs)
            $Count = $Input.Read($Bytes, 0, $Bytes.Length)
            $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
            if ($Count -eq 0) { break }
            $State.Stage = 'file_write'
            $Output.Write($Bytes, 0, $Count)
        }
        $State.Stage = 'file_write'
        $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
        $Output.Flush($true)
        $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
        $Output.Dispose()
        $Output = $null
        $State.Stage = 'connect'
        $Input.Dispose()
        $Input = $null
        $State.Stage = 'http'
        $Response.Dispose()
        $Response = $null
        $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
        return $ExpectedSize
    } catch {
        # Freeze actual failing-operation provenance before cleanup can fail.
        $State.Receipt = Get-ErgoptiUpdaterFailureReceipt $_.Exception $State
        throw
    } finally {
        # Retirement must not turn a network failure into a file-write receipt.
        Close-ErgoptiUpdaterResource $Output 'output' 'file_write' $State
        Close-ErgoptiUpdaterResource $Input 'input' 'connect' $State
        Close-ErgoptiUpdaterResource $Response 'response' 'http' $State
    }
}

# Release assets use the same WinHTTP attempt engine as the managed HTTP requests.
# The legacy .NET function remains an explicitly selected path.
# When a download that stopped half way is taken up again. The values are those of
# the shared download_retry.json, and the function is the twin of download_retry.lua:
# test-windows-download-resume.cjs compares both. This script is embedded in the staging worker, which reads no
# shared file it was not given.
$ErgoptiDownloadRetryPolicy = @{ max_failures = 5; max_attempts = 20; first_delay_ms = 2000; max_delay_ms = 30000;
    http_statuses = @(408, 429, 500, 502, 503, 504); refused_reasons = @('file', 'certificate', 'cancelled', 'integrity') }

function New-ErgoptiDownloadRetryState([int64]$Total) {
    return @{ total = $Total; attempts = 0; failures = 0; best = [int64]0; answered = $false; ranges = $true }
}

# Answers one failure: the wait and the offset of the next attempt, or $null to give
# up. $Failure holds received, answered, status, ranges and reason.
function Get-ErgoptiDownloadRetry([hashtable]$State, [hashtable]$Failure) {
    $Policy = $ErgoptiDownloadRetryPolicy
    $State.attempts++
    if ($Failure.received -gt $State.best) { $State.failures = 1; $State.best = [int64]$Failure.received } else { $State.failures++ }
    $State.answered = $State.answered -or $Failure.answered
    $State.ranges = $State.ranges -and $Failure.ranges
    if ($Failure.reason -cin $Policy.refused_reasons) { return $null }
    if ($Failure.status -ne 0) { if ($Failure.status -notin $Policy.http_statuses) { return $null } }
    elseif (-not $State.answered) { return $null }
    if ($State.failures -ge $Policy.max_failures -or $State.attempts -ge $Policy.max_attempts) { return $null }
    $Offset = if ($State.ranges -and $Failure.received -lt $State.total) { [int64]$Failure.received } else { [int64]0 }
    return @{ delay_ms = [int][Math]::Min($Policy.max_delay_ms, $Policy.first_delay_ms * [Math]::Pow(2, $State.failures - 1)); offset = $Offset }
}

# Says what one attempt of a file brought: the bytes of the file it may keep, and why
# it is not the whole file. $Held is the offset it asked for.
function Get-ErgoptiArtifactAttempt($Metrics, [int64]$Held, [int64]$Total) {
    $Answered = $Metrics.status -in @(200, 206) -and -not $Metrics.proxy_answered
    $Attempt = @{ start = $Held; delivered = [int64]0; answered = $Answered; ranges = $true; status = 0; reason = '' }
    if ($Metrics.failure -ceq 'file_write') { $Attempt.reason = 'file' }
    elseif ($Metrics.failure -ceq 'tls') { $Attempt.reason = 'certificate' }
    elseif ($Metrics.failure -ceq 'oversize') { $Attempt.reason = 'integrity' }
    if (-not $Answered) {
        if ($Metrics.status -eq 416) { $Attempt.answered = $true; $Attempt.ranges = $false }
        elseif ($Metrics.completed) { $Attempt.status = $Metrics.status }
        return $Attempt
    }
    $Attempt.delivered = [int64]$Metrics.delivered
    if ($Metrics.status -eq 200) {
        # The whole file again: a proxy may drop the Range header.
        if ($Held -ne 0) { $Attempt.start = [int64]0; $Attempt.ranges = $false }
    } elseif ([string]$Metrics.headers.headers['content-range'] -cnotmatch ('^bytes ' + $Held + '-\d+/' + $Total + '\z')) {
        # Another part than the one asked for has no place in the file.
        $Attempt.delivered = [int64]0; $Attempt.ranges = $false
    }
    if ($Attempt.start + $Attempt.delivered -gt $Total) { $Attempt.reason = 'integrity' }
    return $Attempt
}

function Invoke-ErgoptiUpdaterArtifactDownload {
    param(
        [Uri]$Destination, [string]$NewExe, [int]$TimeoutMs, [hashtable]$State,
        [scriptblock]$ResolveRoutes, [int]$DeadlineMs, [int64]$StartedTick,
        [int64]$AuthenticatedSize, [string]$PolicyPath, [string]$DefaultsPath,
        [scriptblock]$ReadEnvironment = $null,
        [scriptblock]$OpenDestination = $null
    )
    if ($AuthenticatedSize -le 0 -or $AuthenticatedSize -gt [int]::MaxValue -or
        $null -eq $ResolveRoutes -or $TimeoutMs -le 0) {
        throw [ArgumentException]::new('Authenticated artifact transport admission was refused.')
    }
    Assert-ErgoptiUpdaterDestination $Destination
    $Policy = Get-ErgoptiNetworkPolicy $PolicyPath
    $Defaults = Get-Content -LiteralPath $DefaultsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $Limits = $Defaults.archive_transfer.transport
    if (-not (Test-ErgoptiNetworkInt32 $Limits.max_header_bytes) -or
        $Limits.max_header_bytes -lt 1 -or $Limits.max_header_bytes -gt [int]::MaxValue -or $Limits.revocation_best_effort -isnot [bool]) {
        throw [ArgumentException]::new('Canonical artifact transport limits were refused.')
    }
    if ($Policy.selected_proxy_bypass -cne 'environment') {
        throw [ArgumentException]::new('Canonical selected-proxy bypass policy was refused.')
    }
    if ($null -eq $ReadEnvironment) {
        $ReadEnvironment = { param($Name) [Environment]::GetEnvironmentVariable($Name, 'Process') }
    }
    $Directory = $null
    $ParentOwnedCapture = $false
    $Engine = $null
    $Files = @{ output = $null; owner = $null }
    $Output = $null
    $OutputOwner = $null
    $Answer = @{ child_quiesced = $false }
    try {
        $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
        $State.Stage = 'file_create'
        $Parent = [IO.Path]::GetDirectoryName($NewExe)
        [IO.Directory]::CreateDirectory($Parent) | Out-Null
        if ($State.ContainsKey('OwnedCaptureDirectory')) {
            $CaptureCandidate = $State.OwnedCaptureDirectory
            if ($CaptureCandidate -isnot [string] -or $CaptureCandidate -eq '' -or
                [IO.Path]::GetDirectoryName($CaptureCandidate) -cne $Parent -or
                [IO.Path]::GetFileName($CaptureCandidate) -cnotmatch '^curl\.[0-9a-f]{32}$' -or
                -not [IO.Directory]::Exists($CaptureCandidate)) {
                throw [ArgumentException]::new('Parent-owned artifact capture was refused.')
            }
            foreach ($Name in @('artifact.bin', 'headers.bin')) {
                if (-not [IO.File]::Exists((Join-Path $CaptureCandidate $Name))) {
                    throw [ArgumentException]::new('Parent-owned artifact capture file was absent.')
                }
            }
            $ParentOwnedCapture = $true
        } else {
            $CaptureCandidate = Join-Path $Parent ('curl.' + [Guid]::NewGuid().ToString('N'))
            if (-not [ErgoptiUpdaterMonotonicClock]::CreateDirectoryW($CaptureCandidate, [IntPtr]::Zero)) {
                throw [ComponentModel.Win32Exception]::new([Runtime.InteropServices.Marshal]::GetLastWin32Error())
            }
        }
        $Directory = $CaptureCandidate
        $Parameters = [pscustomobject]@{
            started_tick = $StartedTick; deadline_ms = $DeadlineMs;
            max_response_bytes = $AuthenticatedSize; max_header_bytes = $Limits.max_header_bytes;
            connect_timeout_ms = $TimeoutMs; revocation_best_effort = $Limits.revocation_best_effort;
            response_path = (Join-Path $Directory 'artifact.bin'); header_path = (Join-Path $Directory 'headers.bin');
            headers = @(); body = ''; user_agent = [Environment]::GetEnvironmentVariable('ERGOPTI_USER_AGENT', 'Process')
        }
        . (Join-Path $PSScriptRoot 'ergopti_winhttp_transport.ps1')
        $Engine = New-ErgoptiWinHttpAttemptEngine $Parameters $Answer
        $Capability = $null
        function Resolve-ErgoptiArtifactFreshSelection {
            param([Uri]$Destination)
            $Selection = & $ResolveRoutes $Destination.AbsoluteUri $Engine.GetRemainingBudget()
            if ($null -ne $Selection -and $Selection.CleanupDebt -is [bool] -and $Selection.CleanupDebt) {
                $State.NativeCleanupDebt = $true
                throw [InvalidOperationException]::new('Native routing has retained retirement debt.')
            }
            if ($Selection -is [hashtable] -and $Selection.ContainsKey('PacFallbackStage')) { $State.PacFallbackStage = $Selection.PacFallbackStage }
            if ($null -eq $Selection -or $Selection.Ok -isnot [bool] -or -not $Selection.Ok -or
                $Selection.Routes -isnot [array] -or $Selection.Routes.Count -lt 1 -or
                -not (Test-ErgoptiNetworkInt32 $Selection.MaxRoutes) -or $Selection.MaxRoutes -lt 1 -or
                $Selection.Routes.Count -gt $Selection.MaxRoutes -or
                -not (Test-ErgoptiNetworkInt32 $Selection.MaxRedirects) -or $Selection.MaxRedirects -lt 0) {
                if ($null -ne $Selection -and $Selection.Receipt -is [hashtable]) { $State.Receipt = $Selection.Receipt }
                throw [InvalidOperationException]::new('Canonical artifact routing was refused.')
            }
            # Admit the whole list before preparing credentials for any route.
            foreach ($Route in $Selection.Routes) {
                if ($Route.Kind -cnotin @('direct', 'proxy') -or $Route.Endpoint -isnot [string]) {
                    throw [ArgumentException]::new('Artifact route descriptor was refused.')
                }
                if ($Route.Kind -ceq 'direct') {
                    if ($Route.Endpoint -cne '') { throw 'Invalid artifact direct route.' }
                } elseif ($Route.Authentication -cne 'current_user_proxy_only' -or
                    (Get-ErgoptiHttpRelay $Route.Endpoint $Policy) -cne $Route.Endpoint) {
                    throw [ArgumentException]::new('Artifact proxy route was refused.')
                }
            }
            $Bypass = ''
            foreach ($Name in $Policy.environment_bypass_precedence) {
                $Value = & $ReadEnvironment $Name
                if ($null -ne $Value -and $Value -ne '') { $Bypass = $Value; break }
            }
            if (Test-ErgoptiEnvironmentBypass $Destination $Bypass $Policy) {
                $Selection.Routes = @(@{ Kind = 'direct'; Endpoint = ''; Authentication = 'none' })
            }
            return $Selection
        }
        # Appends one attempt's bytes to the destination, which keeps them while the
        # capture file serves the next attempt.
        $Keep = {
            param([int64]$Start)
            $State.Stage = 'file_read'
            $Part = [IO.File]::Open($Parameters.response_path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            try {
                $State.Stage = 'file_create'
                if ($null -eq $Files.output) {
                    if ($null -eq $OpenDestination) {
                        $Files.output = [IO.File]::Open($NewExe, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
                    } else {
                        $Adopted = $null
                        try { $Files.owner = Open-ErgoptiOwnedArtifactOutput $OpenDestination $NewExe $AuthenticatedSize ([ref]$Adopted) }
                        finally { $Files.output = $Adopted }
                    }
                    $State.StagedExecutableOwned = $true
                }
                if ($null -ne $Files.owner) { Assert-ErgoptiOwnedArtifactOutputCurrent $Files.owner }
                $State.Stage = 'file_write'
                $Files.output.SetLength($Start)
                $Files.output.Position = $Start
                $Bytes = New-Object byte[] 65536
                while ($true) {
                    $null = $Engine.GetRemainingBudget()
                    $State.Stage = 'file_read'
                    $Count = $Part.Read($Bytes, 0, $Bytes.Length)
                    $null = $Engine.GetRemainingBudget()
                    if ($Count -eq 0) { break }
                    $State.Stage = 'file_write'
                    $Files.output.Write($Bytes, 0, $Count)
                }
                return $Files.output.Position
            } finally { $Part.Dispose() }
        }
        $FirstDestination = $Destination
        $Retry = New-ErgoptiDownloadRetryState $AuthenticatedSize
        $Held = [int64]0
        $MaximumHops = $null
        $Hop = 0
        while ($true) {
            Assert-ErgoptiUpdaterDestination $Destination
            $State.Stage = 'proxy_resolve'
            $State.Receipt = @{}
            $Selection = Resolve-ErgoptiArtifactFreshSelection $Destination
            if ($null -eq $MaximumHops) { $MaximumHops = $Selection.MaxRedirects }
            elseif ($MaximumHops -ne $Selection.MaxRedirects) { throw 'Artifact routing policy changed.' }
            if ($null -eq $Capability) {
                $State.Stage = 'connect'
                $Capability = $Engine.ObserveCapability()
                # Capability observation may outlast a settings revision. Resolve
                # the complete URL afresh before the first transfer.
                continue
            }
            $Metrics = $null
            $Parameters.headers = @(if ($Held -gt 0) { [pscustomobject]@{ name = 'Range'; value = 'bytes=' + $Held + '-' } })
            for ($RouteOrdinal = 0; $RouteOrdinal -lt $Selection.Routes.Count; $RouteOrdinal++) {
                $Route = $Selection.Routes[$RouteOrdinal]
                if ($Route.Kind -ceq 'proxy' -and -not $Capability.sspi) {
                    throw 'The integrated proxy authentication providers are unavailable.'
                }
                $State.Stage = 'connect'
                $State.Receipt = @{ backend = 'winhttp'; stage = 'connect'; failure_provenance = 'unknown'; tls_verification = 'enforced' }
                $Metrics = $Engine.InvokeRoute($Destination, $Route, 'GET', $false, $true)
                # A complete response is the origin's unless the proxy produced it
                # (a refused tunnel or an unanswered proxy challenge).
                if ($Metrics.completed -and -not $Metrics.proxy_answered) { break }
                $State.Receipt = $Engine.GetFailureReceipt($Metrics, $Destination)
                if (-not $Engine.TestFailover($Metrics, $Route)) { break }
            }
            if ($null -eq $Metrics -or $Metrics.proxy_answered -or -not $Engine.ChildQuiesced()) {
                throw [InvalidOperationException]::new('All artifact routes were refused.')
            }
            if ($Metrics.completed -and $Metrics.status -in @(301, 302, 303, 307, 308)) {
                if ($Hop -ge $MaximumHops -or -not $Metrics.headers.headers.ContainsKey('location')) { throw 'Artifact redirect was refused.' }
                $Destination = [Uri]::new($Destination, $Metrics.headers.headers.location)
                $Hop++
                continue
            }
            $Attempt = Get-ErgoptiArtifactAttempt $Metrics $Held $AuthenticatedSize
            $Received = $Attempt.start + $Attempt.delivered
            if ($Metrics.completed -and $Attempt.reason -ceq '' -and $Attempt.answered -and $Received -eq $AuthenticatedSize) {
                $Held = $Attempt.start
                break
            }
            if ($Metrics.completed -and -not $Attempt.answered) {
                $State.Receipt = @{ backend = 'winhttp'; stage = 'http'; failure_provenance = 'verified';
                    http_status = $Metrics.status; http_response_source = 'unavailable' }
            }
            $Next = Get-ErgoptiDownloadRetry $Retry @{ received = $(if ($Attempt.delivered -gt 0) { $Received } else { $Held });
                answered = $Attempt.answered; status = $Attempt.status; ranges = $Attempt.ranges; reason = $Attempt.reason }
            if ($null -eq $Next -or $Next.delay_ms -ge $Engine.GetRemainingBudget()) {
                if ($Metrics.completed -and $Attempt.answered) {
                    $State.Reason = 'verify'
                    throw [InvalidOperationException]::new('Authenticated artifact size mismatch.')
                }
                throw [InvalidOperationException]::new('Artifact transport was refused.')
            }
            if ($Next.offset -gt $Held) {
                if ((& $Keep $Attempt.start) -ne $Next.offset) { $State.Reason = 'verify'; throw 'Interrupted artifact copy size mismatch.' }
            }
            $Held = $Next.offset
            # Emptied before the kept bytes are told: a progress reader adds both.
            [IO.File]::WriteAllBytes($Parameters.response_path, [byte[]]@())
            if ($State.ContainsKey('Transfer')) { $State.Transfer.held = $Held }
            [Threading.Thread]::Sleep($Next.delay_ms)
            # From the first URL: a release link is signed for some minutes only.
            $Destination = $FirstDestination
            $Hop = 0
        }
        $State.Receipt = @{}
        if ((& $Keep $Held) -ne $AuthenticatedSize) { $State.Reason = 'verify'; throw 'Artifact copy size mismatch.' }
        $Output = $Files.output; $OutputOwner = $Files.owner
        $State.Stage = 'file_write'
        if ($null -ne $OutputOwner) { Assert-ErgoptiOwnedArtifactOutputCurrent $OutputOwner }
        $Output.Flush($true)
        if ($null -ne $OutputOwner) { Assert-ErgoptiOwnedArtifactOutputCurrent $OutputOwner }
        $null = $Engine.GetRemainingBudget()
        $Output.Dispose(); $Output = $null; $Files.output = $null
        $null = $Engine.GetRemainingBudget()
        return $AuthenticatedSize
    } catch {
        if ($null -ne $Engine -and -not $Engine.ChildQuiesced()) { $State.NativeCleanupDebt = $true }
        if ($null -ne $Engine -and $Engine.GetNativeRemainingBudget() -le 0) { $State.Reason = 'deadline' }
        $State.Receipt = Get-ErgoptiUpdaterFailureReceipt $_.Exception $State
        throw
    } finally {
        Close-ErgoptiUpdaterResource $Files.output 'output' 'file_write' $State
        if ($null -ne $Directory -and -not $ParentOwnedCapture) {
            if ($null -ne $Engine -and -not $Engine.ChildQuiesced()) {
                $State.NativeCleanupDebt = $true
            } else {
                try { [IO.Directory]::Delete($Directory, $true) }
                catch { Add-ErgoptiUpdaterCleanupDebt $State 'artifact_capture' 'file_remove' $_.Exception }
            }
        }
        if ($State.NativeCleanupDebt -or $State.CleanupDebt.Count -ne 0) {
            # A finally failure supersedes a pending successful return; the
            # parent's Job must close before it publishes a retry or successor.
            throw [InvalidOperationException]::new('Artifact resources have unacknowledged retirement.')
        }
    }
}

# An explicit acquisition owner durably records its file identity before bytes.
# The returned stream is adopted before validation so refusal cannot hide it.
function Open-ErgoptiOwnedArtifactOutput {
    param([scriptblock]$Factory, [string]$Path, [int64]$AuthenticatedSize, [ref]$Output)
    $Owner = & $Factory $Path $AuthenticatedSize
    if ($Owner -isnot [hashtable] -or -not $Owner.ContainsKey('stream') -or
        $Owner.stream -isnot [IO.Stream]) {
        throw [ArgumentException]::new('Owned artifact output capability was refused.')
    }
    $Output.Value = $Owner.stream
    if (-not $Owner.stream.CanWrite -or -not $Owner.stream.CanSeek -or
        $Owner.stream.Position -ne 0 -or $Owner.stream.Length -ne 0 -or
        -not $Owner.ContainsKey('identity') -or $Owner.identity -isnot [string] -or
        $Owner.identity -cnotmatch '^[0-9a-f]{8}:[0-9a-f]{16}\z' -or
        -not $Owner.ContainsKey('is_current') -or $Owner.is_current -isnot [scriptblock]) {
        throw [ArgumentException]::new('Captured artifact output authority was refused.')
    }
    Assert-ErgoptiOwnedArtifactOutputCurrent $Owner
    return $Owner
}

function Assert-ErgoptiOwnedArtifactOutputCurrent {
    param([hashtable]$Owner)
    $Current = & $Owner.is_current $Owner
    if ($Current -isnot [bool] -or -not $Current) {
        throw [InvalidOperationException]::new('Exact artifact output authority was withdrawn.')
    }
}

# The parent retains CREATE_NEW identities before the child exists. Opening an
# existing stream never truncates a foreign replacement; the exclusive stream
# and the separately held directory lease prevent rename during its use.
function Open-ErgoptiParentStagedOutput {
    param([string]$Path, [string]$ExpectedIdentity)
    if ($ExpectedIdentity -cnotmatch '^[0-9a-f]{8}:[0-9a-f]{16}\z') {
        throw [ArgumentException]::new('Parent staged identity was refused.')
    }
    $Stream = $null
    try {
        $Stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::None)
        if ([ErgoptiUpdaterMonotonicClock]::StagingIdentity($Stream.SafeFileHandle, $false) -cne $ExpectedIdentity -or
            $Stream.Position -ne 0 -or $Stream.Length -ne 0) {
            throw [InvalidOperationException]::new('Parent staged file identity or initial bytes were refused.')
        }
        $Owner = @{stream=$Stream;identity=$ExpectedIdentity;is_current={param($Owner)
            return [ErgoptiUpdaterMonotonicClock]::StagingIdentity($Owner.stream.SafeFileHandle, $false) -ceq $Owner.identity}}
        $Stream = $null
        return $Owner
    } finally { if ($null -ne $Stream) { $Stream.Dispose() } }
}
