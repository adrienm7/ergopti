# vendor/ergopti_windows_proxy_config.ps1
# Current-user WinINet configuration ownership; no request or route policy.
if (-not ('ErgoptiWindowsProxyConfig' -as [type])) {
    # Built at build time from windows/platform/script_native/script_assemblies (never compiled here).
    [void][Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'ergopti_windows_proxy_config.dll'))
}
