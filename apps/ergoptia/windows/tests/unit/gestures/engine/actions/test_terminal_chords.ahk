; tests/unit/gestures/engine/actions/test_terminal_chords.ahk

; ==============================================================================
; MODULE: Terminal Chords
; DESCRIPTION:
; Copy, Cut and Paste by the focused window (terminal-copy-never-interrupts): a
; terminal gets its own keys, never Ctrl+C, and every other window the ordinary
; ones. The window is a fixture receipt; no key is sent.
; ==============================================================================

#Requires AutoHotkey v2.0

_TCH_Host(Exe, Class := "fixture", Valid := true) => Map("Valid", Valid, "Exe", Exe, "Class", Class, "Title", "")

; One chord as « Ctrl+Shift+c », with a star when a terminal takes it.
_TCH_Chord(ActionId, Host) {
	Rows := GestureEmitActionsData()
	Chord := TerminalChordFor(ActionId, Rows[ActionId], Host)
	Text := ""
	for _, Modifier in Chord.Mods
		Text .= Modifier . "+"
	return Text . Chord.Key . (Chord.Terminal ? "*" : "")
}

_TCH_EachWindowGetsItsKeys() {
	for _, Case in [
		["notepad.exe", "Ctrl+c", "Ctrl+x", "Ctrl+v"],
		["WindowsTerminal.exe", "Ctrl+Insert*", "Ctrl+Insert*", "Shift+Insert*"],
		["mintty.exe", "Ctrl+Insert*", "Ctrl+Insert*", "Shift+Insert*"],
		["alacritty.exe", "Ctrl+Shift+c*", "Ctrl+Shift+c*", "Ctrl+Shift+v*"],
	] {
		Host := _TCH_Host(Case[1])
		AssertEqual(Case[2], _TCH_Chord("copy", Host), Case[1] . " copy")
		AssertEqual(Case[3], _TCH_Chord("cut", Host), Case[1] . " cut")
		AssertEqual(Case[4], _TCH_Chord("paste", Host), Case[1] . " paste")
	}
}
Test("terminal chords: each window gets its own keys (terminal-copy-never-interrupts)", _TCH_EachWindowGetsItsKeys)

_TCH_ConsoleIsKnownByItsClass() {
	Host := _TCH_Host("python.exe", "ConsoleWindowClass")
	AssertEqual("Ctrl+Insert*", _TCH_Chord("copy", Host), "a console answers for the program it runs")
	AssertEqual("Ctrl+c", _TCH_Chord("copy", _TCH_Host("python.exe")), "the same program in a window of its own is none")
}
Test("terminal chords: a console is known by its class (terminal-copy-never-interrupts)", _TCH_ConsoleIsKnownByItsClass)

_TCH_NoTerminalGetsCtrlC() {
	global HSE_TERMINAL_INPUT_EXES
	for Exe in HSE_TERMINAL_INPUT_EXES
		AssertTrue(_TCH_Chord("copy", _TCH_Host(Exe)) != "Ctrl+c", Exe)
	AssertEqual("Ctrl+Insert", _TCH_Chord("copy", _TCH_Host("", "", false)), "an unnamed window may be a terminal")
	AssertEqual("Ctrl+v", _TCH_Chord("paste", _TCH_Host("", "", false)))
}
Test("terminal chords: no known or unnamed terminal gets Ctrl+C (terminal-copy-never-interrupts)", _TCH_NoTerminalGetsCtrlC)
