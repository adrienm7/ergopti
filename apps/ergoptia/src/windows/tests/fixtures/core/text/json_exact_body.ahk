; tests/fixtures/core/text/json_exact_body.ahk

; ==============================================================================
; MODULE: JSON Texts Read Without Their Shortcuts
; DESCRIPTION:
; Plays json_reading_body.ahk with an engine that gives up on every anchored
; match, as it does past its limits: each reader is left with its exact walk.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include json_reading_body.ahk

; Stands in for the built-in function; « ~= » still asks the engine itself.
RegExMatch(Text, Pattern, &Match := 0, Start := 1) {
	; A key alone is one class without a choice, which no limit stops: it is only not found.
	if Pattern ~= "^\\G.*:\[[^\]]*\]\*\+$"
		return 0
	if SubStr(Pattern, 1, 2) == "\G"
		throw Error("the engine gave up")
	return SubStr(Text, Start) ~= Pattern ? Start - 1 + (SubStr(Text, Start) ~= Pattern) : 0
}
