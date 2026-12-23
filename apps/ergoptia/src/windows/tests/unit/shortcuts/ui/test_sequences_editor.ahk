; tests/unit/shortcuts/ui/test_sequences_editor.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor (Windows)
; DESCRIPTION:
; Replays the shared conversations of the editor
; (_shared/tests/corpus/shortcuts/sequence_editor_vectors.json) through the
; AutoHotkey session, over an in-memory configuration the session's own rows
; change, then the parts Windows adds: the JSON the page reads and the window
; that gives the keys back however it is closed.
; ==============================================================================

_SQE_Corpus() {
	global _SharedDir
	static Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\shortcuts\sequence_editor_vectors.json", "UTF-8"))
	return Corpus
}

; A stored value as plain data: a TOML boolean is its 1 or 0.
_SQE_Plain(Value) {
	if Value is TOML_Bool
		return Value.Value ? 1 : 0
	if Value is Map {
		Copy := Map()
		for Key, Item in Value
			Copy[Key] := _SQE_Plain(Item)
		return Copy
	}
	return Value
}

/**
 * A session over a table, with a recording world.
 * @param {Map} Vector One case of the corpus.
 * @param {Map} Overrides Ports to replace.
 * @returns {Object} { Session, Seen }
 */
_SQE_World(Vector, Overrides := 0) {
	Seen := { Rows: [], Pushed: [], Suspended: [], Picks: 0, Config: Map(ConfigKey.SHORTCUTS_SEQUENCES, Map()) }
	for Trigger, Value in Vector.Get("table", Map())
		Seen.Config[ConfigKey.SHORTCUTS_SEQUENCES][Trigger] := Value
	Defaults := Map(
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_DOUBLE_TAP_WINDOW_MS, 300,
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_NEXT_KEY_TIMEOUT_MS, 1500,
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_HINT_DELAY_MS, 400,
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_LEADER, "",
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_UNKNOWN_CONTINUATION, "pass",
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_SHOW_HINTS, true)
	Write(Updates) {
		for Row in Updates {
			if !Seen.Config.Has(Row.Section)
				Seen.Config[Row.Section] := Map()
			if Row.HasOwnProp("Delete") {
				Seen.Rows.Push([Row.Section, Row.Key])
				if Seen.Config[Row.Section].Has(Row.Key)
					Seen.Config[Row.Section].Delete(Row.Key)
			} else {
				Seen.Rows.Push([Row.Section, Row.Key, _SQE_Plain(Row.Value)])
				Seen.Config[Row.Section][Row.Key] := _SQE_Plain(Row.Value)
			}
		}
		return true
	}
	Pick(Trigger, Current, OnPicked) {
		Seen.Picks += 1
		Picks := Vector.Get("picks", [])
		if Seen.Picks > Picks.Length || !(Picks[Seen.Picks] is String)
			return false
		OnPicked.Call(Picks[Seen.Picks])
		return true
	}
	Ports := Map(
		"read", () => Seen.Config, "write", Write, "pick", Pick,
		"label", (Action) => "<" . Action . ">",
		"slots", () => Vector.Get("slots", []),
		"claimed", () => Map("claimed", [Map("role", "shift", "key", "left_shift", "label", "Copy")], "free_roles", ["shift"]),
		"rows", () => [Map("id", "double-shift", "default", "a1")],
		"default", (Key) => Defaults[Key],
		"presets", (Key) => [200, 300],
		"suspend", (On) => Seen.Suspended.Push(On ? 1 : 0),
		"layout_switch", () => Map("pairs", [], "stopped", true),
		"push", (State) => Seen.Pushed.Push(State))
	if Overrides is Map
		for Name, Port in Overrides
			Ports[Name] := Port
	return { Session: ShortcutSequencesEditorSession(Ports), Seen: Seen }
}

_SQE_Conversations() {
	Vectors := _SQE_Corpus()["cases"]
	AssertTrue(Vectors.Length >= 12, "the editor inventory is kept")
	for Vector in Vectors {
		World := _SQE_World(Vector), Session := World.Session, Seen := World.Seen
		Session.Handle("ready")
		for Index, Step in Vector["steps"] {
			Label := Vector["id"] . " step " . Index
			Seen.Rows := [], Seen.Pushed := []
			Message := Step["message"].Clone()
			if !Message.Has("session")
				Message["session"] := Session.Token
			Result := Session.Handle(Message)
			AssertFalse(Result["close"], Label)
			State := Result["reply"] is Map ? Result["reply"] : Seen.Pushed.Length ? Seen.Pushed[1] : ""
			AssertEqual(_SEQC_Canon(Step.Get("rows", [])), _SEQC_Canon(Seen.Rows), Label . ": rows")
			if Step.Get("ignored", false) {
				AssertEqual("", State, Label . ": no answer")
				continue
			}
			AssertEqual(Step["notice"], State["notice"], Label . ": notice")
			if Step.Has("list") {
				List := []
				for Binding in State["bindings"]
					List.Push(Binding["shipped"] ? [Binding["trigger"], Binding["action"], "shipped"]
						: [Binding["trigger"], Binding["action"]])
				AssertEqual(_SEQC_Canon(Step["list"]), _SEQC_Canon(List), Label . ": list")
			}
		}
	}
}
Test("shortcut sequence editor: the shared conversations are answered the same on Windows", _SQE_Conversations)

_SQE_PageJson() {
	World := _SQE_World(Map("table", Map("double-primary_c", "a2")))
	Json := ShortcutSequencesEditorJson(World.Session.Handle("ready")["reply"])
	State := JsonParse(Json)
	AssertEqual("windows", State["platform"])
	AssertEqual(300, State["settings"]["double_tap_window_ms"])
	AssertTrue(InStr(Json, '"show_hints":true') > 0, "a switch is a JSON boolean")
	AssertTrue(InStr(Json, '"shipped":false') > 0 && InStr(Json, '"shipped":true') > 0, "so are a binding's flags")
	AssertEqual("<a2>", State["bindings"][1]["label"])
	AssertEqual("left_shift", State["claimed"][1]["key"])
}
Test("shortcut sequence editor: the state reaches the page as typed JSON", _SQE_PageJson)

_SQE_RecordingGivesTheKeysBack() {
	World := _SQE_World(Map())
	Session := World.Session
	Session.Handle("ready")
	Session.Handle(Map("action", "recording", "session", Session.Token, "on", 1))
	Session.Handle(Map("action", "recording", "session", Session.Token, "on", 1))
	AssertEqual("[1,]", _SEQC_Canon(World.Seen.Suspended))
	Host := WebViewHost()
	Host.AppId := "sequence-editor-close-test"
	Host.Opts := Map("OnClosed", (*) => Session.Close())
	Host.Close()
	Host.Close()
	AssertEqual("[1,0,]", _SEQC_Canon(World.Seen.Suspended), "a window closed from its title bar resumes the shortcuts, once")
	AssertEqual("", Session.Handle("ready")["reply"], "a closed session answers nothing")
}
Test("shortcut sequence editor: recording lets the keys through and closing always gives them back", _SQE_RecordingGivesTheKeysBack)

_SQE_RefusedWrite() {
	World := _SQE_World(Map(), Map("write", (*) => false))
	World.Session.Handle("ready")
	State := World.Session.Handle(Map("action", "remove", "session", World.Session.Token, "trigger", "double-shift"))["reply"]
	AssertEqual("write_refused", State["notice"])
	AssertEqual("a1", State["bindings"][1]["action"], "the file is shown as it is")
}
Test("shortcut sequence editor: a refused write says so", _SQE_RefusedWrite)

; The window's own writer, against a file another transaction holds.
_SQE_WriterReturnsTheRefusal() {
	global ConfigurationFile, SHORTCUT_SEQUENCES_RUNTIME
	WasSet := IsSet(ConfigurationFile), Saved := WasSet ? ConfigurationFile : ""
	Source := '[script]`nlog_level = "INFO"`n'
	ConfigurationFile := A_Temp . "\ergopti_sequence_writer_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	AssertTrue(FSWriteCreateDurable(ConfigurationFile, Source))
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	Holder := _ConfigWriteLeaseTryAcquire(ConfigurationFile)
	try {
		AssertTrue(Holder is Object, "the test holds the file")
		AssertEqual(false, _SequenceEditorWrite([{ Section: ConfigKey.SHORTCUTS_SEQUENCES, Key: "double-shift", Value: "none" }]))
		AssertTrue(FSUtf8ExactMatches(ConfigurationFile, Source), "a refused write leaves the file as it was")
		AssertEqual(Runtime, SHORTCUT_SEQUENCES_RUNTIME, "and restarts no shortcut")
	} finally {
		if Holder is Object
			_ConfigWriteLeaseRelease(Holder)
		FileDelete(ConfigurationFile)
		ConfigurationFile := WasSet ? Saved : unset
	}
}
Test("shortcut sequence editor: the window's writer returns a refused commit and reloads nothing", _SQE_WriterReturnsTheRefusal)

; A window can close before it was given its options (a failed opening).
_SQE_CloseWithoutOptions() {
	Host := WebViewHost()
	Host.AppId := "sequence-editor-bare-host"
	Host.Close()
	AssertTrue(Host.ResetDone, "it is torn down like any other")
}
Test("shortcut sequence editor: a window closed before its options is torn down without an error", _SQE_CloseWithoutOptions)
