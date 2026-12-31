# tools/lib/RepoPaths.psm1

# ==============================================================================
# MODULE: Repository Paths (PowerShell)
# DESCRIPTION:
# Get-RepoRoot walks up to the folder holding manifest/paths.json; Get-RepoPath
# resolves a root or anchor id of that manifest to an absolute path and
# Get-RepoRel to its repository-relative POSIX path; Expand-RepoPath does so for
# a path a data file writes by id. Build scripts call these instead of counting ..\ hops or spelling a folder.
# ==============================================================================

Set-StrictMode -Version Latest

$ManifestRel = 'manifest/paths.json'

function Get-RepoRoot {
	param([string]$Start = $PSScriptRoot)
	$dir = (Resolve-Path -LiteralPath $Start).Path
	while ($true) {
		if (Test-Path -LiteralPath (Join-Path $dir $ManifestRel) -PathType Leaf) { return $dir }
		$parent = Split-Path -Parent $dir
		if (-not $parent -or $parent -eq $dir) { throw "No $ManifestRel above $Start" }
		$dir = $parent
	}
}

function Resolve-RepoRel {
	param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Id)
	$manifest = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $Root $ManifestRel) | ConvertFrom-Json
	$table = @{}
	foreach ($p in $manifest.roots.PSObject.Properties) { $table[$p.Name] = $p.Value }
	foreach ($p in $manifest.anchors.PSObject.Properties) { $table[$p.Name] = $p.Value }
	function Resolve-Id([string]$Key, [int]$Depth) {
		if ($Depth -gt 32) { throw "Template cycle at $Key in $ManifestRel" }
		if (-not $table.ContainsKey($Key)) { throw "Unknown path id '$Key' in $ManifestRel" }
		return [regex]::Replace($table[$Key], '\{([\w.]+)\}', { param($m) Resolve-Id $m.Groups[1].Value ($Depth + 1) })
	}
	return Resolve-Id $Id 0
}

function Get-RepoPath {
	param([Parameter(Mandatory)][string]$Id, [string[]]$Child = @(), [string]$Start = $PSScriptRoot)
	$root = Get-RepoRoot -Start $Start
	$relative = Resolve-RepoRel -Root $root -Id $Id
	$full = Join-Path $root ($relative -replace '/', [IO.Path]::DirectorySeparatorChar)
	foreach ($c in $Child) { $full = Join-Path $full $c }
	return $full
}

# The repository-relative POSIX path of an id, for keys and digests that name a
# file the way Git does rather than where it sits on this disk.
function Get-RepoRel {
	param([Parameter(Mandatory)][string]$Id, [string[]]$Child = @(), [string]$Start = $PSScriptRoot)
	$root = Get-RepoRoot -Start $Start
	return ((@(Resolve-RepoRel -Root $root -Id $Id) + $Child) -join '/')
}

# A path a data file writes by id, "{ergoptia.windows}/vendor/x.dll", as Get-RepoRel gives it.
function Expand-RepoPath {
	param([Parameter(Mandatory)][string]$Path, [string]$Start = $PSScriptRoot)
	if ($Path -notmatch '^\{([\w.]+)\}(.*)$') { return $Path }
	$rest = $Matches[2]
	return (Get-RepoRel -Id $Matches[1] -Start $Start) + $rest
}

Export-ModuleMember -Function Get-RepoRoot, Get-RepoPath, Get-RepoRel, Expand-RepoPath
