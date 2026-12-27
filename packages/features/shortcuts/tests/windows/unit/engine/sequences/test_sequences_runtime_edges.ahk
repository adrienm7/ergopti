; tests/unit/shortcuts/engine/sequences/test_sequences_runtime_edges.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Runtime Edges (Windows)
; DESCRIPTION:
; What a stop takes down while a sequence waits, what arrives after it, which
; settings are honored while waiting, and what the two keyboard hooks receive
; from real key events.
; ==============================================================================

#Requires AutoHotkey v2.0

_SQRE_Stop() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map("next_key_timeout_ms", 60000, "hint_delay_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_SQRD_Press(World, "Ctrl+K")
		_ShortcutSequencesShowHints(Runtime)
		Capture := Runtime["capture"]
		ShortcutSequencesStop()
		AssertFalse(Runtime["engine"].Waiting(), "the sequence is canceled")
		AssertFalse(Capture.InProgress, "the keys are no longer captured")
		AssertFalse(Runtime["hints_shown"])
		AssertEqual("", _SQRD_Tooltip(), "the list is taken down")
		_ShortcutSequencesWatchRelease("primary_k")
		_SQRW_Up("LShift")
		_SQRW_Down("LShift")
		_ShortcutSequencesOnPointer()
		AssertEqual("", Runtime["modifier_down"], "nothing is watched after a stop")
	}
}
Test("shortcut sequences: stop cancels a waiting sequence (sequences-edges)", _SQRE_Stop)

_SQRE_Refusal() {
	_SQRW_With(Map("double-secondary_k", "none_such"), Map(), Body)
	Body(World) {
		AssertFalse(InStr(World["log"], "bind():"), "a step with no chord is not offered to the registrar")
		AssertEqual("", ShortcutSequencesPathLabel([]))
		AssertEqual(t("shortcut_sequences.leader_unset"), ShortcutSequencesPathLabel(["leader"]))
		Where := ""
		try _ShortcutSequencesOptions(Map(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Map("hint_delay_ms", -1)))
		catch as Err
			Where := Err.What
		AssertContains(Where, "Timing", "the refusal names the timing reader")
	}
}
Test("shortcut sequences: a refusal names what refused (sequences-edges)", _SQRE_Refusal)

; The action is told which sequence ran it, for the value saved for that binding.
_SQRE_BindingId() {
	global GESTURE_ACTIONS
	Had := GESTURE_ACTIONS.Has("left_click_toggle")
	if Had
		Saved := GESTURE_ACTIONS["left_click_toggle"]
	Seen := []
	try {
		GESTURE_ACTIONS["left_click_toggle"] := {Fn: (BindingId) => Seen.Push(BindingId)}
		_SQRW_With(Map("double-primary_k", "left_click_toggle"), Map("double_tap_window_ms", 60000), Body)
	} finally {
		if Had
			GESTURE_ACTIONS["left_click_toggle"] := Saved
		else
			GESTURE_ACTIONS.Delete("left_click_toggle")
	}
	Body(World) {
		_SQRD_Press(World, "Ctrl+K"), _SQRD_Press(World, "Ctrl+K")
		AssertTrue(_SQRD_Until(() => Seen.Length > 0), "the action runs")
		AssertEqual("sequence__double-primary_k", Seen[1])
	}
}
Test("shortcut sequences: the action is told its sequence (sequences-edges)", _SQRE_BindingId)

_SQRE_HintsOff() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"),
		Map("show_hints", false, "hint_delay_ms", 0, "next_key_timeout_ms", 60000), Body)
	Body(World) {
		; A timer armed by an earlier runtime carries a low generation: leave them behind.
		World["runtime"]["generation"] := A_TickCount
		_SQRD_Press(World, "Ctrl+K")
		Sleep(80) ; host-bound: a hint timer armed by mistake needs time and a message turn to show
		AssertFalse(World["runtime"]["hints_shown"], "hints switched off stay off while waiting")
	}
}
Test("shortcut sequences: hints switched off are not shown (sequences-edges)", _SQRE_HintsOff)

; A decision made while no list is up leaves a tooltip of someone else alone.
_SQRE_OtherTooltip() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map(), Body)
	Body(World) {
		TooltipShow("another feature")
		try {
			_ShortcutSequencesApply(World["runtime"], Map())
			AssertEqual("another feature", _SQRD_Tooltip())
		} finally TooltipHide("test", true)
	}
}
Test("shortcut sequences: only its own list is hidden (sequences-edges)", _SQRE_OtherTooltip)

_SQRE_NewCapture() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map("next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_ShortcutSequencesStartCapture(Runtime)
		Runtime["held"]["vk53sc1f"] := true
		_ShortcutSequencesStopCapture(Runtime)
		_ShortcutSequencesStartCapture(Runtime)
		AssertEqual(0, Runtime["held"].Count, "a key whose release was missed is not held in the next capture")
	}
}
Test("shortcut sequences: a new capture holds no key (sequences-edges)", _SQRE_NewCapture)





; ======================================
; ======================================
; ======= 1/ Modifier edge cases =======
; ======================================
; ======================================

_SQRE_Modifiers() {
	_SQRW_With(Map("double-shift", "none_such", "release-left_ctrl-left_shift", "pair_run"),
		Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		Counted() => Runtime["engine"].Counter.Count
		_SQRW_Down("LShift")
		_SQRW_Paused(() => _SQRW_Up("LShift"))
		AssertEqual(0, Counted(), "a release while paused is no tap")
		_SQRW_Down("LShift")
		_SQRW_Paused(() => _SQRW_Down("T"))
		_SQRW_Up("T"), _SQRW_Up("LShift")
		AssertEqual(0, Counted(), "a modifier something was typed under while paused is no tap")
		_SQRW_Down("LControl"), _SQRW_Up("LShift")
		AssertEqual(0, Counted(), "the release of a key never seen down is no tap")
		_SQRW_Up("LControl")
		; The left Ctrl AltGr fakes is no key: the chord under it stands.
		Log := UpdaterLog_Of(() => (_SQRW_Down("LControl"), _SQRW_Down("LShift"), _SQRW_Down("AltGrCtrl"),
			_SQRW_Up("LShift"), _SQRW_Up("LControl")))
		AssertEqual(1, _SQRW_Fired(Log, "pair_run"))
		; « Y » has an odd scan code, without the flag of AltGr's fake Ctrl.
		Log := UpdaterLog_Of(() => (_SQRW_Down("LControl"), _SQRW_Down("LShift"),
			_ShortcutSequencesOnWatchDown("", 0x59, 0x15), _ShortcutSequencesOnWatchUp("", 0x59, 0x15),
			_SQRW_Up("LShift"), _SQRW_Up("LControl")))
		AssertEqual(0, _SQRW_Fired(Log, "pair_run"), "any typed key spoils the chord")
	}
}
Test("shortcut sequences: pauses, missed presses and AltGr are no taps (sequences-edges)", _SQRE_Modifiers)





; ==================================
; ==================================
; ======= 2/ Real key events =======
; ==================================
; ==================================

; Sends real events above the level both hooks ignore.
_SQRE_Send(Keys) {
	Level := A_SendLevel
	SendLevel(2)
	try SendEvent(Keys)
	finally SendLevel(Level)
}

_SQRE_WatcherHears() {
	_SQRW_With(Map("double-shift", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Engine := World["runtime"]["engine"]
		_SQRE_Send("{LShift down}{LShift up}")
		AssertTrue(_SQRD_Until(() => Engine.Counter.Count == 1), "a tap reaches the watcher")
		AssertEqual("shift", Engine.Counter.Id)
	}
}
Test("shortcut sequences: the watcher hears a real modifier tap (sequences-hooks)", _SQRE_WatcherHears)

_SQRE_CaptureHears() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map("next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_SQRD_Press(World, "Ctrl+K")
		try {
			_SQRE_Send("{LShift down}")
			Sleep(100) ; host-bound: the injected key has to travel the system input queue
			AssertTrue(GetKeyState("LShift"), "a modifier is not kept from the applications")
		} finally _SQRE_Send("{LShift up}")
		AssertTrue(Runtime["engine"].Waiting())
		_SQRE_Send("z")
		AssertTrue(_SQRD_Until(() => !Runtime["engine"].Waiting()), "the next key reaches the sequence")
	}
}
Test("shortcut sequences: the capture receives a real key (sequences-hooks)", _SQRE_CaptureHears)
