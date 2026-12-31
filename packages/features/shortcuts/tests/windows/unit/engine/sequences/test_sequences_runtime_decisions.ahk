; tests/unit/shortcuts/engine/sequences/test_sequences_runtime_decisions.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Decisions (Windows)
; DESCRIPTION:
; A first chord's hotkey: what reaches the application, what fires, what is
; replayed, the which-key tooltip and the unknown-key notice, and what nothing
; does once the driver is paused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk

; Presses the first chord a hotkey of this label runs.
_SQRD_Press(World, Chord) {
	global HOTKEY_REGISTRAR_BINDINGS
	for Handle in World["runtime"]["handles"] {
		Entry := HOTKEY_REGISTRAR_BINDINGS[Handle]
		if Entry["chord"] = Chord {
			Entry["callback"].Call()
			return
		}
	}
	Assert(false, "no hotkey bound for " . Chord)
}

; Waits until Done() or one second, then answers Done().
_SQRD_Until(Done) {
	Started := A_TickCount
	while !Done.Call() && A_TickCount - Started < 1000 ; host-bound: armed timers need message turns
		Sleep(5)
	return Done.Call()
}

_SQRD_Sent(World) {
	Text := ""
	for Keys in World["sent"]
		Text .= Keys . "|"
	return Text
}

; The text of the tooltip asked for last, "" when none is.
_SQRD_Tooltip() {
	global _TooltipPendingRequest
	return IsObject(_TooltipPendingRequest) ? _TooltipPendingRequest.Items : ""
}





; ==================================
; ==================================
; ======= 1/ The first chord =======
; ==================================
; ==================================

_SQRD_Kept() {
	_SQRW_With(Map("double-primary_k", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Log := UpdaterLog_Of(() => _SQRD_Press(World, "Ctrl+K"))
		AssertEqual("^{k}|", _SQRD_Sent(World), "the first press reaches the application")
		AssertEqual(0, _SQRW_Fired(Log, "none_such"))
		AssertEqual(0, World["runtime"]["held_steps"].Count, "a released key is no longer held")
		Log := UpdaterLog_Of(() => _SQRD_Press(World, "Ctrl+K"))
		AssertEqual("^{k}|", _SQRD_Sent(World), "the second press is swallowed")
		AssertEqual(1, _SQRW_Fired(Log, "none_such"))
	}
}
Test("shortcut sequences: a double tap keeps its first press and swallows its second (sequences-chord)", _SQRD_Kept)

_SQRD_HeldKey() {
	_SQRW_With(Map("double-primary_k", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		World["runtime"]["held_steps"]["primary_k"] := true
		Log := UpdaterLog_Of(() => (_SQRD_Press(World, "Ctrl+K"), _SQRD_Press(World, "Ctrl+K")))
		AssertEqual(0, _SQRW_Fired(Log, "none_such"), "a held key repeating is no double tap")
		AssertEqual("^{k}|^{k}|", _SQRD_Sent(World), "its repeats still reach the application")
	}
}
Test("shortcut sequences: an auto-repeated chord is never a second tap (sequences-chord)", _SQRD_HeldKey)

_SQRD_Paused() {
	_SQRW_With(Map("double-primary_k", "none_such", "seq-primary_j-s", "none_such"), Map(), Body)
	Body(World) {
		_SQRW_Paused(() => _SQRD_Press(World, "Ctrl+J"))
		AssertEqual("^{j}|", _SQRD_Sent(World), "a paused driver gives the chord back")
		AssertFalse(World["runtime"]["engine"].Waiting(), "and starts no sequence")
		ShortcutSequencesStop()
		_ShortcutSequencesOnChord("primary_j")
		AssertEqual("^{j}|^{j}|", _SQRD_Sent(World), "so does a hotkey that outlives the runtime")
	}
}
Test("shortcut sequences: paused or stopped, a first chord is only sent (sequences-chord)", _SQRD_Paused)

_SQRD_Presses() {
	_SQRW_With(Map(), Map(), Body)
	Body(World) {
		AssertTrue(ShortcutSequencesPress("primary_shift_k"))
		AssertTrue(ShortcutSequencesPress("primary_period"))
		AssertTrue(ShortcutSequencesPress("primary_sc029"))
		AssertFalse(ShortcutSequencesPress("secondary_k"), "Windows has no second Ctrl")
		AssertFalse(ShortcutSequencesPress("k"), "a bare key is no chord")
		AssertEqual("^+{k}|^{.}|^{sc029}|", _SQRD_Sent(World))
		AssertEqual("", _ShortcutSequencesKeyName("secondary_k"))
	}
}
Test("shortcut sequences: a slot is pressed with its modifiers and key (sequences-chord)", _SQRD_Presses)

_SQRD_Swallowed() {
	_SQRW_With(Map("double-primary_k", Map("action", "none_such", "swallow", true)),
		Map("double_tap_window_ms", 60), Body)
	Body(World) {
		_SQRD_Press(World, "Ctrl+K")
		AssertEqual("", _SQRD_Sent(World), "swallowed while the second press may follow")
		AssertTrue(_SQRD_Until(() => World["sent"].Length > 0), "the window passes and the press is given back")
		AssertEqual("^{k}|", _SQRD_Sent(World))
		Runtime := World["runtime"]
		World["sent"].Length := 0
		_ShortcutSequencesApply(Runtime, Map("replay", "primary_k", "replay_times", 2))
		AssertEqual("^{k}|^{k}|", _SQRD_Sent(World), "each swallowed press is given back")
		World["sent"].Length := 0
		Log := UpdaterLog_Of(() => _ShortcutSequencesApply(Runtime, Map("replay", "secondary_k", "replay_times", 3)))
		AssertContains(Log, "Cannot replay secondary_k: no keystroke for it.")
		StrReplace(Log, "Cannot replay", , , &Count)
		AssertEqual(1, Count, "an unreadable replay is reported once")
		AssertEqual("", _SQRD_Sent(World))
	}
}
Test("shortcut sequences: a swallowed press is given back after the window (sequences-replay)", _SQRD_Swallowed)





; =====================================
; =====================================
; ======= 2/ A waiting sequence =======
; =====================================
; =====================================

_SQRD_Hints() {
	_SQRW_With(Map("seq-primary_k-s", "copy", "seq-primary_k-f-a", "cut", "seq-primary_k-g-a", "paste"),
		Map("hint_delay_ms", 30, "next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		Runtime["options"]["groups"]["seq-primary_k-f"] := "Files"
		TestTimersHeld(() => (_SQRD_Press(World, "Ctrl+K"),
			AssertEqual("", _SQRD_Sent(World), "the first chord of a sequence is swallowed"),
			AssertTrue(Runtime["capture"].InProgress, "the next keys are captured"),
			AssertFalse(Runtime["hints_shown"], "no list before the delay")))
		AssertTrue(_SQRD_Until(() => Runtime["hints_shown"]), "the list appears after the delay")
		_ShortcutSequencesShowHints(Runtime)
		Text := _SQRD_Tooltip()
		AssertContains(Text, _ShortcutSequencesFill(t("shortcut_sequences.waiting"),
			Map("keys", ShortcutSequencesStepLabel("primary_k"))))
		for Key, Label in Map("S", GestureActionDisplayLabel("copy"), "F", "Files",
				"G", t("shortcut_sequences.group_unnamed"))
			AssertContains(Text, "`n" . _ShortcutSequencesFill(t("shortcut_sequences.hint_line"),
				Map("key", Key, "label", Label)), "the line of " . Key)
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("f", A_TickCount))
		AssertContains(_SQRD_Tooltip(), ShortcutSequencesPathLabel(["primary_k", "f"]), "the list follows at once")
		; Canceled rather than finished: a fired action would outlive this test.
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Cancel())
		AssertFalse(Runtime["hints_shown"])
		AssertEqual("", _SQRD_Tooltip(), "the list goes away with the sequence")
		AssertEqual("", Runtime["capture"], "and the keys are no longer captured")
	}
}
Test("shortcut sequences: a waiting sequence lists what can follow (sequences-hints)", _SQRD_Hints)

_SQRD_NoHints() {
	_SQRW_With(Map("seq-primary_k-s", "copy"), Map("show_hints", false, "hint_delay_ms", 0,
		"next_key_timeout_ms", 60), Body)
	Body(World) {
		Runtime := World["runtime"]
		_SQRD_Press(World, "Ctrl+K")
		Capture := Runtime["capture"]
		AssertTrue(_SQRD_Until(() => Runtime["capture"] == ""), "the timeout ends the wait")
		AssertFalse(Capture.InProgress)
		AssertFalse(Runtime["engine"].Waiting())
		AssertFalse(Runtime["hints_shown"], "hints switched off are never shown")
		AssertEqual(0, World["notes"].Length, "a timeout is no unknown key")
		_ShortcutSequencesShowHints(Runtime)
		AssertFalse(Runtime["hints_shown"], "nothing to list when nothing waits")
	}
}
Test("shortcut sequences: the timeout ends the capture without a list (sequences-hints)", _SQRD_NoHints)

_SQRD_Stale() {
	_SQRW_With(Map("seq-primary_k-s", "copy"), Map("hint_delay_ms", 60000, "next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_SQRD_Press(World, "Ctrl+K")
		Generation := Runtime["generation"]
		_ShortcutSequencesOnHintTimer(Generation - 1)
		AssertFalse(Runtime["hints_shown"], "a timer of an earlier decision is void")
		_SQRW_Paused(() => _ShortcutSequencesOnHintTimer(Generation))
		AssertFalse(Runtime["hints_shown"], "nothing is shown while paused")
		Runtime["engine"].Deadline := A_TickCount - 1
		_ShortcutSequencesOnTimer(Generation - 1)
		AssertTrue(Runtime["engine"].Waiting(), "a stale deadline changes nothing")
		_SQRW_Paused(() => _ShortcutSequencesOnTimer(Generation - 1))
		AssertTrue(Runtime["engine"].Waiting(), "even while paused")
		_ShortcutSequencesOnHintTimer(Generation)
		AssertTrue(Runtime["hints_shown"])
		_ShortcutSequencesOnTimer(Generation)
		AssertFalse(Runtime["engine"].Waiting(), "the current deadline ends the wait")
		_ShortcutSequencesOnHintTimer(Runtime["generation"])
		AssertFalse(Runtime["hints_shown"], "no list once nothing waits")
		ShortcutSequencesStop()
		_ShortcutSequencesOnTimer(Generation)
		_ShortcutSequencesOnHintTimer(Generation)
	}
}
Test("shortcut sequences: a void timer does nothing, nor does a paused list (sequences-hints)", _SQRD_Stale)

; Sequences saved in their editor start again: the timers of the runtime before still come.
_SQRD_TimerOfTheRuntimeBefore() {
	Rows := Map("seq-primary_k-s", "copy"), Settings := Map("hint_delay_ms", 60000, "next_key_timeout_ms", 60000)
	_SQRW_With(Rows, Settings, Body)
	Body(World) {
		global SHORTCUT_SEQUENCES_RUNTIME
		_SQRD_Press(World, "Ctrl+K")
		Before := World["runtime"]["generation"]
		ShortcutSequencesReload(Map(ConfigKey.SHORTCUTS_SEQUENCES, Rows, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Settings))
		Runtime := World["runtime"] := SHORTCUT_SEQUENCES_RUNTIME
		_SQRD_Press(World, "Ctrl+K")
		_ShortcutSequencesOnHintTimer(Before)
		AssertFalse(Runtime["hints_shown"], "the list keeps its own delay")
		Runtime["engine"].Deadline := A_TickCount - 1
		_ShortcutSequencesOnTimer(Before)
		AssertTrue(Runtime["engine"].Waiting(), "the sequence keeps its own time")
		_ShortcutSequencesOnHintTimer(Runtime["generation"])
		AssertTrue(Runtime["hints_shown"], "control")
	}
}
Test("shortcut sequences: a timer of the runtime before a reload is void (sequences-timer-after-reload)",
	_SQRD_TimerOfTheRuntimeBefore)

_SQRD_Unknown() {
	for Mode in ["report", "pass"]
		_SQRW_With(Map("seq-primary_k-s", "copy"), Map("unknown_continuation", Mode), Body)
	Body(World) {
		Runtime := World["runtime"]
		Mode := Runtime["options"]["unknown"]
		_SQRD_Press(World, "Ctrl+K")
		Consumed := _ShortcutSequencesApply(Runtime, Runtime["engine"].Press("z", A_TickCount))
		if Mode == "pass" {
			AssertFalse(Consumed, "the unknown key goes through")
			AssertEqual(0, World["notes"].Length)
			return
		}
		AssertTrue(Consumed, "the unknown key is kept")
		AssertEqual(1, World["notes"].Length)
		AssertEqual(t("menu.shortcuts.sequences"), World["notes"][1][1])
		AssertEqual(_ShortcutSequencesFill(t("shortcut_sequences.unknown"),
			Map("keys", ShortcutSequencesPathLabel(["primary_k", "z"]))), World["notes"][1][2])
	}
}
Test("shortcut sequences: an unknown key is reported when asked (sequences-unknown)", _SQRD_Unknown)
