; tests/unit/shortcuts/ui/test_sequences_editor_messages.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor Messages (Windows)
; DESCRIPTION:
; What each message of the editor page writes, ignores or refuses, and when the
; running shortcuts are suspended and given back.
; ==============================================================================

#Requires AutoHotkey v2.0

; A ready session over an in-memory configuration that records its ports' calls.
_SQEM_World(Rows := 0, Ready := true) {
	Seen := { Writes: [], Picks: [], Pushed: [], Suspended: [], PickAnswer: true, WriteAnswer: true }
	Seen.Config := Map(ConfigKey.SHORTCUTS_SEQUENCES, Rows is Map ? Rows : Map())
	Write(Updates) {
		Seen.Writes.Push(Updates)
		return Seen.WriteAnswer
	}
	Pick(Trigger, Current, OnPicked) {
		Seen.Picks.Push({ Trigger: Trigger, Current: Current, OnPicked: OnPicked })
		return Seen.PickAnswer
	}
	Session := ShortcutSequencesEditorSession(Map(
		"read", () => Seen.Config, "write", Write, "pick", Pick,
		"label", (Action) => Action,
		"slots", () => [],
		"claimed", () => Map("claimed", [], "free_roles", []),
		"rows", () => [Map("id", "double-shift", "default", "a1")],
		"default", (Key) => Key == ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_SHOW_HINTS ? 1
			: Key == ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_LEADER ? ""
			: Key == ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_UNKNOWN_CONTINUATION ? "pass" : 300,
		"presets", (Key) => [],
		"suspend", (On) => Seen.Suspended.Push(On),
		"layout_switch", () => Map("pairs", [], "stopped", true),
		"push", (State) => Seen.Pushed.Push(State)))
	if Ready
		Session.Handle("ready")
	return { Session: Session, Seen: Seen }
}

_SQEM_Send(World, Action, Fields*) {
	Message := Map("action", Action, "session", World.Session.Token)
	loop Fields.Length // 2
		Message[Fields[A_Index * 2 - 1]] := Fields[A_Index * 2]
	return World.Session.Handle(Message)
}

; The rows of one write as "section|key|value" or "section|key|deleted".
_SQEM_Row(World, Index := 1) {
	AssertTrue(World.Seen.Writes.Length >= Index, "a write was expected")
	Updates := World.Seen.Writes[Index]
	AssertEqual(1, Updates.Length, "one row per message")
	Row := Updates[1]
	if Row.HasOwnProp("Delete") {
		AssertEqual(1, Row.Delete)
		AssertFalse(Row.HasOwnProp("Value"))
		return Row.Section . "|" . Row.Key . "|deleted"
	}
	Value := Row.Value
	if Value is TOML_Bool
		Value := Value.Value ? "true" : "false"
	return Row.Section . "|" . Row.Key . "|" . (Value is Map ? "table" : Value)
}

_SQEM_Silent(World, Result, Label) {
	AssertEqual("", Result["reply"], Label . ": no answer")
	AssertEqual(false, Result["close"], Label . ": the window stays")
	AssertEqual(0, World.Seen.Writes.Length, Label . ": nothing written")
}

_SQEM_IgnoredMessages() {
	World := _SQEM_World()
	Session := World.Session, Token := Session.Token
	for Label, Message in Map(
		"another string", "hello",
		"a number", 5,
		"another session", Map("action", "remove", "session", "shortcut-sequences-0", "trigger", "double-shift"),
		"no session", Map("action", "remove", "trigger", "double-shift"),
		"no action", Map("session", Token),
		"an unknown action", Map("action", "erase", "session", Token),
		"a non-text action", Map("action", 5, "session", Token),
		"a cancel of another session", Map("action", "cancel", "session", "shortcut-sequences-0"))
		_SQEM_Silent(World, Session.Handle(Message), Label)
	AssertFalse(Session.Closed)
	Early := _SQEM_World(, false)
	_SQEM_Silent(Early, _SQEM_Send(Early, "setting", "key", "show_hints", "value", 0), "before the page was ready")
	Result := Early.Session.Handle("ready")
	AssertEqual(Early.Session.Token, Result["reply"]["session"])
	AssertEqual(false, Result["close"])
	AssertFalse(Result["reply"].Has("notice"))
}
Test("sequence editor messages: foreign, early and unknown messages are ignored", _SQEM_IgnoredMessages)

_SQEM_CancelCloses() {
	for Sample in ["own token", "no token"] {
		World := _SQEM_World()
		_SQEM_Send(World, "recording", "on", 1)
		Result := World.Session.Handle(Sample == "own token"
			? Map("action", "cancel", "session", World.Session.Token) : Map("action", "cancel"))
		AssertEqual(true, Result["close"], Sample)
		AssertEqual("", Result["reply"])
		AssertTrue(World.Session.Closed)
		AssertEqual(2, World.Seen.Suspended.Length, "closing gives the keys back")
		AssertEqual(false, !!World.Seen.Suspended[2])
		Later := World.Session.Handle("ready")
		AssertEqual("", Later["reply"], "a closed session answers nothing")
		AssertEqual(false, Later["close"])
		World.Session.Handle(Map("action", "setting", "session", World.Session.Token, "key", "show_hints", "value", 0))
		AssertEqual(0, World.Seen.Writes.Length)
	}
	Early := _SQEM_World(, false)
	AssertEqual(true, Early.Session.Handle(Map("action", "cancel", "session", ""))["close"],
		"the page may close before its state arrived")
}
Test("sequence editor messages: cancel closes the window and gives the keys back", _SQEM_CancelCloses)

_SQEM_RecordingSuspendsOnce() {
	World := _SQEM_World()
	for Value in ["1", "", Map()]
		_SQEM_Silent(World, _SQEM_Send(World, "recording", "on", Value), "not a flag")
	AssertEqual(0, World.Seen.Suspended.Length)
	_SQEM_Send(World, "recording")
	AssertEqual(0, World.Seen.Suspended.Length, "no flag, no change")
	_SQEM_Silent(World, _SQEM_Send(World, "recording", "on", 1), "record")
	_SQEM_Send(World, "recording", "on", 1)
	AssertEqual(1, World.Seen.Suspended.Length, "suspended once")
	AssertEqual(true, !!World.Seen.Suspended[1])
	_SQEM_Send(World, "recording", "on", 2)
	AssertEqual(2, World.Seen.Suspended.Length, "anything but 1 gives the keys back")
	AssertEqual(false, !!World.Seen.Suspended[2])
	_SQEM_Send(World, "recording", "on", 0)
	AssertEqual(2, World.Seen.Suspended.Length)
	World.Session.Close()
	AssertEqual(2, World.Seen.Suspended.Length, "nothing to give back twice")
}
Test("sequence editor messages: recording suspends the shortcuts once and gives them back", _SQEM_RecordingSuspendsOnce)

_SQEM_AssignOpensThePicker() {
	World := _SQEM_World(Map("double-primary_u", "a2", "double-primary_j", "none", "broken", "a3"))
	Result := _SQEM_Send(World, "assign", "trigger", "double-primary_c")
	_SQEM_Silent(World, Result, "a new trigger")
	AssertEqual(1, World.Seen.Picks.Length)
	AssertEqual("double-primary_c", World.Seen.Picks[1].Trigger)
	AssertEqual("none", World.Seen.Picks[1].Current)
	_SQEM_Send(World, "assign", "trigger", "double-primary_u")
	AssertEqual("a2", World.Seen.Picks[2].Current, "a bound trigger shows its action")
	_SQEM_Send(World, "assign", "trigger", "double-primary_j")
	AssertEqual("none", World.Seen.Picks[3].Current)
	_SQEM_Silent(World, _SQEM_Send(World, "assign", "trigger", "broken"), "an unreadable bound trigger")
	_SQEM_Silent(World, _SQEM_Send(World, "assign", "trigger", 5), "not a trigger")
	AssertEqual(3, World.Seen.Picks.Length)
	for Trigger in ["double-s", "bogus", ""] {
		Refused := _SQEM_Send(World, "assign", "trigger", Trigger)["reply"]
		AssertEqual("refused", Refused["notice"], Trigger)
	}
	AssertEqual(3, World.Seen.Picks.Length, "a refused trigger opens no picker")
	for Answer in [false, "", 2] {
		World.Seen.PickAnswer := Answer
		AssertEqual("picker_refused", _SQEM_Send(World, "assign", "trigger", "double-primary_c")["reply"]["notice"])
	}
}
Test("sequence editor messages: assign opens the picker on the current action, unless refused", _SQEM_AssignOpensThePicker)

_SQEM_PickBinds() {
	World := _SQEM_World()
	_SQEM_Send(World, "assign", "trigger", "double-primary_c")
	OnPicked := World.Seen.Picks[1].OnPicked
	for Nothing in ["", 5] {
		AssertEqual(false, OnPicked.Call(Nothing))
		AssertEqual(0, World.Seen.Writes.Length)
		AssertEqual(0, World.Seen.Pushed.Length)
	}
	AssertEqual(true, OnPicked.Call("a2"))
	AssertEqual("shortcuts.sequences|double-primary_c|a2", _SQEM_Row(World))
	AssertEqual(1, World.Seen.Pushed.Length)
	AssertEqual("saved", World.Seen.Pushed[1]["notice"])
	World.Seen.WriteAnswer := false
	AssertEqual(false, OnPicked.Call("a2"), "a refused write is not a saved pick")
	AssertEqual("write_refused", World.Seen.Pushed[2]["notice"])
	World.Session.Close()
	AssertEqual(false, OnPicked.Call("a2"), "a closed window saves nothing")
	AssertEqual(2, World.Seen.Writes.Length)
}
Test("sequence editor messages: the picked action is written and pushed to the page", _SQEM_PickBinds)

_SQEM_PickNone() {
	World := _SQEM_World(Map("double-primary_u", "a2"))
	World.Session.OnPicked("double-primary_u", "none")
	AssertEqual("shortcuts.sequences|double-primary_u|deleted", _SQEM_Row(World, 1), "the user's row goes away")
	World.Session.OnPicked("double-primary_z", "none")
	AssertEqual("shortcuts.sequences|double-primary_z|deleted", _SQEM_Row(World, 2), "so does an unknown trigger")
	World.Session.OnPicked("double-shift", "none")
	AssertEqual("shortcuts.sequences|double-shift|none", _SQEM_Row(World, 3), "a shipped one is switched off")
}
Test("sequence editor messages: « none » deletes the user's row and switches a shipped one off", _SQEM_PickNone)

_SQEM_PickKeepsOptions() {
	World := _SQEM_World(Map("double-primary_u",
		Map("action", "a2", "swallow", true, "scope", "only", "apps", ["code"])))
	World.Session.OnPicked("double-primary_u", "a3")
	Value := World.Seen.Writes[1][1].Value
	AssertEqual("a3", Value["action"])
	AssertEqual(true, !!Value["swallow"].Value)
	AssertEqual("only", Value["scope"])
	AssertEqual("code", Value["apps"][1])
}
Test("sequence editor messages: a new action keeps the binding's options", _SQEM_PickKeepsOptions)

_SQEM_RemoveAndRestore() {
	World := _SQEM_World(Map("double-primary_u", "a2"))
	_SQEM_Silent(World, _SQEM_Send(World, "remove", "trigger", "double-primary_z"), "unknown trigger")
	_SQEM_Silent(World, _SQEM_Send(World, "remove"), "no trigger")
	_SQEM_Silent(World, _SQEM_Send(World, "restore", "trigger", "double-primary_u"), "a trigger that ships nothing")
	_SQEM_Silent(World, _SQEM_Send(World, "restore", "trigger", "double-primary_z"), "unknown trigger")
	_SQEM_Silent(World, _SQEM_Send(World, "restore"), "no trigger")
	AssertEqual("saved", _SQEM_Send(World, "remove", "trigger", "double-primary_u")["reply"]["notice"])
	AssertEqual("shortcuts.sequences|double-primary_u|deleted", _SQEM_Row(World, 1))
	AssertEqual("saved", _SQEM_Send(World, "remove", "trigger", "double-shift")["reply"]["notice"])
	AssertEqual("shortcuts.sequences|double-shift|none", _SQEM_Row(World, 2))
	AssertEqual("saved", _SQEM_Send(World, "restore", "trigger", "double-shift")["reply"]["notice"])
	AssertEqual("shortcuts.sequences|double-shift|deleted", _SQEM_Row(World, 3))
}
Test("sequence editor messages: remove and restore write the row each trigger needs", _SQEM_RemoveAndRestore)

_SQEM_RefusedOptions() {
	World := _SQEM_World(Map("double-primary_u", "a2", "double-primary_j", "none"))
	Max := ShortcutSequencesData().EditorAppsMax
	TooMany := []
	loop Max + 1
		TooMany.Push("app" . A_Index)
	Samples := Map(
		"unknown trigger", ["double-primary_z", 1, "all", []],
		"a switched-off trigger", ["double-primary_j", 1, "all", []],
		"a text flag", ["double-primary_u", "1", "all", []],
		"apps not a list", ["double-primary_u", 1, "only", "code"],
		"too many apps", ["double-primary_u", 1, "only", TooMany],
		"a non-text scope", ["double-primary_u", 1, 1, []],
		"an unknown scope", ["double-primary_u", 1, "some", ["code"]],
		"an empty app name", ["double-primary_u", 1, "only", ["code", ""]],
		"a two-line app name", ["double-primary_u", 1, "all", ["a`nb"]],
		"only with no app", ["double-primary_u", 1, "only", []],
		"except with no app", ["double-primary_u", 1, "except", []])
	for Label, Sample in Samples
		_SQEM_Silent(World, _SQEM_Send(World, "options", "trigger", Sample[1], "swallow", Sample[2],
			"scope", Sample[3], "apps", Sample[4]), Label)
	_SQEM_Silent(World, _SQEM_Send(World, "options", "trigger", "double-primary_u", "scope", "all", "apps", []),
		"no flag at all")
}
Test("sequence editor messages: invalid options change nothing", _SQEM_RefusedOptions)

_SQEM_StoredOptions() {
	World := _SQEM_World(Map("double-primary_u", "a2"))
	Max := ShortcutSequencesData().EditorAppsMax
	Apps := []
	loop Max
		Apps.Push("app" . A_Index)
	Result := _SQEM_Send(World, "options", "trigger", "double-primary_u", "swallow", 0, "scope", "except",
		"apps", Apps)
	AssertEqual("saved", Result["reply"]["notice"], "the longest list is kept")
	Value := World.Seen.Writes[1][1].Value
	AssertEqual("a2", Value["action"])
	AssertEqual("except", Value["scope"])
	AssertEqual(Max, Value["apps"].Length)
	AssertFalse(Value.Has("swallow"), "swallow off stores no flag")
	_SQEM_Send(World, "options", "trigger", "double-primary_u", "swallow", 1, "scope", "all", "apps", [])
	Value := World.Seen.Writes[2][1].Value
	AssertEqual(true, !!Value["swallow"].Value)
	AssertFalse(Value.Has("scope"))
	_SQEM_Send(World, "options", "trigger", "double-primary_u", "swallow", 2, "scope", "all", "apps", [])
	AssertEqual("shortcuts.sequences|double-primary_u|a2", _SQEM_Row(World, 3), "only 1 means swallow")
}
Test("sequence editor messages: valid options are stored beside the action", _SQEM_StoredOptions)

_SQEM_Settings() {
	World := _SQEM_World()
	Prefix := "shortcuts.sequence_settings|"
	for Label, Fields in Map(
		"a non-text key", ["key", 5, "value", 1],
		"an unknown key", ["key", "volume", "value", 1],
		"no value", ["key", "leader"],
		"no key", ["value", 1],
		"a value out of range", ["key", "double_tap_window_ms", "value", 1],
		"a text number", ["key", "show_hints", "value", "0"])
		_SQEM_Silent(World, _SQEM_Send(World, "setting", Fields*), Label)
	Samples := [
		["double_tap_window_ms", 500, "500"], ["double_tap_window_ms", 300, "deleted"],
		["show_hints", 0, "false"], ["show_hints", 1, "deleted"],
		["leader", "alt_space", "alt_space"], ["leader", "", "deleted"],
		["unknown_continuation", "report", "report"], ["unknown_continuation", "pass", "deleted"]]
	for Index, Sample in Samples {
		Result := _SQEM_Send(World, "setting", "key", Sample[1], "value", Sample[2])
		AssertEqual("saved", Result["reply"]["notice"], Sample[1])
		AssertEqual(Prefix . Sample[1] . "|" . Sample[3], _SQEM_Row(World, Index))
	}
}
Test("sequence editor messages: a setting is written, and deleted at its default", _SQEM_Settings)

; The stored boolean is a real TOML boolean on both sides of the switch.
_SQEM_HintsStoredAsBoolean() {
	World := _SQEM_World()
	World.Session.Ports["default"] := (Key) => 0
	_SQEM_Send(World, "setting", "key", "show_hints", "value", 1)
	Value := World.Seen.Writes[1][1].Value
	AssertTrue(Value is TOML_Bool)
	AssertEqual(true, !!Value.Value)
}
Test("sequence editor messages: the hints switch is stored as a TOML boolean", _SQEM_HintsStoredAsBoolean)

_SQEM_Groups() {
	World := _SQEM_World()
	for Label, Fields in Map(
		"a taps trigger", ["prefix", "double-primary_c", "label", "x"],
		"an unreadable prefix", ["prefix", "bogus", "label", "x"],
		"no prefix", ["label", "x"],
		"no label", ["prefix", "seq-primary_k-s"],
		"a non-text label", ["prefix", "seq-primary_k-s", "label", 5],
		"a two-line label", ["prefix", "seq-primary_k-s", "label", "a`nb"])
		_SQEM_Silent(World, _SQEM_Send(World, "group", Fields*), Label)
	AssertEqual("saved", _SQEM_Send(World, "group", "prefix", "seq-primary_k-s", "label", "Tools")["reply"]["notice"])
	AssertEqual("shortcuts.sequence_groups|seq-primary_k-s|Tools", _SQEM_Row(World, 1))
	AssertEqual("saved", _SQEM_Send(World, "group", "prefix", "seq-primary_k-s", "label", "")["reply"]["notice"])
	AssertEqual("shortcuts.sequence_groups|seq-primary_k-s|deleted", _SQEM_Row(World, 2))
}
Test("sequence editor messages: a group of sequences is named, or its name forgotten", _SQEM_Groups)
