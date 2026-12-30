# vendor/ergopti_winhttp_transport.ps1
# Windows system HTTP stack (WinHTTP) transport for the managed remote requests.
#
# Why WinHTTP: it is the stack Windows itself uses for proxies, so it follows
# the route list chosen by ergopti_network_routes.ps1, does NTLM/Negotiate with
# the signed-in user's session and trusts the operating system certificate
# store, without shipping a binary and without depending on the optional
# features of System32\curl.exe (which no longer lists NTLM).
#
# Loading defines a native class and a factory only; creating an engine starts
# no request. One Execute call runs exactly one request over exactly one route
# (DIRECT or one named proxy) and never chooses a route, follows a redirect or
# retries on its own: those decisions stay with the canonical route owner.
#
# Contract kept from the former curl transport:
#   - TLS verification is always enforced; the only relaxation is the explicit
#     revocation_best_effort input, which retries once without the revocation
#     check when, and only when, WinHTTP reports that the check could not run.
#   - The proxy is authenticated with the current user's default credentials
#     through Negotiate or NTLM only. Basic, Digest and Passport challenges are
#     never answered, and an origin server never receives credentials.
#   - The response body is streamed to a file and bounded; headers are bounded.
#   - Every native handle is closed and acknowledged before the result claims
#     the request is retired (Retired), so the parent Job can trust the ack.
if (-not ('ErgoptiWinHttpTransport' -as [type])) {
# Built at build time from windows/platform/script_native/script_assemblies (never compiled here).
[void][Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'ergopti_winhttp_transport.dll'))
}

# Factory for the per-operation engine shared by the managed request worker, the
# updater artifact download and the Ollama archive download. Each engine owns
# its own clock and quiescence flag; it exposes scalar acknowledgements only.
#
# InputValue members: started_tick, deadline_ms, connect_timeout_ms,
# max_response_bytes, max_header_bytes, response_path, header_path,
# revocation_best_effort, headers (name/value objects), body (string) and an
# optional user_agent.
function New-ErgoptiWinHttpAttemptEngine {
    param($InputValue, [hashtable]$Answer)
    $Module = New-Module -AsCustomObject -ArgumentList @($InputValue, $Answer) -ScriptBlock {
        param($InputValue, $Answer)
        $script:Quiesced = $true

        function Get-NativeRemainingBudget {
            $Now = [ErgoptiWinHttpTransport]::CurrentTick()
            if ($Now -lt $InputValue.started_tick) { throw 'The native request clock moved backwards.' }
            return [int][Math]::Max(0, $InputValue.deadline_ms - ($Now - $InputValue.started_tick))
        }

        function Get-RemainingBudget {
            $Remaining = Get-NativeRemainingBudget
            if ($Remaining -le 0) { throw 'The original request budget expired.' }
            return $Remaining
        }

        function ConvertFrom-RawHeaders {
            param([string]$Raw)
            $Result = @{ status = 0; headers = @{} }
            foreach ($Block in $Raw.Replace("`r`n", "`n").Split(@("`n`n"), [StringSplitOptions]::None)) {
                $Lines = $Block.Split("`n")
                if ($Lines.Count -eq 0 -or $Lines[0] -notmatch '^HTTP/\S+\s+([0-9]{3})(?:\s|$)') { continue }
                $Status = [int]$Matches[1]
                $Headers = @{}
                foreach ($Line in $Lines) {
                    $Colon = $Line.IndexOf(':')
                    if ($Colon -lt 1) { continue }
                    $Value = $Line.Substring($Colon + 1).Trim()
                    if ($Value -match '[\x00-\x1f\x7f]') { throw 'Native response header syntax was refused.' }
                    $Headers[$Line.Substring(0, $Colon).ToLowerInvariant()] = $Value
                }
                $Result.status = $Status
                $Result.headers = $Headers
            }
            return $Result
        }

        function Get-ProxyHostPort {
            param([string]$Endpoint)
            [Uri]$Relay = $null
            if (-not [Uri]::TryCreate($Endpoint, [UriKind]::Absolute, [ref]$Relay) -or $Relay.Scheme -cne 'http' -or
                $Relay.UserInfo -ne '' -or $Relay.Host -eq '' -or $Relay.Port -lt 1 -or $Relay.Port -gt 65535 -or
                $Relay.Query -ne '' -or $Relay.Fragment -ne '' -or $Relay.AbsolutePath -ne '/') {
                throw 'The exact proxy relay was refused.'
            }
            $HostName = $Relay.IdnHost
            if ($HostName.Contains(':') -and -not $HostName.StartsWith('[')) { $HostName = '[' + $HostName + ']' }
            return $HostName + ':' + $Relay.Port
        }

        function Invoke-WinHttpRoute {
            param([Uri]$Destination, $Route, [string]$Method, [bool]$SendBody, [bool]$SendHeaders)
            if ($Route.Kind -cnotin @('direct', 'proxy')) { throw 'The route kind was refused.' }
            $Budget = Get-RemainingBudget
            $Reserve = [int][Math]::Min(1000, [Math]::Max(50, [int]($Budget / 4)))
            $Spec = New-Object ErgoptiWinHttpSpec
            $Spec.Url = $Destination.AbsoluteUri
            $Spec.Method = $Method
            if ($InputValue.user_agent -is [string] -and $InputValue.user_agent -ne '') { $Spec.UserAgent = $InputValue.user_agent }
            if ($Route.Kind -ceq 'proxy') { $Spec.ProxyEndpoint = Get-ProxyHostPort $Route.Endpoint }
            $Sent = @($InputValue.headers)
            if ($SendHeaders -and $Sent.Count -gt 0) {
                $Spec.HeaderNames = [string[]]@($Sent | ForEach-Object { $_.name })
                $Spec.HeaderValues = [string[]]@($Sent | ForEach-Object { $_.value })
            }
            # The body and headers are read now: a managed worker receives them only after admission.
            $BodyBytes = [Text.UTF8Encoding]::new($false).GetBytes([string]$InputValue.body)
            if ($SendBody -and $BodyBytes.Length -gt 0) { $Spec.Body = $BodyBytes }
            $Spec.ResponsePath = $InputValue.response_path
            $Spec.HeaderPath = $InputValue.header_path
            $Spec.ConnectTimeoutMs = [int]$InputValue.connect_timeout_ms
            $Spec.BudgetMs = [Math]::Max(1, $Budget - $Reserve)
            # The other half is for the worker to write its answer before its parent ends it.
            $Spec.ReserveMs = [int][Math]::Max(25, $Reserve / 2)
            if ($InputValue.progress_path -is [string]) { $Spec.ProgressPath = $InputValue.progress_path }
            $Spec.MaxResponseBytes = [long]$InputValue.max_response_bytes
            $Spec.MaxHeaderBytes = [int]$InputValue.max_header_bytes
            $Spec.RevocationBestEffort = [bool]$InputValue.revocation_best_effort
            # Clear each attempt's private output before it starts, so a failed
            # route can never leave the previous route's bytes behind.
            [IO.File]::WriteAllBytes($InputValue.response_path, [byte[]]@())
            [IO.File]::WriteAllBytes($InputValue.header_path, [byte[]]@())
            $Native = [ErgoptiWinHttpTransport]::Execute($Spec)
            if (-not $Native.Retired) { $script:Quiesced = $false; $Answer.child_quiesced = $false }
            $Metrics = @{
                completed = [bool]$Native.Completed; failure = [string]$Native.Failure
                status = [int]$Native.Status; delivered = [int64]$Native.Delivered
                proxy_used = [bool]$Native.ProxyUsed; proxy_answered = [bool]$Native.ProxyAnswered
                native_error = [int]$Native.NativeError; stage = [string]$Native.Stage
                tls_status = [string]$Native.TlsStatus; revocation_relaxed = [bool]$Native.RevocationRelaxed
                child_quiesced = [bool]$Native.Retired; diagnostic = [string]$Native.Diagnostic
                headers = @{ status = 0; headers = @{} }
            }
            if ($Native.Completed) {
                $Metrics.headers = ConvertFrom-RawHeaders $Native.RawHeaders
                [IO.File]::WriteAllText($InputValue.header_path, $Native.RawHeaders, [Text.UTF8Encoding]::new($false))
                if ($Metrics.headers.status -ne $Metrics.status -or
                    $Metrics.delivered -ne ([IO.FileInfo]::new($InputValue.response_path)).Length) {
                    throw 'Native response accounting was refused.'
                }
            } elseif ($Native.RawHeaders -ne '') {
                # A body cut half way: its headers say which part of the file came.
                $Metrics.headers = ConvertFrom-RawHeaders $Native.RawHeaders
            }
            return $Metrics
        }

        function ConvertTo-FailureReceipt {
            param($Metrics, [Uri]$Destination)
            $Receipt = @{ backend = 'winhttp'; stage = 'connect'; failure_provenance = 'verified' }
            if ($Destination.Scheme -ceq 'https') { $Receipt.tls_verification = 'enforced' }
            $Receipt.proxy_mode = $(if ($Metrics.proxy_used) { 'selected' } else { 'direct' })
            if ($Metrics.completed) {
                # A complete response that is still a refusal: the proxy answered the
                # tunnel request or the request itself (407), never the origin.
                $Receipt.http_response_source = 'proxy'
                if ($Destination.Scheme -ceq 'https') {
                    $Receipt.stage = 'proxy_connect'
                    $Receipt.proxy_connect_status = $Metrics.status
                } else {
                    $Receipt.stage = 'http'
                    $Receipt.http_status = $Metrics.status
                }
                return $Receipt
            }
            $Receipt.http_response_source = 'unavailable'
            switch ($Metrics.failure) {
                'proxy_name_resolution' { $Receipt.stage = 'proxy_resolve'; $Receipt.proxy_resolution_status = 'unavailable' }
                'tls' {
                    $Receipt.stage = 'tls'
                    if ($Metrics.tls_status -ne '') { $Receipt.tls_status = $Metrics.tls_status }
                }
                'oversize' { $Receipt.stage = 'http' }
                'file_write' { $Receipt.stage = 'file_write' }
                'deadline' { $Receipt.failure_provenance = 'unknown' }
                'refused' { $Receipt.failure_provenance = 'unknown' }
                default { $Receipt.stage = $Metrics.stage }
            }
            if ($Metrics.native_error -ne 0) {
                $Receipt.native_errno_domain = 'win32'
                $Receipt.native_errno = [string]$Metrics.native_error
            }
            return $Receipt
        }

        # Failover to the next ordered route is allowed only when the proxy could
        # not be resolved or connected to before any byte of this request moved.
        # These two classes are the Windows spelling of the shared policy's
        # proxy_name_resolution_exits / proxy_connect_exits (curl exits 5 and 7).
        function Test-RouteFailover {
            param($Metrics, $Route)
            return ($Route.Kind -ceq 'proxy' -and $Metrics.proxy_used -and $Metrics.child_quiesced -and
                -not $Metrics.completed -and $Metrics.status -eq 0 -and $Metrics.delivered -eq 0 -and
                $Metrics.failure -cin @('proxy_name_resolution', 'proxy_connect'))
        }

        function Get-Capability {
            $Budget = Get-RemainingBudget
            if (-not [ErgoptiWinHttpTransport]::ProbeStack([int][Math]::Min($Budget, 1000))) {
                $script:Quiesced = $false
                $Answer.child_quiesced = $false
                throw 'The system HTTP stack did not retire its probe handles.'
            }
            $Schemes = [ErgoptiWinHttpTransport]::IntegratedSchemes()
            return @{ tls_backend = 'schannel'; version = 'winhttp'; spnego = (($Schemes -band 1) -ne 0);
                ntlm = (($Schemes -band 2) -ne 0); sspi = (($Schemes -band 3) -ne 0) }
        }

        function GetRemainingBudget { return (Get-RemainingBudget) }
        function GetNativeRemainingBudget { return (Get-NativeRemainingBudget) }
        function ObserveCapability { return (Get-Capability) }
        function InvokeRoute {
            param([Uri]$Destination, $Route, [string]$Method, [bool]$SendBody, [bool]$SendHeaders)
            return (Invoke-WinHttpRoute $Destination $Route $Method $SendBody $SendHeaders)
        }
        function GetFailureReceipt {
            param($Metrics, [Uri]$Destination)
            return (ConvertTo-FailureReceipt $Metrics $Destination)
        }
        function TestFailover {
            param($Metrics, $Route)
            return (Test-RouteFailover $Metrics $Route)
        }
        function ChildQuiesced { return $script:Quiesced }
        Export-ModuleMember -Function GetRemainingBudget, GetNativeRemainingBudget, ObserveCapability,
            InvokeRoute, GetFailureReceipt, TestFailover, ChildQuiesced
    }
    return $Module
}
