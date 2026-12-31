# tools/lint/unread_powershell_variables.ps1

# ==============================================================================
# MODULE: PowerShell Variables Nobody Reads
# DESCRIPTION:
# Prints, as JSON, each variable a script assigns and never reads, with its line.
# The files are given as a JSON list on standard input.
#
# FEATURES & RATIONALE:
# 1. PowerShell's own parser finds them, so a string or a comment never misleads it.
# 2. A function sees what the script assigned, and its variables die with it: a
#    name is looked for in the function that assigns it, or in the whole script.
# 3. A preference is read by PowerShell itself, « $env: » by other programs, and
#    « $null = » is how a value is thrown away.
# ==============================================================================

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

<#
.SYNOPSIS
The function a node belongs to, or the script.
#>
function Get-Owner($Node) {
	while ($null -ne $Node.Parent -and $Node -isnot [Management.Automation.Language.FunctionDefinitionAst]) { $Node = $Node.Parent }
	return $Node
}

$Found = foreach ($File in ([Console]::In.ReadToEnd() | ConvertFrom-Json)) {
	$Tokens = $null
	$Errors = $null
	$Tree = [Management.Automation.Language.Parser]::ParseFile($File, [ref]$Tokens, [ref]$Errors)
	if ($Errors.Count -gt 0) { throw "$File does not parse: $($Errors[0].Message)" }
	$Written = @()
	$Read = @{}
	foreach ($Variable in $Tree.FindAll({ $args[0] -is [Management.Automation.Language.VariableExpressionAst] }, $true)) {
		$Target = $Variable
		while ($Target.Parent -is [Management.Automation.Language.AttributedExpressionAst]) { $Target = $Target.Parent }
		$Parent = $Target.Parent
		$Assigned = $Parent -is [Management.Automation.Language.AssignmentStatementAst] -and $Parent.Left -eq $Target -and $Parent.Operator -eq 'Equals'
		$Path = $Variable.VariablePath
		$Use = @{ name = $Path.UserPath -replace '^(?:script|global|local|private):'; line = $Variable.Extent.StartLineNumber; node = $Variable; shared = $Path.IsScript -or $Path.IsGlobal }
		if (-not $Assigned) { $Read[$Use.name] = @($Read[$Use.name]) + $Variable.Extent } elseif (-not $Path.IsDriveQualified -and $Use.name -notmatch '^null$|Preference$') { $Written += $Use }
	}
	foreach ($Use in $Written) {
		$Owner = if ($Use.shared) { $Tree } else { Get-Owner $Use.node }
		$Readers = @($Read[$Use.name] | Where-Object { $null -ne $_ -and $_.StartOffset -ge $Owner.Extent.StartOffset -and $_.EndOffset -le $Owner.Extent.EndOffset })
		if ($Readers.Count -eq 0) { @{ file = $File; line = $Use.line; name = $Use.name } }
	}
}
ConvertTo-Json -Compress -InputObject @($Found)
