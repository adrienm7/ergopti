; tests/unit/shortcuts/ui/test_sequences_editor_boundaries.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor Boundaries (Windows)
; DESCRIPTION:
; A page message that names no trigger touches no binding, a tap dance without
; a tap action claims its modifier without a name, and what the editor reports
; in its errors and its log.
; ==============================================================================

#Requires AutoHotkey v2.0

; A ready session whose stored row and shipped row share an unexpected name, so
; a message without a trigger cannot be answered by looking any name up.
_SQEB_World() {
	Name := "mutated"
	World := _SQES_World(_SQES_Sequences(Map(Name, "a3")),
		Map("rows", () => [Map("id", Name, "default", "a1")]))
	World.Session.Handle("ready")
	return World
}

_SQEB_NoTrigger() {
	for Action in ["remove", "restore", "options"] {
		World := _SQEB_World()
		Result := World.Session.Handle(Map("action", Action, "session", World.Session.Token,
			"swallow", 1, "scope", "all", "apps", []))
		AssertEqual("", Result["reply"], Action . ": no answer")
		AssertEqual(0, World.Seen.Writes.Length, Action . ": nothing written")
	}
	World := _SQEB_World()
	Result := World.Session.Handle(Map("action", "assign", "session", World.Session.Token))
	AssertEqual("refused", Result["reply"]["notice"], "no trigger is a refused trigger, not another binding")
}
Test("sequence editor boundaries: a message without a trigger names no binding", _SQEB_NoTrigger)

_SQEB_TapDanceWithoutTap() {
	global TapHold
	Saved := IsSet(TapHold) ? TapHold : unset
	try {
		TapHold := Map("keys", Map("left_shift", Map(TapDanceTapFields()[1], "copy")))
		Claimed := ShortcutSequencesClaimedModifiers()["claimed"]
		AssertEqual(1, Claimed.Length, "a tap dance takes the taps of its modifier")
		AssertEqual("left_shift", Claimed[1]["key"])
		AssertFalse(Claimed[1].Has("label"), "without a single tap there is no action to name")
	} finally TapHold := IsSet(Saved) ? Saved : unset
}
Test("sequence editor boundaries: a tap dance without a tap action is claimed without a name", _SQEB_TapDanceWithoutTap)

_SQEB_LabelErrorNamesItsOrigin() {
	Origin := ""
	try ShortcutSequencesTriggerLabel("double-s")
	catch ValueError as Err
		Origin := Err.What
	AssertEqual("ShortcutSequencesTriggerLabel", Origin)
}
Test("sequence editor boundaries: an unreadable trigger's error names the label function", _SQEB_LabelErrorNamesItsOrigin)

_SQEB_Logged(Lines, Level, Text) {
	_LoggerFlushRepeats(true)
	Found := 0
	for Line in Lines
		if InStr(Line, "[" . Level . "]") && InStr(Line, Text)
			Found += 1
	return Found
}

; Runs Body with every log line collected, the earlier sink restored after.
_SQEB_WithLog(Body) {
	global _LOGGER_TEST_SINK
	Saved := _LOGGER_TEST_SINK, Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(Lines)
	finally LoggerSetTestSink(Saved)
}

_SQEB_OpenAndCloseAreLogged(Lines) {
	Seen := { Opts: 0 }
	Host := _SQEW_Host()
	ShortcutSequencesEditor_Open((Opts) => (Seen.Opts := Opts, Host))
	AssertEqual(1, _SQEB_Logged(Lines, "INFO", "Opening the shortcut sequence editor."))
	AssertEqual(0, _SQEB_Logged(Lines, "INFO", "Shortcut sequence editor closed."))
	Seen.Opts["OnMessage"].Call(Host, Map("action", "cancel", "session", ""))
	AssertEqual(1, Host.Closes)
	AssertEqual(1, _SQEB_Logged(Lines, "INFO", "Shortcut sequence editor closed."))
}
Test("sequence editor boundaries: opening and closing the editor are logged",
	(*) => _SQEB_WithLog(_SQEB_OpenAndCloseAreLogged))

_SQEB_RefusedWriteNamesWhat(Lines) {
	Body(Path) {
		global _NotifierDisplaySink
		SavedSink := _NotifierDisplaySink
		Owner := _ConfigWriteLeaseTryAcquire(Path, "test")
		AssertTrue(IsObject(Owner), "the test holds the writer")
		try {
			_NotifierDisplaySink := (*) => true
			AssertEqual(false, _SequenceEditorWrite([{ Section: ConfigKey.SHORTCUTS_SEQUENCES,
				Key: "double-primary_u", Value: "none" }]))
		} finally {
			_NotifierDisplaySink := SavedSink
			_ConfigWriteLeaseRelease(Owner)
		}
		AssertEqual(1, _SQEB_Logged(Lines, "ERROR", "Could not persist the shortcut sequences"))
	}
	_SQEW_WithConfig(Body)
}
Test("sequence editor boundaries: a refused write says it was the shortcut sequences",
	(*) => _SQEB_WithLog(_SQEB_RefusedWriteNamesWhat))
