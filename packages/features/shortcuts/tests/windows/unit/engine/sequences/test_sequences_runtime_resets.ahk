; tests/unit/shortcuts/engine/sequences/test_sequences_runtime_resets.ahk

; ==============================================================================
; MODULE: What a Pause and an Ended Run Forget (Windows)
; DESCRIPTION:
; A pause and a finished tap leave no modifier taken for a lone one, and a run of
; taps whose window passed leaves nothing for the next key to interrupt.
; ==============================================================================

#Requires AutoHotkey v2.0

_SQRR_Forgotten() {
	_SQRW_With(Map("double-shift", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		for Edge in [_SQRW_Down, _SQRW_Up] {
			_SQRW_Down("LShift")
			AssertTrue(Runtime["modifier_clean"], "a lone press is a candidate tap")
			_SQRR_Paused(Edge, "LShift")
			AssertEqual("", Runtime["modifier_down"], "a pause forgets the held modifier")
			AssertFalse(Runtime["modifier_clean"], "and that it was alone")
		}
		_SQRW_Tap("LShift")
		AssertFalse(Runtime["modifier_clean"], "a finished tap leaves no candidate")
	}
}
_SQRR_Paused(Edge, Name) => _SQRW_Paused(() => Edge.Call(Name))
Test("shortcut sequences: a pause and a finished tap leave no lone candidate (sequences-resets)", _SQRR_Forgotten)

; The count of two waits for a possible third tap; once the window passes it fires.
_SQRR_RunOver() {
	Engine := ShortcutSequenceEngine(Map("double_window_ms", 300, "step_wait_ms", 1500, "unknown", "pass",
		"bindings", [Map("trigger", "double-primary_k", "action", "copy"),
		Map("trigger", "tap3-primary_k", "action", "cut")]))
	Engine.Press("primary_k", 1000)
	Engine.Press("primary_k", 1100)
	AssertEqual("copy", Engine.Tick(1500)["fire"]["action"])
	AssertEqual("", Engine.Counter.Id, "no run is left for the next key to end")
}
Test("shortcut sequences: a fired run of taps leaves no run behind (sequences-resets)", _SQRR_RunOver)
