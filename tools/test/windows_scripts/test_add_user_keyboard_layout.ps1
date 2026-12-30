# tools/test/windows_scripts/test_add_user_keyboard_layout.ps1

# ==============================================================================
# MODULE: The Layout in the User's Language List, Over a List in Memory
# DESCRIPTION:
# What add_user_keyboard_layout.ps1 leaves in the user's languages and what it
# answers: under a language they have, under one they lack, twice, and refused.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
$Script = Get-RepoPath 'ergoptia.windows' 'vendor', 'keyboard_layout', 'add_user_keyboard_layout.ps1'

Add-Type -TypeDefinition @'
using System.Collections.Generic;
public class UserLanguage {
	public string LanguageTag;
	public List<string> InputMethodTips = new List<string>();
	public UserLanguage(string tag, params string[] tips) { LanguageTag = tag; InputMethodTips.AddRange(tips); }
}
// Windows gives a language it adds its own keyboard, and ignores one it does not know.
public class UserLanguages : List<UserLanguage> {
	public void Add(string tag) { if (tag != "xx-XX") Add(new UserLanguage(tag, "040C:0000040C")); }
}
'@

function Get-WinUserLanguageList { return ,$World.Languages }
function Set-WinUserLanguageList($LanguageList, [switch]$Force) {
	# Without it, Windows asks somebody who is not there.
	if (-not $Force) { throw 'Windows waits for an answer.' }
	# As the real cmdlet: an error the caller stops at only if it chose to.
	if ($World.Refusal) { Write-Error $World.Refusal; return }
	$World.Saved = @($LanguageList | ForEach-Object { $_.LanguageTag + '=' + ($_.InputMethodTips -join ',') })
}

<#
.SYNOPSIS
Runs the script for a user who has these languages.
#>
function Add-Layout([object[]]$Languages, [string]$Locale = 'fr-FR', [string]$Refusal = '') {
	$World.Languages = [UserLanguages]::new()
	foreach ($Language in $Languages) { $World.Languages.Add([UserLanguage]$Language) }
	$World.Refusal = $Refusal
	$World.Saved = $null
	$Outcome = Join-Path $World.Folder 'outcome.json'
	# The preference the package leaves the script.
	$ErrorActionPreference = 'Continue'
	Set-StrictMode -Off
	$Printed = & $Script -Klid 'a000040c' -LanguageId '040c' -LocaleName $Locale -ResultPath $Outcome
	Assert-Equal $Printed $null 'what the script prints'
	$Code = $LASTEXITCODE
	# A byte order mark would reach the package's reader as a character.
	Assert-Equal ([IO.File]::ReadAllBytes($Outcome)[0]) ([byte][char]'{') 'the first byte of the outcome'
	return "$Code $([IO.File]::ReadAllText($Outcome))"
}

Test-Case 'the layout joins those of a language the user has' {
	$English = [UserLanguage]::new('en-US', '0409:00000409')
	$French = [UserLanguage]::new('FR-fr', '040C:0000040C')
	Assert-Equal (Add-Layout @($English, $French)) '0 {"status":"added","message":""}'
	Assert-Equal $World.Saved @('en-US=0409:00000409', 'FR-fr=040C:0000040C,040C:A000040C') 'the languages'
}

Test-Case 'a language the user lacks comes with this layout alone' {
	Assert-Equal (Add-Layout @([UserLanguage]::new('en-US', '0409:00000409'))) '0 {"status":"added","message":""}'
	Assert-Equal $World.Saved @('en-US=0409:00000409', 'fr-FR=040C:A000040C') 'the languages'
}

Test-Case 'a layout already listed is left as it is' {
	$French = [UserLanguage]::new('fr-FR', '040C:0000040C', '040c:a000040c')
	Assert-Equal (Add-Layout @($French)) '0 {"status":"already_listed","message":""}'
	Assert-Equal $World.Saved $null 'nothing was written'
}

Test-Case 'the first of two entries of a language receives it' {
	$First = [UserLanguage]::new('fr-FR', 'one')
	$Second = [UserLanguage]::new('fr-FR', '040C:A000040C')
	Assert-Equal (Add-Layout @($First, $Second)) '0 {"status":"added","message":""}'
	Assert-Equal $World.Saved @('fr-FR=one,040C:A000040C', 'fr-FR=040C:A000040C') 'the languages'
}

Test-Case 'a language Windows does not know is named' {
	Assert-Equal (Add-Layout @([UserLanguage]::new('en-US')) 'xx-XX') '1 {"status":"failed","message":"Windows does not know the language xx-XX."}'
	Assert-Equal $World.Saved $null 'nothing was written'
}

Test-Case 'a list Windows refuses is a failure' {
	Assert-Equal (Add-Layout @([UserLanguage]::new('fr-FR')) 'fr-FR' 'Refused.') '1 {"status":"failed","message":"Refused."}'
}

Test-Case 'a list of another shape is a failure, not a language to add' {
	function Get-WinUserLanguageList { return [pscustomobject]@{ Tag = 'fr-FR' } }
	Assert-Equal (Add-Layout @()) '1 {"status":"failed","message":"The property ''LanguageTag'' cannot be found on this object. Verify that the property exists."}'
}

Complete-Test
