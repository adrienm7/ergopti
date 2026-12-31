# tools/test/windows_scripts/lib/product.ps1

# ==============================================================================
# MODULE: The Name of the Application
# DESCRIPTION:
# What its folders, its files and its events are named after, read where every
# product name is decided. Dot-sourced after world.ps1.
# ==============================================================================

$AppName = (Get-Content (Microsoft.PowerShell.Management\Join-Path (Get-RepoRoot) 'manifest/products.json') -Raw | ConvertFrom-Json).products.app.current.file_stem
