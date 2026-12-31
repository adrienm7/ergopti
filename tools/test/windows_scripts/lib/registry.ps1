# tools/test/windows_scripts/lib/registry.ps1

# ==============================================================================
# MODULE: A Registry in Memory
# DESCRIPTION:
# Stands for HKLM behind the cmdlets the layout installer reads and writes it
# with. A path outside HKLM goes on to the real cmdlet. Dot-sourced after
# world.ps1; $Registry holds each key's values, « kind:value » by name.
# ==============================================================================

$Registry = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::OrdinalIgnoreCase)
$RegistryCalls = [Collections.Generic.List[string]]::new()
$HivePattern = '^HKLM:\\'

<#
.SYNOPSIS
Adds a key with its values, all strings.
#>
function Set-RegistryKey([string]$Path, [hashtable]$Values = @{}) {
	$Registry[$Path] = [Collections.Hashtable]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($Name in $Values.Keys) { $Registry[$Path][$Name] = "String:$($Values[$Name])" }
}

function Get-ChildItem([string]$LiteralPath) {
	if ($LiteralPath -notmatch $HivePattern) { return Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath $LiteralPath }
	foreach ($Path in @($Registry.Keys)) {
		if ([string]::Equals((Split-RegistryPath $Path)[0], $LiteralPath, [StringComparison]::OrdinalIgnoreCase)) {
			[pscustomobject]@{ PSPath = $Path; PSChildName = (Split-RegistryPath $Path)[1] }
		}
	}
}

<#
.SYNOPSIS
The parent of a registry path and its last name.
#>
function Split-RegistryPath([string]$Path) {
	$At = $Path.LastIndexOf('\')
	return $Path.Substring(0, $At), $Path.Substring($At + 1)
}

function Get-ItemProperty([string]$LiteralPath, [string]$Name, $ErrorAction = 'Stop') {
	if ($Registry.Contains($LiteralPath) -and $Registry[$LiteralPath].ContainsKey($Name)) {
		return [pscustomobject]@{ $Name = $Registry[$LiteralPath][$Name].Split(':', 2)[1] }
	}
	if ([string]$ErrorAction -ne 'Ignore') { throw "The registry has no $Name under $LiteralPath." }
}

function Test-Path([string]$LiteralPath, [string]$PathType = 'Any') {
	if ($LiteralPath -match $HivePattern) { return $Registry.Contains($LiteralPath) }
	return Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType $PathType
}

function Join-Path([string]$Path, [string]$ChildPath) {
	if ($Path -match $HivePattern) { return "$Path\$ChildPath" }
	return Microsoft.PowerShell.Management\Join-Path $Path $ChildPath
}

function New-Item([string]$Path) {
	if ($Registry.Contains($Path)) { throw "The key $Path is already there." }
	Set-RegistryKey $Path
	$RegistryCalls.Add("new $Path")
	return 'the new key'
}

function New-ItemProperty([string]$LiteralPath, [string]$Name, [string]$Value, [string]$PropertyType, [switch]$Force) {
	if (-not $Registry.Contains($LiteralPath)) { throw "No key $LiteralPath." }
	# As the real cmdlet: an error the caller stops at only if it chose to.
	if ($World['Denied'] -eq $Name) { Write-Error 'Requested registry access is not allowed.'; return }
	if ($Registry[$LiteralPath].ContainsKey($Name) -and -not $Force) { throw "The value $Name is already there." }
	$Registry[$LiteralPath][$Name] = "${PropertyType}:$Value"
	$RegistryCalls.Add("set $Name")
	return 'the new value'
}

function Remove-Item([string]$LiteralPath, [switch]$Recurse) {
	if ($LiteralPath -notmatch $HivePattern) { throw "Nothing here may remove $LiteralPath." }
	if (-not $Registry.Contains($LiteralPath)) { throw "No key $LiteralPath." }
	# A key under it would make Windows ask, and a hidden window has nobody to answer.
	if (-not $Recurse) { throw "The key $LiteralPath may hold others." }
	$Registry.Remove($LiteralPath)
	$RegistryCalls.Add("remove $LiteralPath")
}
