; tests/unit/shortcuts/engine/sequences/test_sequences_listing_rows.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Listing Rows (Windows)
; DESCRIPTION:
; What a listed row carries beside the shared corpus: the default scope, the
; steps this keyboard lacks, the reason a refused row keeps, and a list asked
; without a leader.
; ==============================================================================

#Requires AutoHotkey v2.0

_SQLR_Rows(Bindings, Extra := Map(), Running := true) {
	Options := Map("bindings", Bindings, "driver", "windows")
	for Key, Value in Extra
		Options[Key] := Value
	return ShortcutSequenceListing(Options, Running)
}

_SQLR_Defaults() {
	Rows := _SQLR_Rows([Map("trigger", "double-meta_l", "action", "copy"), Map("trigger", "nonsense", "action", "cut")])
	Row := Rows[1]
	AssertEqual("all", Row["scope"], "no scope is every application")
	AssertEqual(0, Row["apps"].Length)
	AssertFalse(Row["refused"], "a chord the system reserves is only a warning")
	AssertTrue(Row["enabled"])
	AssertEqual("", Row["other"])
	AssertEqual(2, Row["count"])
	AssertEqual("l", Row["steps"][1]["key"])
	AssertEqual("win", Row["steps"][1]["modifiers"][1])
	AssertFalse(Row["steps"][1]["physical"])
	Row := Rows[2]
	AssertEqual("", Row["kind"], "an invalid trigger has no kind")
	AssertEqual(0, Row["count"])
	AssertEqual(0, Row["steps"].Length)
	AssertEqual("invalid", Row["refused"])
	AssertFalse(Row["enabled"])
}
Test("shortcut sequences: a listed row carries its defaults (sequence-listing-rows)", _SQLR_Defaults)

_SQLR_Unavailable() {
	Rows := _SQLR_Rows([Map("trigger", "double-secondary_k", "action", "copy"),
		Map("trigger", "double-secondary", "action", "cut"),
		Map("trigger", "double-secondary_j", "action", "paste")], Map("slots", ["secondary_j"]))
	for Index in [1, 2] {
		AssertEqual(ShortcutSequencesData().NoModifierReason, Rows[Index]["refused"], "Windows has no second Ctrl")
		AssertFalse(Rows[Index]["enabled"])
		AssertEqual(0, Rows[Index]["steps"][1]["modifiers"].Length)
	}
	AssertEqual("slot_taken", Rows[3]["refused"], "the check's reason is kept")
	AssertEqual("secondary_j", Rows[3]["other"])
}
Test("shortcut sequences: a step this keyboard lacks is listed as unavailable (sequence-listing-rows)", _SQLR_Unavailable)

_SQLR_Steps() {
	Rows := _SQLR_Rows([Map("trigger", "release-left_ctrl-left_shift", "action", "copy"),
		Map("trigger", "seq-leader-k", "action", "cut")], Map(), false)
	Step := Rows[1]["steps"][2]
	AssertEqual("left_shift", Step["key"], "a released key is named by its position")
	AssertEqual("left_shift", Step["step"])
	AssertTrue(Step["physical"])
	AssertEqual(0, Step["modifiers"].Length)
	AssertFalse(Rows[1]["enabled"], "nothing is enabled while the driver runs no shortcut")
	AssertEqual("leader", Rows[2]["steps"][1]["step"], "without a leader the token stays")
	AssertEqual("", Rows[2]["steps"][1]["key"])
	AssertEqual("no_leader", Rows[2]["refused"])
}
Test("shortcut sequences: released keys and a missing leader are listed as they are (sequence-listing-rows)", _SQLR_Steps)





; =============================================
; =============================================
; ======= 1/ The system's layout switch =======
; =============================================
; =============================================

_SQLR_Pairs() {
	Pairs := LayoutSwitchPairs("ctrl_shift")
	AssertEqual(2, Pairs.Length)
	AssertEqual("left_ctrl+left_shift", Pairs[1][1] . "+" . Pairs[1][2])
	AssertEqual("left_ctrl+right_shift", Pairs[2][1] . "+" . Pairs[2][2])
	AssertEqual(0, LayoutSwitchPairs("").Length)
	AssertTrue(LayoutSwitchUsesPair("ctrl_shift", ["left_ctrl", "right_shift"]))
	AssertFalse(LayoutSwitchUsesPair("ctrl_shift", ["left_ctrl", "left_alt"]), "the first key alone is not enough")
	AssertFalse(LayoutSwitchUsesPair("ctrl_shift", ["left_alt", "left_shift"]), "nor the second")
}
Test("shortcut sequences: the layout switch uses left Ctrl with either Shift (layout-switch)", _SQLR_Pairs)

; The registry is read by default, from a key of this test's own here.
_SQLR_Registry() {
	global LAYOUT_SWITCH_REGISTRY_KEY, SHORTCUT_SEQUENCES_RUNTIME
	SavedKey := LAYOUT_SWITCH_REGISTRY_KEY, SavedRuntime := SHORTCUT_SEQUENCES_RUNTIME
	LAYOUT_SWITCH_REGISTRY_KEY := "HKCU\Software\ErgoptiTest_layout_switch_" . DllCall("GetCurrentProcessId", "UInt")
	try {
		AssertEqual("", LayoutSwitchHotkey(), "no key, no hotkey")
		RegWrite("2", "REG_SZ", LAYOUT_SWITCH_REGISTRY_KEY, "Language Hotkey")
		AssertEqual("ctrl_shift", LayoutSwitchHotkey())
		SHORTCUT_SEQUENCES_RUNTIME := ""
		AssertFalse(ShortcutSequencesMeetLayoutSwitch(), "nothing runs, nothing meets")
	} finally {
		try RegDeleteKey(LAYOUT_SWITCH_REGISTRY_KEY)
		LAYOUT_SWITCH_REGISTRY_KEY := SavedKey
		SHORTCUT_SEQUENCES_RUNTIME := SavedRuntime
	}
}
Test("shortcut sequences: the layout switch is read from the registry (layout-switch)", _SQLR_Registry)





; =================================
; =================================
; ======= 2/ The recognizer =======
; =================================
; =================================

_SQLR_Refused(Pairs, PressMaxMs) {
	try ReleaseChord(Pairs, PressMaxMs)
	catch as Err
		return Type(Err) . " " . Err.What . ": " . Err.Message
	return "accepted"
}

_SQLR_Recognizer() {
	AssertEqual("TypeError ReleaseChord.Prototype.__New: release chord: the bound pairs are required", _SQLR_Refused("", 100))
	for Given in [0, 1.5]
		AssertEqual("ValueError ReleaseChord.Prototype.__New: release chord: PressMaxMs must be positive", _SQLR_Refused([], Given), String(Given))
	AssertEqual("accepted", _SQLR_Refused([], 1), "one millisecond is a duration")
	Chord := ReleaseChord([["a", "b"]], 100)
	AssertEqual("", Chord.Up("a", 0), "a key that never went down completes nothing")
	Chord.Down("a", 0), Chord.Down("b", 10)
	AssertEqual("", Chord.Up("a", 100), "one key is still down")
	AssertEqual("a", Chord.Up("b", 110)[1], "each held no longer than the limit")
	Chord.Down("a", 200), Chord.Down("b", 210), Chord.Up("a", 301)
	AssertEqual("", Chord.Up("b", 302), "one millisecond too long")
}
Test("release chord: the recognizer refuses bad settings and keeps its limit (release-chord)", _SQLR_Recognizer)
