; tests/fixtures/core/text/toml_exact_body.ahk

; ==============================================================================
; MODULE: TOML Texts Read Without Their Shortcuts
; DESCRIPTION:
; Plays toml_reading_body.ahk with an engine that gives up on the whole lines and
; the whole member lists it is asked to match, as it does past its limits: the
; lexer reads every character. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
_TOML_DocumentSimpleMemberPatterns.DefineProp("Call", {call: (*) => TooLong()})
class TooLong {
	List => this.GiveUp()
	Record => this.GiveUp()
	GiveUp() {
		throw Error("the engine gave up")
	}
}
#Include toml_reading_body.ahk
