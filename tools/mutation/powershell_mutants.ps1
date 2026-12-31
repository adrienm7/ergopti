# tools/mutation/powershell_mutants.ps1

# ==============================================================================
# MODULE: PowerShell Mutation Operators
# DESCRIPTION:
# Reads one PowerShell source on standard input and prints, as JSON, every mutant
# of it and the place of each statement. With -Check it reads a JSON list of
# sources instead, and prints which of them parse.
#
# FEATURES & RATIONALE:
# 1. The operators are those of the Python list (python_mutants.py), found on the
#    tree of PowerShell's own parser, so a string or a comment never misleads them.
# 2. A mutant names the statement that runs it. Several shipped workers write a
#    whole function on one line, where a line number would tell nothing.
# 3. The words of a log line and the attributes of a parameter are left alone; the
#    call that writes the line is still removed.
# 4. Offsets count UTF-16 units, as JavaScript does.
# ==============================================================================

param([switch]$Check)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Swaps = @{
	eq = @('ne'); ne = @('eq'); lt = @('le', 'ge'); gt = @('ge', 'le'); le = @('lt', 'gt'); ge = @('gt', 'lt')
	like = @('notlike'); notlike = @('like'); match = @('notmatch'); notmatch = @('match')
	contains = @('notcontains'); notcontains = @('contains'); in = @('notin'); notin = @('in')
	is = @('isnot'); isnot = @('is')
}
$Logic = @{ '-and' = '-or'; '-or' = '-and'; '-band' = '-bor'; '-bor' = '-band' }
$Arithmetic = @{ '+' = '-'; '-' = '+'; '*' = '/'; '/' = '*'; '%' = '*'; '+=' = '-='; '-=' = '+='; '++' = '--'; '--' = '++' }
$Logger = '^(?:Write-(?:Host|Verbose|Debug|Information|Warning|Progress)|Diag|Log)$'
# What stands where a statement was: a statement that does and gives nothing.
$Nothing = '[void]0'
$Plain = '^(?:\$null|\$true|\$false|""|'''')$'

$Input8 = [Console]::OpenStandardInput()
$Bytes = [IO.MemoryStream]::new()
$Input8.CopyTo($Bytes)
$Text = [Text.UTF8Encoding]::new($false).GetString($Bytes.ToArray())

<#
.SYNOPSIS
The tree of a source and the number of its syntax errors.
#>
function Read-Tree([string]$Source) {
	$Tokens = $null
	$Errors = $null
	$Tree = [Management.Automation.Language.Parser]::ParseInput($Source, [ref]$Tokens, [ref]$Errors)
	return @{ tree = $Tree; errors = $Errors.Count }
}

# ConvertFrom-Json would read a source that looks like a date as one.
if ($Check) {
	$Answers = foreach ($Item in [Text.Json.JsonDocument]::Parse($Text).RootElement.EnumerateArray()) {
		(Read-Tree $Item.GetString()).errors -eq 0
	}
	ConvertTo-Json -Compress -InputObject @($Answers)
	exit 0
}

# The parser takes a byte order mark for a character of the program.
$Shift = if ($Text.StartsWith([string][char]0xFEFF, [StringComparison]::Ordinal)) { 1 } else { 0 }
$Text = $Text.Substring($Shift)
$Read = Read-Tree $Text
if ($Read.errors -ne 0) { throw 'the source does not parse' }
$Mutants = [Collections.Generic.List[object]]::new()
$Seen = [Collections.Generic.HashSet[string]]::new()
$Places = [Collections.Generic.List[int]]::new()
# Where each line starts, and what each node holds, read once: both are asked for all along.
$Lines = [Collections.Generic.List[int]]::new()
for ($At = 0; $At -ge 0; $At = $Text.IndexOf("`n", $At) + 1) {
	$Lines.Add($At)
	if ($Text.IndexOf("`n", $At) -lt 0) { break }
}
$Inside = [Collections.Generic.Dictionary[object, object]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
foreach ($Item in $Read.tree.FindAll({ $true }, $true)) {
	if ($null -eq $Item.Parent) { continue }
	if (-not $Inside.ContainsKey($Item.Parent)) { $Inside[$Item.Parent] = [Collections.Generic.List[object]]::new() }
	$Inside[$Item.Parent].Add($Item)
}

<#
.SYNOPSIS
The number, from 1, of the line holding an offset.
#>
function Get-Line([int]$Offset) {
	$Found = $Lines.BinarySearch($Offset)
	return $(if ($Found -ge 0) { $Found + 1 } else { -bnot $Found })
}

<#
.SYNOPSIS
Records one replaced range, with the statement that runs it.
#>
function Add-Mutant([int]$Start, [int]$End, [string]$Replacement, [string]$Operator, $Context) {
	$Original = $Text.Substring($Start, $End - $Start)
	if ($Original -ceq $Replacement -or -not $Seen.Add("$Start $End $Replacement")) { return }
	$Line = Get-Line $Start
	$EndLine = Get-Line ([Math]::Max($Start, $End - 1))
	$Mutants.Add([ordered]@{
			start = $Start + $Shift; end = $End + $Shift; line = $Line; endLine = $EndLine
			span = @($Line, $EndLine); statement = $Context.Statement; original = $Original
			replacement = $Replacement; operator = $Operator
		})
}

<#
.SYNOPSIS
Records a whole node replaced.
#>
function Add-Node($Node, [string]$Replacement, [string]$Operator, $Context) {
	Add-Mutant $Node.Extent.StartOffset $Node.Extent.EndOffset $Replacement $Operator $Context
}

<#
.SYNOPSIS
The variable an assignment writes, or $null for a member, an element or several.
#>
function Get-AssignedName($Target) {
	while ($Target -is [Management.Automation.Language.AttributedExpressionAst]) { $Target = $Target.Child }
	if ($Target -is [Management.Automation.Language.VariableExpressionAst]) { return $Target.VariablePath.UserPath }
	return $null
}

<#
.SYNOPSIS
Whether a statement is a call, whose removal is a mutant, rather than a value it gives back.
#>
function Test-Call($Statement) {
	if ($Statement.PipelineElements.Count -gt 1) { return $true }
	$Element = $Statement.PipelineElements[0]
	if ($Element -isnot [Management.Automation.Language.CommandExpressionAst]) { return $true }
	$Value = $Element.Expression
	while ($Value -is [Management.Automation.Language.AttributedExpressionAst]) { $Value = $Value.Child }
	return $Value -is [Management.Automation.Language.InvokeMemberExpressionAst]
}

<#
.SYNOPSIS
Records what a statement of a block offers as a whole.
#>
function Add-StatementMutants($Statement, $Context) {
	if ($Statement -is [Management.Automation.Language.ThrowStatementAst]) {
		Add-Node $Statement $Nothing 'statement' $Context
	} elseif ($Statement -is [Management.Automation.Language.AssignmentStatementAst]) {
		$Name = Get-AssignedName $Statement.Left
		# The first assignment of a name stays, since it declares it.
		$Declares = $null -ne $Name -and [string]$Statement.Operator -eq 'Equals' -and $Context.Bound.Add($Name.ToLowerInvariant())
		if (-not $Declares) { Add-Node $Statement $Nothing 'assignment' $Context }
	} elseif ($Statement -is [Management.Automation.Language.PipelineAst]) {
		if (Test-Call $Statement) { Add-Node $Statement $Nothing 'statement' $Context }
		elseif ($Statement.Extent.Text -notmatch $Plain) {
			$Value = $Statement.PipelineElements[0].Expression
			# A counter alone on its line gives nothing back.
			if ($Value -is [Management.Automation.Language.UnaryExpressionAst] -and $Value.TokenKind -match 'PlusPlus|MinusMinus') {
				Add-Node $Statement $Nothing 'assignment' $Context
			} else { Add-Node $Statement '$null' 'return' $Context }
		}
	}
}

<#
.SYNOPSIS
Forces a whole condition.
#>
function Add-Conditions($Node, $Context) {
	if ($Node -is [Management.Automation.Language.IfStatementAst]) {
		foreach ($Clause in $Node.Clauses) {
			foreach ($Value in '$true', '$false') { Add-Node $Clause.Item1 $Value 'condition' $Context }
		}
	} elseif ($Node -is [Management.Automation.Language.LoopStatementAst] -and
		$Node -isnot [Management.Automation.Language.ForEachStatementAst] -and $null -ne $Node.Condition) {
		# Forced the other way, a loop never ends.
		$Value = if ($Node -is [Management.Automation.Language.DoUntilStatementAst]) { '$true' } else { '$false' }
		Add-Node $Node.Condition $Value 'condition' $Context
	}
}

<#
.SYNOPSIS
Records the mutants of an operator between two values or before one.
#>
function Add-OperatorMutants($Node, $Context) {
	if ($Node -is [Management.Automation.Language.BinaryExpressionAst]) {
		$Place = $Node.ErrorPosition
		$Sign = $Place.Text.ToLowerInvariant()
		if ($Logic.ContainsKey($Sign)) { Add-Mutant $Place.StartOffset $Place.EndOffset $Logic[$Sign] 'logic' $Context }
		elseif ($Arithmetic.ContainsKey($Sign)) { Add-Mutant $Place.StartOffset $Place.EndOffset $Arithmetic[$Sign] 'arithmetic' $Context }
		elseif ($Sign -match '^-([ci]?)(\w+)$') {
			# « -contains » and « -in » start with letters that also tell the case apart.
			$Case, $Word = if ($Swaps.ContainsKey($Sign.Substring(1))) { '', $Sign.Substring(1) } else { $Matches[1], $Matches[2] }
			foreach ($Swap in @($Swaps[$Word])) {
				if ($Swap) { Add-Mutant $Place.StartOffset $Place.EndOffset "-$Case$Swap" 'comparison' $Context }
			}
		}
	} elseif ($Node -is [Management.Automation.Language.UnaryExpressionAst]) {
		$Start = $Node.Extent.StartOffset
		$End = $Node.Extent.EndOffset
		$Inner = $Node.Child.Extent
		switch -regex ([string]$Node.TokenKind) {
			'^(?:Not|Exclaim)$' { Add-Mutant $Start $Inner.StartOffset '' 'negation' $Context }
			'^Minus$' { Add-Mutant $Start ($Start + 1) '' 'sign' $Context }
			'^(?:PlusPlus|MinusMinus)$' { Add-Mutant $Start ($Start + 2) $Arithmetic[$Text.Substring($Start, 2)] 'arithmetic' $Context }
			'^Postfix' { Add-Mutant ($End - 2) $End $Arithmetic[$Text.Substring($End - 2, 2)] 'arithmetic' $Context }
		}
	} elseif ($Node -is [Management.Automation.Language.AssignmentStatementAst]) {
		$Place = $Node.ErrorPosition
		if ($Arithmetic.ContainsKey($Place.Text)) { Add-Mutant $Place.StartOffset $Place.EndOffset $Arithmetic[$Place.Text] 'arithmetic' $Context }
	}
}

<#
.SYNOPSIS
Records the mutants of a literal.
#>
function Add-LiteralMutants($Node, $Context) {
	if ($Node -is [Management.Automation.Language.VariableExpressionAst]) {
		if ($Node.Extent.Text -eq '$true') { Add-Node $Node '$false' 'boolean' $Context }
		elseif ($Node.Extent.Text -eq '$false') { Add-Node $Node '$true' 'boolean' $Context }
	} elseif ($Node -is [Management.Automation.Language.StringConstantExpressionAst] -or
		$Node -is [Management.Automation.Language.ExpandableStringExpressionAst]) {
		$Bare = [string]$Node.StringConstantType -eq 'BareWord'
		if (-not $Bare -and -not $Context.Logging) { Add-Node $Node $(if ($Node.Value -eq '') { '"mutated"' } else { '""' }) 'string' $Context }
	} elseif ($Node -is [Management.Automation.Language.ConstantExpressionAst]) {
		$Next = [Convert]::ToString($Node.Value + 1, [Globalization.CultureInfo]::InvariantCulture)
		Add-Node $Node $(if ($Node.Value -is [long]) { "${Next}L" } else { $Next }) 'number' $Context
	}
}

<#
.SYNOPSIS
Records the mutants of a node, then those of what it contains.
#>
function Read-Node($Node, $Context) {
	if ($Node -is [Management.Automation.Language.AttributeBaseAst]) { return }
	$Owner = $Node -is [Management.Automation.Language.FunctionDefinitionAst] -and $null -ne $Node.Parameters
	if ($Owner -or $Node -is [Management.Automation.Language.ScriptBlockAst]) {
		# A block reads the names around it: only a first write in none of them declares.
		$Bound = [Collections.Generic.HashSet[string]]::new($Context.Bound)
		$Context = @{ Statement = $Context.Statement; Logging = $Context.Logging; Bound = $Bound }
		$Body = if ($Owner) { $Node.Body.EndBlock } else { $Node.EndBlock }
		if (($Owner -or $null -ne $Node.ParamBlock) -and $null -ne $Body -and $Body.Statements.Count -gt 0) {
			# A default value runs before the first statement of the body.
			$Context.Statement = $Body.Statements[0].Extent.StartOffset
		}
	} elseif ($Node -is [Management.Automation.Language.ParameterAst]) {
		[void]$Context.Bound.Add($Node.Name.VariablePath.UserPath.ToLowerInvariant())
	} elseif ($Node -is [Management.Automation.Language.CommandAst]) {
		if ([string]$Node.GetCommandName() -match $Logger) {
			$Context = @{ Statement = $Context.Statement; Logging = $true; Bound = $Context.Bound }
		}
	} elseif ($Node -is [Management.Automation.Language.BreakStatementAst]) {
		Add-Mutant $Node.Extent.StartOffset ($Node.Extent.StartOffset + 5) 'continue' 'jump' $Context
	} elseif ($Node -is [Management.Automation.Language.ContinueStatementAst]) {
		Add-Mutant $Node.Extent.StartOffset ($Node.Extent.StartOffset + 8) 'break' 'jump' $Context
	} elseif ($Node -is [Management.Automation.Language.ReturnStatementAst]) {
		if ($null -ne $Node.Pipeline -and $Node.Pipeline.Extent.Text -notmatch $Plain) { Add-Node $Node.Pipeline '$null' 'return' $Context }
	}
	Add-Conditions $Node $Context
	Add-OperatorMutants $Node $Context
	Add-LiteralMutants $Node $Context
	if (-not $Inside.ContainsKey($Node)) { return }
	$Block = $Node -is [Management.Automation.Language.StatementBlockAst] -or $Node -is [Management.Automation.Language.NamedBlockAst]
	foreach ($Child in $Inside[$Node]) {
		$Inner = $Context
		if ($Block -and $Child -is [Management.Automation.Language.StatementAst]) {
			$Inner = @{ Statement = $Child.Extent.StartOffset; Logging = $Context.Logging; Bound = $Context.Bound }
			$Places.Add($Child.Extent.StartOffset)
			Add-StatementMutants $Child $Inner
		}
		Read-Node $Child $Inner
	}
}

Read-Node $Read.tree @{ Statement = 0; Logging = $false; Bound = [Collections.Generic.HashSet[string]]::new() }
# A statement is named by its rank among those of the source.
$Places.Sort()
foreach ($Mutant in $Mutants) { $Mutant.statement = [Math]::Max(0, $Places.BinarySearch($Mutant.statement)) }
$Sorted = @($Mutants | Sort-Object -Stable { $_.start }, { - $_.end })
ConvertTo-Json -Compress -Depth 4 -InputObject ([ordered]@{ mutants = $Sorted; statements = @($Places | ForEach-Object { $_ + $Shift }) })
