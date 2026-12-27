; tests/unit/shortcuts/engine/sequences/test_sequences_modifier_watch.ahk

; ==============================================================================
; MODULE: Lone Modifier Taps and Released Pairs (Windows)
; DESCRIPTION:
; What the key watcher makes of each modifier: a lone tap of its role, a tap the
; tap-hold claims, a key that ends a run, and two modifiers let go together.
; ==============================================================================

#Requires AutoHotkey v2.0

_SQRM_Taps() {
	_SQRW_With(Map("double-shift", "shift_run", "double-primary", "primary_run", "double-alt", "alt_run",
		"double-meta", "meta_run"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		for Name, ActionId in Map("LShift", "shift_run", "RShift", "shift_run", "LControl", "primary_run",
				"RControl", "primary_run", "LAlt", "alt_run", "LWin", "meta_run", "RWin", "meta_run") {
			Key := Name
			Log := UpdaterLog_Of(() => (_SQRW_Tap(Key), _SQRW_Tap(Key)))
			AssertEqual(1, _SQRW_Fired(Log, ActionId), "a double tap of " . Name)
		}
		Log := UpdaterLog_Of(() => (_SQRW_Tap("RAlt"), _SQRW_Tap("RAlt"), _SQRW_Tap("AltGrCtrl"), _SQRW_Tap("AltGrCtrl")))
		AssertEqual(0, _SQRW_Fired(Log, "alt_run"), "Right Alt is AltGr")
		AssertEqual(0, _SQRW_Fired(Log, "primary_run"), "and its fake Ctrl is no tap")
		AssertEqual("", World["runtime"]["modifier_down"])
	}
}
Test("shortcut sequences: each modifier tapped alone is the step of its role (sequences-lone)", _SQRM_Taps)

_SQRM_NotAlone() {
	_SQRW_With(Map("double-shift", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		Counted() => Runtime["engine"].Counter.Count
		_SQRW_Down("LControl"), _SQRW_Tap("LShift"), _SQRW_Up("LControl")
		AssertEqual(0, Counted(), "a modifier under another one is not alone")
		_SQRW_Down("LShift"), _SQRW_Down("LControl"), _SQRW_Up("LShift"), _SQRW_Up("LControl")
		AssertEqual(0, Counted(), "nor is one another joins")
		_SQRW_Down("LShift"), _SQRW_Tap("T"), _SQRW_Up("LShift")
		AssertEqual(0, Counted(), "nor one a key was typed under")
		_SQRW_Down("LShift"), _ShortcutSequencesOnPointer(), _SQRW_Up("LShift")
		AssertEqual(0, Counted(), "nor one a click was made under")
		_SQRW_Up("LShift")
		AssertEqual(0, Counted(), "a release of nothing held is no tap")
		Runtime["options"]["modifier_tap_max_ms"] := 30
		_SQRW_Down("LShift"), Sleep(80), _SQRW_Up("LShift")
		AssertEqual(0, Counted(), "held longer than a tap")
		Runtime["options"]["modifier_tap_max_ms"] := 60000
		_SQRW_Tap("LShift")
		AssertEqual(1, Counted())
	}
}
Test("shortcut sequences: a modifier that was not alone is no tap (sequences-lone)", _SQRM_NotAlone)

_SQRM_KeyEndsRun() {
	_SQRW_With(Map("double-shift", "none_such", "double-primary_k", Map("action", "other_run", "swallow", true)),
		Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_SQRW_Tap("LShift"), _SQRW_Tap("T"), _SQRW_Tap("LShift")
		AssertEqual(1, Runtime["engine"].Counter.Count, "a key between two taps starts again")
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		World["sent"].Length := 0
		_SQRW_Down("T")
		AssertEqual("^{k}|", _SQRD_Sent(World), "the swallowed press is given back before the key")
		_SQRW_Up("T")
		AssertEqual("^{k}|", _SQRD_Sent(World))
		; While a sequence captures, its keys are its own.
		Runtime["capture"] := {Stop: (*) => 0}
		_ShortcutSequencesModifierEdge(Runtime, "left_shift", true)
		Runtime["chord"].DownAt.Clear()
		_ShortcutSequencesApply(Runtime, Map())
		AssertEqual("", Runtime["capture"])
	}
}
Test("shortcut sequences: another key ends a run of taps (sequences-lone)", _SQRM_KeyEndsRun)

_SQRM_Claimed() {
	global TapHold
	_SQRW_With(Map("double-primary_k", Map("action", "other_run", "swallow", true), "double-shift", "none_such"),
		Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		TapHold := Map("enabled", true, "keys", Map("left_shift", Map("enabled", true, "tap_action", "copy"),
			"right_shift", Map("enabled", true, "tap_action", "none"),
			"win", Map("enabled", true, "tap_action", "copy")))
		AssertTrue(_ShortcutSequencesTapHoldTaps("LShift"))
		AssertFalse(_ShortcutSequencesTapHoldTaps("RShift"), "a tap of « none » claims nothing")
		AssertTrue(_ShortcutSequencesTapHoldTaps("LWin"))
		AssertFalse(_ShortcutSequencesTapHoldTaps("RWin"), "the right Windows key has no tap-hold")
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		World["sent"].Length := 0
		_SQRW_Tap("LShift")
		AssertEqual("^{k}|", _SQRD_Sent(World), "a claimed tap ends the run like any key")
		AssertEqual(0, Runtime["engine"].Counter.Count)
		_SQRW_Tap("LShift")
		AssertEqual("^{k}|", _SQRD_Sent(World), "with no run it does nothing")
	}
}
Test("shortcut sequences: a tap the tap-hold claims ends the run and is no step (sequences-lone)", _SQRM_Claimed)

_SQRM_ClaimedKeys() {
	global TapHold
	Saved := IsSet(TapHold) ? TapHold : ""
	try {
		for Name, KeyId in Map("LShift", "left_shift", "RShift", "right_shift", "LControl", "left_ctrl",
				"RControl", "right_ctrl", "LAlt", "left_alt", "LWin", "win") {
			TapHold := Map("enabled", true, "keys", Map(KeyId, Map("enabled", true, "tap_action", "copy")))
			AssertTrue(_ShortcutSequencesTapHoldTaps(Name), Name . " is the tap-hold key " . KeyId)
		}
	} finally TapHold := Saved
}
Test("shortcut sequences: each modifier is claimed under its own tap-hold key (sequences-lone)", _SQRM_ClaimedKeys)

_SQRM_CaptureKeepsRun() {
	_SQRW_With(Map("double-primary_k", Map("action", "other_run", "swallow", true)),
		Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		Runtime["capture"] := "mine"
		_SQRW_Down("T")
		AssertEqual("", _SQRD_Sent(World), "while keys are captured the watcher interrupts nothing")
		Runtime["capture"] := ""
	}
}
Test("shortcut sequences: the watcher leaves captured keys to the sequence (sequences-lone)", _SQRM_CaptureKeepsRun)





; =================================
; =================================
; ======= 1/ Released pairs =======
; =================================
; =================================

_SQRM_PhysicalIds() {
	for Name, Id in Map("LShift", "left_shift", "RShift", "right_shift", "LControl", "left_ctrl", "RControl",
			"right_ctrl", "LAlt", "left_alt", "RAlt", "alt_gr", "LWin", "win", "RWin", "right_win", "t", "")
		AssertEqual(Id, _ShortcutSequencesPhysicalId(Name, 0x1D), Name)
	AssertEqual("", _ShortcutSequencesPhysicalId("LControl", 0x21D), "AltGr's fake Ctrl")
	AssertEqual("alt_gr", _ShortcutSequencesPhysicalId("RAlt", 0x238))
}
Test("release chord: every modifier key has its physical id (release-watch)", _SQRM_PhysicalIds)

_SQRM_Pair() {
	_SQRW_With(Map("release-left_ctrl-left_shift", Map("action", "pair_run", "scope", "except", "apps", ["zz.exe"]),
		"release-left_ctrl-right_shift", "other_pair", "double-primary_k", Map("action", "other_run", "swallow", true),
		"seq-primary_j-s", "seq_run"), Map("double_tap_window_ms", 60000, "next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		Gesture(Shift := "LShift") => (_SQRW_Down("LControl"), _SQRW_Down(Shift), _SQRW_Up(Shift), _SQRW_Up("LControl"))
		Log := UpdaterLog_Of(() => Gesture())
		AssertEqual(1, _SQRW_Fired(Log, "pair_run"))
		AssertEqual("", _SQRD_Sent(World), "no layout switch on those keys, nothing typed")
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		Gesture()
		AssertEqual("^{k}|", _SQRD_Sent(World), "the chord gives a swallowed press back first")
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_j", A_TickCount))
		Log := UpdaterLog_Of(() => Gesture())
		AssertEqual(0, _SQRW_Fired(Log, "pair_run"), "nothing runs while a sequence waits")
		AssertTrue(Runtime["engine"].Waiting())
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Cancel())
		World["sent"].Length := 0
		Runtime["layout_switch"] := "ctrl_shift"
		_SQRW_Down("LShift"), _SQRW_Down("RShift")
		AssertEqual("", _SQRD_Sent(World), "two Shifts are no bound pair")
		_SQRW_Down("LControl")
		AssertEqual("{Blind}{" . A_MenuMaskKey . "}|", _SQRD_Sent(World),
			"one key keeps Windows from switching, however many pairs are held")
		_SQRW_Up("RShift"), _SQRW_Up("LShift"), _SQRW_Up("LControl")
		World["sent"].Length := 0
		_SQRW_Down("LControl"), _SQRW_Down("LShift"), _SQRW_Down("LShift")
		AssertEqual("{Blind}{" . A_MenuMaskKey . "}|", _SQRD_Sent(World), "an auto-repeat adds none")
		_SQRW_Up("LShift"), _SQRW_Up("LControl")
		Runtime["layout_switch"] := ""
		_SQRW_Down("LControl"), _SQRW_Down("LShift"), _SQRW_Down("T"), _SQRW_Up("T")
		Log := UpdaterLog_Of(() => (_SQRW_Up("LShift"), _SQRW_Up("LControl")))
		AssertEqual(0, _SQRW_Fired(Log, "pair_run"), "a letter spoils the chord")
		_SQRW_Down("LControl"), _SQRW_Down("LShift"), _ShortcutSequencesOnPointer()
		Log := UpdaterLog_Of(() => (_SQRW_Up("LShift"), _SQRW_Up("LControl")))
		AssertEqual(0, _SQRW_Fired(Log, "pair_run"), "so does a click")
		ShortcutSequencesStop()
		_ShortcutSequencesOnPointer()
		_SQRW_Down("LShift")
		AssertEqual(0, Runtime["chord"].DownAt.Count, "a stopped runtime watches nothing")
	}
}
Test("release chord: two modifiers let go together run their binding (release-watch)", _SQRM_Pair)

; The binding of a pair that applies nowhere here leaves a pending run alone.
_SQRM_OutOfScope() {
	_SQRW_With(Map("release-left_ctrl-left_shift", Map("action", "pair_run", "scope", "only", "apps", ["zz.exe"]),
		"double-primary_k", Map("action", "other_run", "swallow", true)), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		Log := UpdaterLog_Of(() => (_ShortcutSequencesModifierEdge(Runtime, "left_ctrl", true),
			_ShortcutSequencesModifierEdge(Runtime, "left_shift", true),
			_ShortcutSequencesModifierEdge(Runtime, "left_shift", false),
			_ShortcutSequencesModifierEdge(Runtime, "left_ctrl", false)))
		AssertEqual(0, _SQRW_Fired(Log, "pair_run"))
		AssertEqual("", _SQRD_Sent(World), "no binding, no interruption")
	}
}
Test("release chord: a pair bound in another application does nothing here (release-watch)", _SQRM_OutOfScope)

_SQRM_Partner() {
	_SQRW_With(Map("release-left_ctrl-right_shift", "pair_run"), Map(), Body)
	Body(World) {
		Asked := []
		Up := (Name) => (Asked.Push(Name), true)
		for KeyId in ["left_ctrl", "right_shift"]
			AssertFalse(ShortcutSequencesUnderPartner(KeyId, Up), "partner up: " . KeyId)
		AssertEqual("RShift", Asked[1], "left Ctrl asks for the right Shift")
		AssertEqual("LCtrl", Asked[2])
		AssertTrue(ShortcutSequencesUnderPartner("left_ctrl", (*) => false))
		AssertFalse(ShortcutSequencesUnderPartner("left_shift", (*) => false), "that key is in no pair")
		AssertFalse(ShortcutSequencesUnderPartner("left_ctrl"), "nothing is physically held here")
	}
}
Test("release chord: a tap-hold key asks for its partner (release-watch)", _SQRM_Partner)
