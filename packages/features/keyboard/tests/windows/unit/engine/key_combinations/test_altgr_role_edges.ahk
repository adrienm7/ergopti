; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_altgr_role_edges.ahk

; ==============================================================================
; MODULE: AltGr Role Edges
; DESCRIPTION:
; Two AltGr configurations the owner matrix leaves out: a tap-hold the user
; switched off keeps its rows in tap_hold.toml, and those rows must no longer
; decide what the key is; a hold that names no known modifier must be reported
; under the AltGr row, the only trace a hand-edited file leaves.
; ==============================================================================

#Requires AutoHotkey v2.0

; Entry as the alt_gr tap-hold: whether the key is AltGr, and its hold.
_AGRE_Read(Entry) {
	global TapHold
	Saved := TapHold
	TapHold := Map("keys", Map("alt_gr", Entry), "layers", Map())
	try return { IsAltGr: AltGrKeyIsAltGr(), Hold: _AltGrHoldModKey() }
	finally TapHold := Saved
}

_AGRE_SwitchedOffIsPlainAltGr() {
	for Hold in ["ctrl", "shift+ctrl"] {
		Entry := Map("tap_action", "tab", "hold_modifier", Hold, "time_activation_seconds", 0.2)
		AssertFalse(_AGRE_Read(Entry).IsAltGr, "held as " . Hold . ", the key is not AltGr")
		Entry["enabled"] := 0
		AssertTrue(_AGRE_Read(Entry).IsAltGr, "switched off, the hold " . Hold . " no longer counts")
	}
}
Test("altgr role: a switched-off tap-hold leaves the key AltGr whatever its hold says", _AGRE_SwitchedOffIsPlainAltGr)

_AGRE_UnknownHoldNamesItsRow() {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Held := _AGRE_Read(Map("tap_action", "tab", "hold_modifier", "contrl_agre")).Hold
	finally LoggerClearTestSink()
	AssertEqual("", Held, "an unknown modifier holds nothing")
	Named := false
	for Line in Lines
		Named := Named || (InStr(Line, "'contrl_agre'") && InStr(Line, "'alt_gr'"))
	AssertTrue(Named, "the warning names the value and the alt_gr row")
}
Test("altgr role: an unknown hold is reported under the AltGr row", _AGRE_UnknownHoldNamesItsRow)
