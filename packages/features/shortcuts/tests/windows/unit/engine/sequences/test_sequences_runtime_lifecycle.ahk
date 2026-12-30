; tests/unit/shortcuts/engine/sequences/test_sequences_runtime_lifecycle.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Lifecycle (Windows)
; DESCRIPTION:
; What start binds, what it reports, what stop releases, and how reload, the
; Shortcuts switch and the listing follow the configuration.
; ==============================================================================

#Requires AutoHotkey v2.0

; The registrar's entry of every bound first chord, by chord label.
_SQRL_Chords(Runtime) {
	global HOTKEY_REGISTRAR_BINDINGS
	Chords := Map()
	for Handle in Runtime["handles"]
		Chords[HOTKEY_REGISTRAR_BINDINGS[Handle]["chord"]] := Handle
	return Chords
}

_SQRL_Bound() {
	global HOTKEY_REGISTRAR_BINDINGS
	_SQRW_With(Map("double-primary_k", "copy", "seq-primary_j-s", "cut"), Map(), Body)
	Body(World) {
		Runtime := World["runtime"]
		Chords := _SQRL_Chords(Runtime)
		AssertEqual(2, Chords.Count, "one hotkey per first chord")
		AssertContains(World["log"], "Shortcut sequences started (2 first step(s)).")
		AssertEqual("", Runtime["watcher"], "no lone modifier, no key watcher")
		AssertEqual("", Runtime["capture"], "nothing is captured before a sequence starts")
		Seen := ""
		try ShortcutSequencesStart(Map())
		catch as Err
			Seen := Err.What . ": " . Err.Message
		AssertEqual("ShortcutSequencesStart: shortcut sequences: start called twice", Seen)
		Generation := Runtime["generation"]
		Log := UpdaterLog_Of(() => ShortcutSequencesStop())
		AssertContains(Log, "Shortcut sequences stopped.")
		AssertTrue(Runtime["generation"] > Generation, "the armed timers are void")
		for Chord, Handle in Chords
			AssertFalse(HOTKEY_REGISTRAR_BINDINGS.Has(Handle), "released: " . Chord)
		AssertEqual("", UpdaterLog_Of(() => ShortcutSequencesStop()), "a second stop does nothing")
	}
}
Test("shortcut sequences: start binds the first chords and stop releases them (sequences-lifecycle)", _SQRL_Bound)

_SQRL_Watched() {
	global HookDispatcher
	_SQRW_With(Map("double-shift", "copy"), Map(), Body)
	Body(World) {
		Runtime := World["runtime"]
		AssertEqual(0, Runtime["handles"].Length, "a lone modifier is no hotkey")
		Watcher := Runtime["watcher"]
		AssertTrue(Watcher.InProgress, "the keys are watched")
		AssertTrue(Watcher.VisibleText, "and reach the applications")
		AssertEqual(1, Watcher.MinSendLevel, "the driver's own keys are not watched")
		AssertTrue(Watcher.OnKeyDown == _ShortcutSequencesOnWatchDown)
		AssertTrue(Watcher.OnKeyUp == _ShortcutSequencesOnWatchUp)
		for Event in ["EVT_MS_LDOWN", "EVT_MS_RDOWN", "EVT_MS_MDOWN", "EVT_MS_X1DOWN", "EVT_MS_X2DOWN", "EVT_MS_WUP",
				"EVT_MS_WDN"] {
			Found := false
			for Subscriber in HookDispatcher._subscribers[HookDispatcherConst.%Event%]
				Found := Found || Subscriber == _ShortcutSequencesOnPointer
			AssertTrue(Found, "a click or the wheel is heard: " . Event)
			Key := HookDispatcherConst.%Event% . ":" . ObjPtr(_ShortcutSequencesOnPointer)
			AssertEqual("ShortcutSequences", HookDispatcher._subscriber_names.Get(Key, ""), "its cost is named: " . Event)
		}
		ShortcutSequencesStop()
		AssertFalse(Watcher.InProgress, "stop releases the keyboard")
		AssertEqual("", Runtime["watcher"])
	}
}
Test("shortcut sequences: a lone modifier trigger watches the keys until stop (sequences-lifecycle)", _SQRL_Watched)

_SQRL_HeardAgain() {
	Rows := Map("double-shift", "none_such")
	_SQRW_With(Rows, Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		global SHORTCUT_SEQUENCES_RUNTIME
		Click := HookDispatcherConst.EVT_MS_LDOWN
		HookDispatcher.Unregister(Click, _ShortcutSequencesOnPointer)
		try {
			ShortcutSequencesReload(Map(ConfigKey.SHORTCUTS_SEQUENCES, Rows))
			_SQRW_Down("LShift"), HookDispatcher.Dispatch(Click), _SQRW_Up("LShift")
			AssertEqual(0, SHORTCUT_SEQUENCES_RUNTIME["engine"].Counter.Count, "a click under a modifier is no tap of it")
			_SQRW_Tap("LShift")
			AssertEqual(1, SHORTCUT_SEQUENCES_RUNTIME["engine"].Counter.Count, "a tap alone still counts")
		} finally HookDispatcher.Register(Click, _ShortcutSequencesOnPointer, "ShortcutSequences")
	}
}
Test("shortcut sequences: a start hears the clicks again when they were taken away (sequences-lifecycle)",
	_SQRL_HeardAgain)

_SQRL_Refused() {
	_SQRW_With(Map("double-secondary_k", "copy", "double-a", "cut", "double-shift", "none"), Map(), Body)
	Body(World) {
		AssertContains(World["log"], "Shortcut sequence double-a not bound: invalid .")
		AssertContains(World["log"], "Shortcut sequence step secondary_k could not be bound as a hotkey.")
		AssertEqual(0, World["runtime"]["handles"].Length)
	}
}
Test("shortcut sequences: a refused binding is logged and binds nothing (sequences-lifecycle)", _SQRL_Refused)

_SQRL_Off() {
	global CategoryEnabled, SHORTCUT_SEQUENCES_RUNTIME
	_SQRW_With(Map(), Map(), Body)
	Body(World) {
		ShortcutSequencesStop()
		CategoryEnabled["Shortcuts"] := false
		ShortcutSequencesStart(Map(ConfigKey.SHORTCUTS_SEQUENCES, Map("double-primary_k", "copy", "double-shift", "cut")))
		Runtime := SHORTCUT_SEQUENCES_RUNTIME
		AssertEqual(0, Runtime["handles"].Length)
		AssertEqual("", Runtime["watcher"])
		AssertEqual(3, Runtime["options"]["bindings"].Length, "the bindings stay known to the listing")
	}
}
Test("shortcut sequences: switched off, nothing is bound (sequences-lifecycle)", _SQRL_Off)

_SQRL_Reload() {
	global SHORTCUT_SEQUENCES_RUNTIME, ConfigurationFile, HOTKEY_REGISTRAR_BINDINGS
	SavedFile := ConfigurationFile
	_SQRW_With(Map("double-primary_k", "copy"), Map(), Body)
	Body(World) {
		Old := _SQRL_Chords(World["runtime"])
		ShortcutSequencesReload(Map(ConfigKey.SHORTCUTS_SEQUENCES, Map("double-primary_j", "cut")))
		for Chord, Handle in Old
			AssertFalse(HOTKEY_REGISTRAR_BINDINGS.Has(Handle), "the old chord is released")
		AssertEqual(1, SHORTCUT_SEQUENCES_RUNTIME["handles"].Length)
		AssertEqual("double-primary_j", SHORTCUT_SEQUENCES_RUNTIME["options"]["bindings"][1]["trigger"])
		try _FMS_WithSource("sqrl_follow", '[shortcuts.sequences]`ndouble-primary_m = "cut"`n', Follow)
		finally ConfigurationFile := SavedFile
	}
	Follow(Path) {
		ConfigurationFile := Path
		AssertTrue(ShortcutSequencesFollowCategory(), "the configuration was followed")
		AssertContains(_SQRL_Triggers(SHORTCUT_SEQUENCES_RUNTIME), "double-primary_m|")
		Runtime := SHORTCUT_SEQUENCES_RUNTIME
		ConfigurationFile := ""
		Log := UpdaterLog_Of(() => AssertFalse(ShortcutSequencesFollowCategory()))
		AssertContains(Log, "The shortcut sequences could not follow the Shortcuts switch:")
		AssertTrue(SHORTCUT_SEQUENCES_RUNTIME == Runtime, "an unreadable file leaves what runs")
	}
}

_SQRL_Triggers(Runtime) {
	Text := ""
	for Binding in Runtime["options"]["bindings"]
		Text .= Binding["trigger"] . "|"
	return Text
}
Test("shortcut sequences: reload and the Shortcuts switch follow the file (sequences-lifecycle)", _SQRL_Reload)

_SQRL_List() {
	global ConfigurationFile
	SavedFile := ConfigurationFile
	Enabled(Rows, Trigger) {
		for Row in Rows
			if Row["id"] == Trigger
				return Row["enabled"]
		return "absent"
	}
	_SQRW_With(Map("double-primary_k", "copy"), Map(), Body)
	Body(World) {
		AssertTrue(Enabled(ShortcutSequencesList(), "double-primary_k"), "a running shortcut is enabled")
		_SQRW_Paused(() => AssertFalse(Enabled(ShortcutSequencesList(), "double-primary_k"), "none while paused"))
		ShortcutSequencesStop()
		try _FMS_WithSource("sqrl_list", '[shortcuts.sequences]`ndouble-primary_m = "cut"`n', Listed)
		finally ConfigurationFile := SavedFile
	}
	Listed(Path) {
		ConfigurationFile := Path
		AssertFalse(Enabled(ShortcutSequencesList(), "double-primary_m"), "read from the file, and not running")
	}
}
Test("shortcut sequences: the listing says what runs now (sequences-lifecycle)", _SQRL_List)
