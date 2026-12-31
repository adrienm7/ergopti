# tools/test/fixtures/powershell_unread_variables.ps1

# ==============================================================================
# MODULE: Variables That Are Read, and Three That Are Not
# DESCRIPTION:
# Read by test-powershell-unread-variables.cjs and never run: only OnlyInText,
# the first ReadElsewhere and Rewritten are assigned for nothing.
# ==============================================================================

$ErrorActionPreference = 'Stop'
$env:LANG = 'C'
$InText = 1
"The text holds $InText."
# A comment that names $OnlyInText reads nothing, and neither does this text.
$OnlyInText = '$OnlyInText'

function Set-Shared {
	$ReadElsewhere = 2
	$script:Shared = 3
}

function Get-Own {
	$ReadElsewhere = 4
	[int]$Typed = 5
	return $ReadElsewhere + $Typed
}

Set-Shared
$null = Get-Own
$InBlock = $Shared
& { $InBlock }
$Added = 1
$Added += 1
$Rewritten = $Added
$Rewritten = 0
