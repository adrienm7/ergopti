# vendor/ergopti_network_pac.ps1
# One private process owns fresh PAC retrieval and the bounded full-URL evaluator.
# WinINet configuration and native WPAD discovery remain platform authorities.
if (-not ('ErgoptiNetworkPac' -as [type])) {
# Built at build time from windows/platform/script_native/script_assemblies (never compiled here).
[void][Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'ergopti_network_pac.dll'))
}

function Resolve-ErgoptiFullUrlPac {
    param([string]$DestinationUrl, [string]$PacUrl, [bool]$AutoDetect, [long]$Deadline, $Policy)
    $Native = $Policy.native_pac
    $Source = $Native.source_acquisition
    $Fields = 'allowed_schemes,credential_scope,credentials,encodings,forbid_https_downgrade,required_status,route,strict_decoding'
    if ($Source -isnot [Management.Automation.PSCustomObject] -or
        (@($Source.PSObject.Properties.Name | Sort-Object) -join ',') -cne $Fields -or
        $Source.route -isnot [string] -or $Source.route -cne 'direct' -or
        $Source.credentials -isnot [string] -or $Source.credentials -cne 'native-default' -or
        $Source.credential_scope -isnot [string] -or $Source.credential_scope -cne 'initial_authority' -or
        $Source.allowed_schemes -isnot [Array] -or $Source.allowed_schemes.Count -ne 2 -or
        @($Source.allowed_schemes | Where-Object { $_ -isnot [string] }).Count -ne 0 -or (@($Source.allowed_schemes) -join ',') -cne 'http,https' -or
        $Source.encodings -isnot [Array] -or $Source.encodings.Count -ne 4 -or
        @($Source.encodings | Where-Object { $_ -isnot [string] }).Count -ne 0 -or (@($Source.encodings) -join ',') -cne 'utf-8,utf-8-bom,utf-16le-bom,utf-16be-bom' -or
        -not (Test-ErgoptiNetworkInt32 $Source.required_status) -or $Source.required_status -ne 200 -or
        $Source.strict_decoding -isnot [bool] -or -not $Source.strict_decoding -or
        $Source.forbid_https_downgrade -isnot [bool] -or -not $Source.forbid_https_downgrade) {
        throw 'Canonical PAC source acquisition was refused.'
    }
    foreach ($Value in @($Native.max_script_bytes,$Native.max_heap_bytes,$Native.max_native_queries)) {
        if (-not (Test-ErgoptiNetworkInt32 $Value) -or $Value -lt 1) { throw 'Canonical PAC bounds were refused.' }
    }
    if ($PacUrl -eq '') {
        if (-not $AutoDetect) { throw 'Automatic configuration authority was refused.' }
        $Discovery = [ErgoptiNetworkPac]::Discover($Policy.max_proxy_bytes,$Deadline,[ErgoptiNativeProxyEx]::CleanupReserveMilliseconds)
        if (-not $Discovery.OwnersRetired -or -not $Discovery.Ok) { return $Discovery }
        $PacUrl = $Discovery.Location
    }
    $null = Get-ErgoptiDestination $PacUrl
    $Destination = Get-ErgoptiDestination $DestinationUrl
    $ManifestPath = Join-Path $PSScriptRoot 'ergopti_network_pac.json'
    $ManifestOwner = [IO.FileStream]::new($ManifestPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        if ($ManifestOwner.Length -gt $Policy.max_proxy_bytes) { throw 'Native PAC identity bound was refused.' }
        $Reader = [IO.StreamReader]::new($ManifestOwner,[Text.UTF8Encoding]::new($false,$true),$false,1024,$true)
        try { $Identity = $Reader.ReadToEnd() | ConvertFrom-Json } finally { $Reader.Dispose() }
        if ($Identity.schema_version -ne 1 -or $Identity.exe_sha256 -cnotmatch '^[0-9a-f]{64}$' -or
            $Identity.source_fingerprint -cnotmatch '^[0-9a-f]{64}$') { throw 'Native PAC source identity was refused.' }
        return [ErgoptiNetworkPac]::Execute((Join-Path $PSScriptRoot 'ergopti_network_pac.exe'),$Identity.exe_sha256,
            $DestinationUrl,$Destination.DnsSafeHost.Trim('[',']'),$PacUrl,$Deadline,[ErgoptiNativeProxyEx]::CleanupReserveMilliseconds,
            $Native.max_script_bytes,$Policy.max_proxy_bytes,$Native.max_heap_bytes,$Native.max_native_queries,$Policy.redirects.max_hops)
    } finally { $ManifestOwner.Dispose() }
}

function ConvertFrom-ErgoptiPacRoutes {
    param([string]$Value, $Policy)
    if ($Value -eq '' -or [Text.Encoding]::UTF8.GetByteCount($Value) -gt $Policy.max_proxy_bytes -or $Value -match '[\x00-\x1f\x7f]') {
        throw 'Complete native PAC answer was refused.'
    }
    $Routes = @()
    foreach ($Selection in $Value.Split(';')) {
        $Entry = $Selection.Trim()
        if ($Entry -ceq 'DIRECT') {
            $Routes += @{Kind='direct';Endpoint='';Source='native_direct';Authentication='none'}
        } elseif ($Entry -cmatch '^PROXY ([^\s;]+)$') {
            $Endpoint = Get-ErgoptiHttpRelay $Matches[1] $Policy
            $Routes += @{Kind='proxy';Endpoint=$Endpoint;Source='native_proxy';Authentication='current_user_proxy_only'}
        } else { throw 'Unsupported PAC route cannot be discarded.' }
        if ($Routes.Count -gt $Policy.max_selections) { throw 'Complete PAC selection bound was refused.' }
    }
    if ($Routes.Count -eq 0) { throw 'Empty PAC route list was refused.' }
    return ,$Routes
}
