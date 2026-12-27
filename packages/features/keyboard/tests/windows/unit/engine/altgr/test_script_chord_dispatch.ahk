; tests/unit/keyboard/engine/altgr/test_script_chord_dispatch.ahk

; ==============================================================================
; MODULE: Script AltGr Chords, From The Key To The Action
; DESCRIPTION:
; What one script chord (AltGr+Enter, Backspace, Delete, Escape) does with a
; press: it runs its slot's action when AltGr and the chord's key are really
; held, gives the key back to the application when they are not, and answers a
; second press only after its debounce. The keyboard, the action and the native
; registration are answered by the test, so nothing is sent or registered.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Keys and action =======
; ==================================
; ==================================

; A slot no other call used: the debounce remembers every slot it has seen.
_SCDI_Slot() {
	static Sequence := 0
	Sequence += 1
	return "script_chord_dispatch_" . A_TickCount . "_" . Sequence
}

; Runs Body while exactly the keys of Held ("SC01C RAlt") are physically down.
_SCDI_With(Held, Calls, Body) {
	IsDown := (Key, Mode := "") => Mode == "P" && InStr(" " . Held . " ", " " . Key . " ") > 0
	return _HUI_With([
		[GetKeyState, IsDown],
		[SendFinalResult, _HUI_Note(Calls, "send", true)],
		[RunScriptShortcutAction, _HUI_Note(Calls, "run")],
		[ResetScriptComboKeys, _HUI_Note(Calls, "reset")]], Body)
}

_SCDI_OnFamily(Kana, Body) {
	Saved := _TestSetAltGrFamily(Kana)
	try return Body.Call()
	finally _TestRestoreAltGrFamily(Saved)
}

; [Kana family, physically held keys, whether the chord is a real one]
_SCDI_Cases() => [
	[false, "SC01C RAlt", true],
	[false, "SC01C SC138", true],
	[false, "SC01C RAlt SC138", true],
	[false, "SC01C", false],
	[false, "RAlt SC138", false],
	[false, "", false],
	[true, "SC01C SC138", true],
	[true, "SC01C RAlt", false],
	[true, "SC01C", false],
	[true, "SC138", false],
]

_SCDI_Press(Kana, Held, IsChord) {
	Calls := [], Slot := _SCDI_Slot()
	_SCDI_OnFamily(Kana, () => _SCDI_With(Held, Calls,
		() => _ScriptAltGrDispatch("SC01C", Slot, "{Enter}", "SC138 & SC01C")))
	AssertEqual(IsChord ? "run:" . Slot . " reset:SC01C" : "send:{Enter}", _HUI_Join(Calls, " "),
		(Kana ? "Kana-style" : "right Alt") . " AltGr, held: " . Held)
}

_SCDI_EveryPress() {
	for Row in _SCDI_Cases()
		_SCDI_Press(Row*)
}
Test("script chords: a held chord runs its action, any other press gives the key back", _SCDI_EveryPress)

_SCDI_FamilyNotDecidedYet() {
	global _ALTGR_KANA_FIXUP
	Saved := IsSet(_ALTGR_KANA_FIXUP) ? _ALTGR_KANA_FIXUP : unset
	Calls := [], Slot := _SCDI_Slot()
	try {
		_ALTGR_KANA_FIXUP := unset
		_SCDI_With("SC01C RAlt", Calls, () => _ScriptAltGrDispatch("SC01C", Slot, "{Enter}"))
	} finally _ALTGR_KANA_FIXUP := IsSet(Saved) ? Saved : unset
	AssertEqual("run:" . Slot . " reset:SC01C", _HUI_Join(Calls, " "))
}
Test("script chords: before the AltGr family is decided, right Alt completes a chord", _SCDI_FamilyNotDecidedYet)





; ===============================
; ===============================
; ======= 2/ The debounce =======
; ===============================
; ===============================

; Waits for the first tick at least Wait ms after Slot's press and says whether
; the second press was dropped, or "" when the first press has no exact tick.
_SCDI_SecondPress(Wait) {
	Slot := _SCDI_Slot()
	Pressed := A_TickCount
	First := _ScriptAltGrChordDebounce(Slot)
	if A_TickCount != Pressed
		return ""
	AssertFalse(First, "the first press of a slot is never dropped")
	while A_TickCount - Pressed < Wait
		continue
	return _ScriptAltGrChordDebounce(Slot)
}

_SCDI_WindowEnds() {
	Measured := 0
	loop 60 {
		Dropped := _SCDI_SecondPress(80)
		if Dropped == ""
			continue
		AssertFalse(Dropped, "a press 80 ms after the last one is a new press")
		if ++Measured == 5
			return
	}
	Assert(Measured > 0, "the host never ran a press inside one tick")
}
Test("script chords: a chord answers again 80 ms after its last press", _SCDI_WindowEnds)





; ===================================
; ===================================
; ======= 3/ The registration =======
; ===================================
; ===================================

; Runs Body before any chord is registered, with the driver's four slots.
_SCDI_Unregistered(Body) {
	global _ScriptAltGrChordRows, SCRIPT_SHORTCUT_SLOTS, SCRIPT_SHORTCUT_SCAN_CODES, SCRIPT_SHORTCUT_FALLBACKS
	Rows := _ScriptAltGrChordRows
	Slots := IsSet(SCRIPT_SHORTCUT_SLOTS) ? SCRIPT_SHORTCUT_SLOTS : unset
	Codes := IsSet(SCRIPT_SHORTCUT_SCAN_CODES) ? SCRIPT_SHORTCUT_SCAN_CODES : unset
	Fallbacks := IsSet(SCRIPT_SHORTCUT_FALLBACKS) ? SCRIPT_SHORTCUT_FALLBACKS : unset
	_ScriptAltGrChordRows := []
	SCRIPT_SHORTCUT_SLOTS := [_SCDI_Slot(), _SCDI_Slot()]
	SCRIPT_SHORTCUT_SCAN_CODES := Map(SCRIPT_SHORTCUT_SLOTS[1], "SC01C", SCRIPT_SHORTCUT_SLOTS[2], "SC001")
	SCRIPT_SHORTCUT_FALLBACKS := Map(SCRIPT_SHORTCUT_SLOTS[1], "{Enter}", SCRIPT_SHORTCUT_SLOTS[2], "{Escape}")
	try return Body.Call()
	finally {
		_ScriptAltGrChordRows := Rows
		SCRIPT_SHORTCUT_SLOTS := IsSet(Slots) ? Slots : unset
		SCRIPT_SHORTCUT_SCAN_CODES := IsSet(Codes) ? Codes : unset
		SCRIPT_SHORTCUT_FALLBACKS := IsSet(Fallbacks) ? Fallbacks : unset
	}
}

_SCDI_RegistersEveryChordOnce() {
	global _ScriptAltGrChordRows, SCRIPT_SHORTCUT_SLOTS
	Bound := []
	_HUI_With([[ReloadTakeOver_BindExempt, (Row*) => Bound.Push(Row)]], _RegisterScriptAltGrHotkeys)
	Names := []
	for Row in Bound {
		Names.Push(Row[1])
		AssertEqual("I3", Row[3], Row[1] . " hears the driver's own keys sent at level 3 or more only")
		AssertTrue(Row[4] == _ScriptAltGrChordRows[A_Index]["criterion"], Row[1] . " is gated by its own criterion")
	}
	AssertEqual("SC138 & SC01C|$SC01C|$*SC01C|SC138 & SC001|$SC001|$*SC001", _HUI_Join(Names))
	; The last row is the paused Escape chord: its press runs Escape's slot.
	Calls := []
	_SCDI_OnFamily(false, () => _SCDI_With("SC001 RAlt", Calls, () => Bound[6][2].Call("$*SC001")))
	AssertEqual("run:" . SCRIPT_SHORTCUT_SLOTS[2] . " reset:SC001", _HUI_Join(Calls, " "))
	; Enter's chord without AltGr gives Enter back.
	Calls := []
	_SCDI_OnFamily(false, () => _SCDI_With("SC01C", Calls, () => Bound[1][2].Call("SC138 & SC01C")))
	AssertEqual("send:{Enter}", _HUI_Join(Calls, " "))
	Again := ""
	try _RegisterScriptAltGrHotkeys()
	catch Error as Refusal
		Again := Refusal.Message
	AssertContains(Again, "already registered", "a second registration must say what is wrong")
	AssertEqual(6, Bound.Length, "a refused registration binds nothing")
}
Test("script chords: the boot registers each chord of each slot once, under its own criterion",
	_SCDI_Unregistered.Bind(_SCDI_RegistersEveryChordOnce))
