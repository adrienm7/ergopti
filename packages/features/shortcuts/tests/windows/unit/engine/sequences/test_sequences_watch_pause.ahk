; tests/unit/shortcuts/engine/sequences/test_sequences_watch_pause.ahk

; ==============================================================================
; MODULE: Modifier Watcher Across a Pause (Windows)
; DESCRIPTION:
; A modifier held while the driver is paused, as by the pause shortcut itself,
; is released while nothing is watched: the first tap after the resume counts.
; A sequence that waits when the pause comes ends there.
; Also holds the started runtime the other runtime tests drive: the real start,
; with the keystrokes, the held modifiers and the notices recorded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ The started runtime =======
; ======================================
; ======================================

/**
 * Starts the runtime on these bindings, runs Body(World) and puts everything back.
 * World["sent"] is every batch of keystrokes, World["down"] the modifiers held,
 * World["notes"] the notifications and World["log"] the lines logged.
 * @param {Map} Rows The [shortcuts.sequences] table.
 * @param {Map} Settings The [shortcuts.sequence_settings] table.
 */
_SQRW_With(Rows, Settings, Body) {
	global SHORTCUT_SEQUENCES_RUNTIME, CategoryEnabled, _AHK_SendBatch, _TextSenderKeyIsDown, _NotifierDisplaySink
	global TapHold
	Saved := [SHORTCUT_SEQUENCES_RUNTIME, CategoryEnabled, _AHK_SendBatch, _TextSenderKeyIsDown, _NotifierDisplaySink,
		IsSet(TapHold) ? TapHold : ""]
	Table := Rows.Clone()
	; The shipped release stays out unless a test names it.
	if !Table.Has("release-left_ctrl-left_shift")
		Table["release-left_ctrl-left_shift"] := "none"
	World := Map("sent", [], "down", Map(), "notes", [])
	TasksBefore := _SR_ActiveTasks.Count
	Cache := Map(ConfigKey.SHORTCUTS_SEQUENCES, Table, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Settings)
	try {
		_AHK_SendBatch := (Keys) => World["sent"].Push(Keys)
		_TextSenderKeyIsDown := (Name) => World["down"].Has(Name)
		NotifierSetDisplaySink((Message, Title, Flag) => (World["notes"].Push([Title, Message]), 1))
		TapHold := Map("keys", Map())
		CategoryEnabled := Saved[2].Clone()
		CategoryEnabled["Shortcuts"] := true
		SHORTCUT_SEQUENCES_RUNTIME := ""
		World["log"] := UpdaterLog_Of(() => ShortcutSequencesStart(Cache))
		World["runtime"] := SHORTCUT_SEQUENCES_RUNTIME
		Body.Call(World)
	} finally {
		ShortcutSequencesStop()
		TooltipHide("shortcut_sequences", true)
		SHORTCUT_SEQUENCES_RUNTIME := Saved[1], CategoryEnabled := Saved[2]
		_AHK_SendBatch := Saved[3], _TextSenderKeyIsDown := Saved[4]
		NotifierSetDisplaySink(Saved[5])
		TapHold := Saved[6]
		_SQRW_EndCaretWorker(TasksBefore)
	}
}

; A list shown beside the caret starts the program that finds it, which stays for the next
; one: it ends here, or a later test counts it among the programs it started itself.
_SQRW_EndCaretWorker(TasksBefore) {
	UIASW_Stop()
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while _SR_ActiveTasks.Count > TasksBefore && A_TickCount < Deadline
		Sleep(10)
	AssertEqual(TasksBefore, _SR_ActiveTasks.Count, "a sequence test leaves no program running")
}

; The virtual-key and scan codes of the keys the watcher is shown.
_SQRW_Codes(Name) {
	static Codes := Map("LShift", [0xA0, 0x2A], "RShift", [0xA1, 0x136], "LControl", [0xA2, 0x1D],
		"RControl", [0xA3, 0x11D], "LAlt", [0xA4, 0x38], "RAlt", [0xA5, 0x138], "LWin", [0x5B, 0x15B],
		"RWin", [0x5C, 0x15C], "AltGrCtrl", [0xA2, 0x21D], "T", [0x54, 0x14])
	return Codes[Name]
}

_SQRW_Down(Name) => _ShortcutSequencesOnWatchDown("", _SQRW_Codes(Name)*)
_SQRW_Up(Name) => _ShortcutSequencesOnWatchUp("", _SQRW_Codes(Name)*)
_SQRW_Tap(Name) => (_SQRW_Down(Name), _SQRW_Up(Name))

; The number of actions the log shows fired.
_SQRW_Fired(Log, ActionId) {
	StrReplace(Log, "Shortcut sequence fired its action " . ActionId . ".", , , &Count)
	return Count
}

; Runs Body with the driver paused.
_SQRW_Paused(Body) {
	Was := A_IsSuspended
	Suspend(true)
	try Body.Call()
	finally Suspend(Was)
}





; =========================================
; =========================================
; ======= 2/ A modifier and a pause =======
; =========================================
; =========================================

_SQWP_DoubleTap() {
	_SQRW_With(Map("double-shift", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		; Left Shift goes down, the pause shortcut runs, the key comes up while paused.
		_SQRW_Down("LShift")
		_SQRW_Paused(() => _SQRW_Up("LShift"))
		Log := UpdaterLog_Of(() => (_SQRW_Tap("LShift"), _SQRW_Tap("LShift")))
		AssertEqual(1, _SQRW_Fired(Log, "none_such"), "two taps after the resume are a double tap")
	}
}
Test("shortcut sequences: a modifier held into a pause does not cost the next tap (sequences-pause-modifier)",
	_SQWP_DoubleTap)

_SQWP_Release() {
	_SQRW_With(Map("release-left_ctrl-left_shift", "none_such"), Map(), Body)
	Body(World) {
		_SQRW_Down("LControl")
		_SQRW_Paused(() => _SQRW_Up("LControl"))
		Sleep(2 * World["runtime"]["options"]["modifier_tap_max_ms"])
		Log := UpdaterLog_Of(() => (_SQRW_Down("LControl"), _SQRW_Down("LShift"),
			_SQRW_Up("LShift"), _SQRW_Up("LControl")))
		AssertEqual(1, _SQRW_Fired(Log, "none_such"), "the first pair released after the resume runs")
	}
}
Test("shortcut sequences: a modifier held into a pause does not cost the next release (sequences-pause-modifier)",
	_SQWP_Release)

; Nothing typed while paused is a tap, and a press made then is not one either.
_SQWP_Silent() {
	_SQRW_With(Map("double-shift", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Log := UpdaterLog_Of(() => _SQRW_Paused(() => (_SQRW_Tap("LShift"), _SQRW_Tap("LShift"))))
		AssertEqual(0, _SQRW_Fired(Log, "none_such"), "a paused driver runs nothing")
		AssertEqual("", World["runtime"]["engine"].Counter.Id, "and counts nothing")
		_SQRW_Paused(() => _SQRW_Down("LShift"))
		_SQRW_Up("LShift")
		AssertEqual("", World["runtime"]["engine"].Counter.Id, "a key pressed while paused is no tap once resumed")
	}
}
Test("shortcut sequences: a paused driver counts no lone modifier (sequences-pause-modifier)", _SQWP_Silent)





; =================================================
; =================================================
; ======= 3/ A waiting sequence and a pause =======
; =================================================
; =================================================

; Starts Ctrl+K, S and runs Body(World, Runtime, Capture) once the sequence waits, its list shown.
_SQWP_Waiting(Body) {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map("next_key_timeout_ms", 60000, "hint_delay_ms", 60000), Run)
	Run(World) {
		Runtime := World["runtime"]
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		_ShortcutSequencesShowHints(Runtime)
		AssertTrue(Runtime["capture"].InProgress, "the next key is kept for the sequence")
		AssertTrue(Runtime["hints_shown"], "its list is shown")
		Body.Call(World, Runtime, Runtime["capture"])
	}
}

; The keyboard is the applications' again: nothing captures it, lists or waits.
_SQWP_AssertGivenBack(Runtime, Capture, When) {
	AssertFalse(Capture.InProgress, When . ": no key is kept from the applications any more")
	AssertEqual("", Runtime["capture"], When)
	AssertFalse(Runtime["engine"].Waiting(), When . ": nothing waits for the resume")
	AssertFalse(Runtime["hints_shown"], When . ": no list stays on the screen")
}

_SQWP_TimerWhilePaused() {
	_SQWP_Waiting(Body)
	Body(World, Runtime, Capture) {
		; The wait has not expired: a pause ends it whatever is left of it.
		_SQRW_Paused(() => _ShortcutSequencesOnTimer(Runtime["generation"]))
		_SQWP_AssertGivenBack(Runtime, Capture, "the timer")
	}
}
Test("shortcut sequences: a wait that ends during a pause gives the keyboard back (sequences-pause-capture)",
	_SQWP_TimerWhilePaused)

_SQWP_KeyWhilePaused() {
	_SQWP_Waiting(Body)
	Body(World, Runtime, Capture) {
		Log := UpdaterLog_Of(() => _SQRW_Paused(() => _ShortcutSequencesOnCaptureDown(Capture, 0x53, 0x1F)))
		AssertEqual(0, _SQRW_Fired(Log, "none_such"), "a paused driver runs nothing")
		AssertEqual(1, World["sent"].Length, "the key typed is given back once")
		_SQWP_AssertGivenBack(Runtime, Capture, "the first key")
	}
}
Test("shortcut sequences: a key typed during a pause ends the wait (sequences-pause-capture)", _SQWP_KeyWhilePaused)

; The last key of a capture can arrive once the sequences are stopped and the driver paused.
_SQWP_KeyAfterStop() {
	_SQWP_Waiting(Body)
	Body(World, Runtime, Capture) {
		ShortcutSequencesStop()
		World["sent"].Length := 0
		_SQRW_Paused(() => _ShortcutSequencesOnCaptureDown(Capture, 0x53, 0x1F))
		AssertEqual(1, World["sent"].Length, "the key typed is given back once")
	}
}
Test("shortcut sequences: a key typed after the end and during a pause is given back (sequences-pause-capture)",
	_SQWP_KeyAfterStop)

; A swallowed first tap is not typed later, once the driver runs again.
_SQWP_TapWhilePaused() {
	_SQRW_With(Map("double-primary_k", Map("action", "none_such", "swallow", true)), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		AssertTrue(Runtime["engine"].NextDeadline() != "", "the first tap is held back for a second")
		_SQRW_Paused(() => _ShortcutSequencesOnTimer(Runtime["generation"]))
		AssertEqual("", Runtime["engine"].NextDeadline(), "the pause ends the run of taps")
		_SQRW_Tap("LShift")
		AssertEqual(0, World["sent"].Length, "and nothing is typed for it after the resume")
	}
}
Test("shortcut sequences: a tap held back when the pause comes is not typed later (sequences-pause-capture)",
	_SQWP_TapWhilePaused)
