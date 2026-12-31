# tools/test/windows_scripts/lib/windows_json.ps1

# ==============================================================================
# MODULE: JSON as Windows PowerShell Reads It
# DESCRIPTION:
# PowerShell 7 gives every whole number as a long and reads a date out of any
# text that looks like one. Windows PowerShell 5.1, which runs the shipped
# scripts, gives an int where one is enough and leaves the text as it is.
# ==============================================================================

<#
.SYNOPSIS
Gives a value read by PowerShell 7 the types 5.1 would have given it.
#>
function Convert-ToWindowsJson($Value) {
	if ($Value -is [long] -and $Value -ge [int]::MinValue -and $Value -le [int]::MaxValue) { return [int]$Value }
	if ($Value -is [string] -and $Value.StartsWith('text:', [System.StringComparison]::Ordinal)) { return $Value.Substring(5) }
	if ($Value -is [System.Management.Automation.PSCustomObject]) { foreach ($Field in $Value.PSObject.Properties) { $Field.Value = Convert-ToWindowsJson $Field.Value }; return $Value }
	if ($Value -is [System.Collections.IList]) { for ($At = 0; $At -lt $Value.Count; $At++) { $Value[$At] = Convert-ToWindowsJson $Value[$At] }; return , $Value }
	return $Value
}

function ConvertFrom-Json([Parameter(ValueFromPipeline)][string]$Text) {
	process { return Convert-ToWindowsJson ($Text -creplace '"(\d{4}-\d\d-\d\dT[^"]*)"', '"text:$1"' | Microsoft.PowerShell.Utility\ConvertFrom-Json) }
}
