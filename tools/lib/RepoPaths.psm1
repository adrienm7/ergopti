# tools/lib/RepoPaths.psm1

# ==============================================================================
# MODULE: Repository Paths (PowerShell)
# DESCRIPTION:
# Get-RepoRoot walks up to the folder holding manifest/paths.json; Get-RepoPath
# resolves a root or anchor id of that manifest to an absolute path. Build
# scripts call these instead of counting ..\ hops or spelling a folder.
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

function Get-RepoPath {
	param([Parameter(Mandatory)][string]$Id, [string[]]$Child = @(), [string]$Start = $PSScriptRoot)
	$root = Get-RepoRoot -Start $Start
	$manifest = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root $ManifestRel) | ConvertFrom-Json
	$table = @{}
	foreach ($p in $manifest.roots.PSObject.Properties) { $table[$p.Name] = $p.Value }
	foreach ($p in $manifest.anchors.PSObject.Properties) { $table[$p.Name] = $p.Value }
	function Resolve-Id([string]$Key, [int]$Depth) {
		if ($Depth -gt 32) { throw "Template cycle at $Key in $ManifestRel" }
		if (-not $table.ContainsKey($Key)) { throw "Unknown path id '$Key' in $ManifestRel" }
		return [regex]::Replace($table[$Key], '\{([\w.]+)\}', { param($m) Resolve-Id $m.Groups[1].Value ($Depth + 1) })
	}
	$relative = Resolve-Id $Id 0
	$full = Join-Path $root ($relative -replace '/', [IO.Path]::DirectorySeparatorChar)
	foreach ($c in $Child) { $full = Join-Path $full $c }
	return $full
}

Export-ModuleMember -Function Get-RepoRoot, Get-RepoPath
