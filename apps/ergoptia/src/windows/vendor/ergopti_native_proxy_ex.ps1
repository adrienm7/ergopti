# vendor/ergopti_native_proxy_ex.ps1
# Native ordered automatic lookup; caller owns the physical process deadline.
if (-not ('ErgoptiNativeProxyEx' -as [type])) {
# Built at build time from windows/platform/script_native/script_assemblies (never compiled here).
[void][Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'ergopti_native_proxy_ex.dll'))
}
