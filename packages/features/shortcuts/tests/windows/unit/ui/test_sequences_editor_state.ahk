; tests/unit/shortcuts/ui/test_sequences_editor_state.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor State (Windows)
; DESCRIPTION:
; What the editor session answers to the page: which stored values it admits,
; how a binding is written, which bindings and settings the state lists, and
; why a new trigger is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

; A session over an in-memory configuration. Seen.Writes and Seen.Defaults record
; what the session asked of its ports.
_SQES_World(Config := 0, Overrides := 0) {
	Seen := { Writes: [], WriteAnswer: true, Labels: [], Presets: [] }
	Seen.Config := Config is Map ? Config : Map()
	Defaults := Map(
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_DOUBLE_TAP_WINDOW_MS, 301,
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_NEXT_KEY_TIMEOUT_MS, 1501,
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_HINT_DELAY_MS, 401,
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_LEADER, "",
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_UNKNOWN_CONTINUATION, "pass",
		ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_SHOW_HINTS, 1)
	Write(Updates) {
		Seen.Writes.Push(Updates)
		return Seen.WriteAnswer
	}
	Ports := Map(
		"read", () => Seen.Config, "write", Write, "pick", (*) => true,
		"label", (Action) => "<" . Action . ">",
		"slots", () => ["primary_m"],
		"claimed", () => Map("claimed", ["held"], "free_roles", ["alt"]),
		"rows", () => [Map("id", "double-shift", "default", "a1"), Map("id", "double-alt", "default", "none")],
		"default", (Key) => Defaults[Key],
		"presets", (Key) => (Seen.Presets.Push(Key), [Key]),
		"suspend", (On) => 0,
		"layout_switch", () => Map("pairs", ["p"], "stopped", true),
		"push", (State) => 0)
	if Overrides is Map
		for Name, Port in Overrides
			Ports[Name] := Port
	return { Session: ShortcutSequencesEditorSession(Ports), Seen: Seen, Ports: Ports }
}

_SQES_Sequences(Rows) => Map(ConfigKey.SHORTCUTS_SEQUENCES, Rows)

_SQES_EveryPortIsRequired() {
	Names := ["read", "write", "pick", "label", "slots", "claimed", "rows", "default", "presets",
		"suspend", "push", "layout_switch"]
	for Name in Names {
		for Broken in ["absent", "not callable"] {
			Ports := _SQES_World().Ports.Clone()
			if Broken == "absent"
				Ports.Delete(Name)
			else
				Ports[Name] := 5
			Message := ""
			try ShortcutSequencesEditorSession(Ports)
			catch TypeError as Err
				Message := Err.Message
			AssertEqual("The sequence editor needs its " . Name . " port.", Message, Name . " " . Broken)
		}
	}
	AssertThrows(() => ShortcutSequencesEditorSession("ports"), "ports must be a Map")
}
Test("sequence editor state: a session refuses to start without each of its ports", _SQES_EveryPortIsRequired)

_SQES_TokensAreUnique() {
	First := _SQES_World().Session, Second := _SQES_World().Session
	AssertTrue(RegExMatch(First.Token, "^shortcut-sequences-(\d+)$", &One), First.Token)
	AssertTrue(RegExMatch(Second.Token, "^shortcut-sequences-(\d+)$", &Two), Second.Token)
	AssertEqual(Integer(One[1]) + 1, Integer(Two[1]), "a later window never takes an earlier window's token")
	AssertFalse(First.Ready, "a new window has not asked for its state")
	AssertFalse(First.Closed)
	AssertFalse(First.Busy)
	AssertFalse(First.Suspended)
}
Test("sequence editor state: every window has its own token and starts idle", _SQES_TokensAreUnique)

_SQES_AdmittedSettings() {
	; Leaf, value, admitted.
	Cases := [
		[ConfigLeaf.LEADER, "alt_space", true], [ConfigLeaf.LEADER, "", true],
		[ConfigLeaf.LEADER, "s", false], [ConfigLeaf.LEADER, 5, false],
		[ConfigLeaf.SHOW_HINTS, 0, true], [ConfigLeaf.SHOW_HINTS, 1, true],
		[ConfigLeaf.SHOW_HINTS, 2, false], [ConfigLeaf.SHOW_HINTS, -1, false], [ConfigLeaf.SHOW_HINTS, "1", false],
		[ConfigLeaf.UNKNOWN_CONTINUATION, "pass", true], [ConfigLeaf.UNKNOWN_CONTINUATION, "report", true],
		[ConfigLeaf.UNKNOWN_CONTINUATION, "drop", false], [ConfigLeaf.UNKNOWN_CONTINUATION, 1, false],
		[ConfigLeaf.DOUBLE_TAP_WINDOW_MS, 50, true], [ConfigLeaf.DOUBLE_TAP_WINDOW_MS, 2000, true],
		[ConfigLeaf.DOUBLE_TAP_WINDOW_MS, 49, false], [ConfigLeaf.DOUBLE_TAP_WINDOW_MS, 2001, false],
		[ConfigLeaf.NEXT_KEY_TIMEOUT_MS, 100, true], [ConfigLeaf.NEXT_KEY_TIMEOUT_MS, 99, false],
		[ConfigLeaf.NEXT_KEY_TIMEOUT_MS, 60000, true], [ConfigLeaf.NEXT_KEY_TIMEOUT_MS, 60001, false],
		[ConfigLeaf.HINT_DELAY_MS, 0, true], [ConfigLeaf.HINT_DELAY_MS, 10000, true],
		[ConfigLeaf.HINT_DELAY_MS, -1, false], [ConfigLeaf.HINT_DELAY_MS, 10001, false]]
	for Sample in Cases
		AssertEqual(Sample[3], !!_SequenceEditorSettingFits(Sample[1], Sample[2]),
			Sample[1] . " = " . String(Sample[2]))
}
Test("sequence editor state: each setting admits only the values its declaration allows", _SQES_AdmittedSettings)

_SQES_SettingsInForce() {
	Keys := ["double_tap_window_ms", "next_key_timeout_ms", "hint_delay_ms", "leader", "unknown_continuation",
		"show_hints"]
	Stored := Map("double_tap_window_ms", 500, "next_key_timeout_ms", 700, "hint_delay_ms", 900,
		"leader", "alt_space", "unknown_continuation", "report", "show_hints", 0)
	World := _SQES_World(Map(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Stored))
	Settings := World.Session.ReadSettings(World.Seen.Config)
	AssertEqual(6, Settings.Count, "the page gets the six settings")
	for Leaf in Keys
		AssertEqual(Stored[Leaf], Settings[Leaf], Leaf . " is the stored value")
	Bad := Map("double_tap_window_ms", 1, "next_key_timeout_ms", 2, "hint_delay_ms", -3,
		"leader", "s", "unknown_continuation", "x", "show_hints", 7)
	Defaults := Map("double_tap_window_ms", 301, "next_key_timeout_ms", 1501, "hint_delay_ms", 401,
		"leader", "", "unknown_continuation", "pass", "show_hints", 1)
	for Cache in [Map(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Bad), Map(),
		Map(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, "text"), "not a map"] {
		Settings := World.Session.ReadSettings(Cache)
		for Leaf in Keys
			AssertEqual(Defaults[Leaf], Settings[Leaf], Leaf . " falls back to its default")
	}
}
Test("sequence editor state: a stored setting shows when admitted, else the default", _SQES_SettingsInForce)

_SQES_PageText() {
	Max := ShortcutSequencesData().EditorTextMax
	Long := Format("{:0" . Max . "}", 0)
	AssertEqual(Max, StrLen(Long))
	AssertTrue(!!_SequenceEditorIsText("a"))
	AssertTrue(!!_SequenceEditorIsText(Long), "the longest name is kept")
	AssertFalse(!!_SequenceEditorIsText(Long . "0"), "one more character is refused")
	AssertFalse(!!_SequenceEditorIsText(""))
	AssertFalse(!!_SequenceEditorIsText(12))
	AssertFalse(!!_SequenceEditorIsText("two`nlines"))
	AssertFalse(!!_SequenceEditorIsText("a`tb"))
}
Test("sequence editor state: a page text is one short line", _SQES_PageText)

_SQES_StoredBindingForm() {
	AssertEqual("copy", ShortcutSequenceBindingValue("copy", Map()), "no option: the action alone")
	AssertEqual("copy", ShortcutSequenceBindingValue("copy",
		Map("scope", "all", "swallow", false, "apps", ["x"])))
	Value := ShortcutSequenceBindingValue("copy", Map("swallow", true))
	AssertTrue(Value is Map)
	AssertEqual(2, Value.Count, "swallow adds nothing but itself")
	AssertEqual("copy", Value["action"])
	AssertTrue(Value["swallow"] is TOML_Bool, "written as a TOML boolean")
	AssertTrue(!!Value["swallow"].Value)
	Value := ShortcutSequenceBindingValue("copy", Map("scope", "only", "apps", ["code"]))
	AssertEqual(3, Value.Count)
	AssertEqual("only", Value["scope"])
	AssertEqual("code", Value["apps"][1])
	AssertFalse(Value.Has("swallow"))
	Value := ShortcutSequenceBindingValue("copy", Map("swallow", true, "scope", "except", "apps", ["cmd"]))
	AssertEqual(4, Value.Count)
	AssertEqual("except", Value["scope"])
	AssertTrue(Value["swallow"] is TOML_Bool)
}
Test("sequence editor state: a binding is stored as its action, or a table with its options", _SQES_StoredBindingForm)

_SQES_ListedBindings() {
	Table := Map(
		"double-primary_c", Map("action", "a2", "swallow", 1, "scope", "only", "apps", ["code"]),
		"double-primary_x", "none",
		"tap3-primary_v", "")
	World := _SQES_World(_SQES_Sequences(Table))
	List := World.Session.ReadBindings(World.Seen.Config)
	ByTrigger := Map()
	Order := ""
	for Binding in List {
		ByTrigger[Binding["trigger"]] := Binding
		Order .= Binding["trigger"] . (Binding["changed"] ? "*" : "") . " "
		AssertEqual(8, Binding.Count, "every row carries the same fields")
	}
	AssertEqual(5, List.Length, "each trigger is listed once")
	AssertEqual(5, ByTrigger.Count)
	Row := ByTrigger["double-primary_c"]
	AssertEqual("a2", Row["action"])
	AssertEqual("<a2>", Row["label"])
	AssertEqual(true, Row["swallow"])
	AssertEqual("only", Row["scope"])
	AssertEqual("code", Row["apps"][1])
	AssertEqual(false, Row["shipped"])
	AssertEqual(true, Row["changed"])
	Row := ByTrigger["double-primary_x"]
	AssertEqual("none", Row["action"])
	AssertEqual("", Row["label"], "a switched-off trigger has no action label")
	AssertEqual(false, Row["swallow"])
	AssertEqual("all", Row["scope"])
	AssertEqual(0, Row["apps"].Length)
	AssertEqual(true, Row["changed"])
	AssertEqual("", ByTrigger["tap3-primary_v"]["label"], "an empty action has no label either")
	Row := ByTrigger["double-shift"]
	AssertEqual("a1", Row["action"])
	AssertEqual(true, Row["shipped"])
	AssertEqual(false, Row["changed"], "a shipped trigger left alone is not the user's")
	AssertEqual("none", ByTrigger["double-alt"]["action"])
	AssertEqual(true, ByTrigger["double-alt"]["shipped"])
	AssertEqual("double-shift", List[4]["trigger"], "shipped triggers come after the user's rows")
}
Test("sequence editor state: the list holds the user's rows, switched-off ones included, then the shipped ones", _SQES_ListedBindings)

_SQES_ShippedRowTheUserChanged() {
	World := _SQES_World(_SQES_Sequences(Map("double-shift", Map("action", "a3", "scope", ""))))
	List := World.Session.ReadBindings(World.Seen.Config)
	AssertEqual(2, List.Length, "the user's row replaces the shipped one")
	AssertEqual("a3", List[1]["action"])
	AssertEqual(true, List[1]["shipped"])
	AssertEqual(true, List[1]["changed"])
	AssertEqual("all", List[1]["scope"], "an empty scope is every application")
}
Test("sequence editor state: a shipped trigger the user changed is listed once, as theirs", _SQES_ShippedRowTheUserChanged)

_SQES_WholeState() {
	Groups := Map("seq-primary_k", "Windows", "seq-primary_j", "", "seq-primary_h", 3)
	Config := Map(ConfigKey.SHORTCUTS_SEQUENCE_GROUPS, Groups)
	World := _SQES_World(Config)
	State := World.Session.State()
	AssertEqual(10, State.Count, "no notice on a plain read")
	AssertEqual(World.Session.Token, State["session"])
	AssertEqual("windows", State["platform"])
	AssertEqual(2, State["bindings"].Length)
	AssertEqual("primary_m", State["slots"][1])
	AssertEqual("held", State["claimed"][1])
	AssertEqual("alt", State["free_roles"][1])
	AssertEqual(301, State["settings"]["double_tap_window_ms"])
	AssertEqual("p", State["layout_switch"]["pairs"][1])
	AssertEqual(1, State["groups"].Count, "an empty or non-text name is no name")
	AssertEqual("Windows", State["groups"]["seq-primary_k"])
	Presets := State["presets"]
	AssertEqual(3, Presets.Count)
	AssertEqual(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_DOUBLE_TAP_WINDOW_MS, Presets["double_tap_window_ms"][1])
	AssertEqual(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_NEXT_KEY_TIMEOUT_MS, Presets["next_key_timeout_ms"][1])
	AssertEqual(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_HINT_DELAY_MS, Presets["hint_delay_ms"][1])
	Noticed := World.Session.State("saved")
	AssertEqual(11, Noticed.Count)
	AssertEqual("saved", Noticed["notice"])
}
Test("sequence editor state: the page receives the bindings, the settings, their presets and the group names", _SQES_WholeState)

_SQES_Refusals() {
	Table := Map(
		"seq-primary_k-s", "a2",
		"double-primary_u", "a3",
		"double-primary_j", "none",
		"seq-leader-z", "a4")
	World := _SQES_World(_SQES_Sequences(Table))
	World.Session.Bindings := World.Session.ReadBindings(World.Seen.Config)
	Expected := Map(
		"tap6-shift", "too_many_taps",
		"bogus", "invalid",
		"double-s", "invalid",
		"double-primary_k", "double_vs_sequence",
		"seq-primary_k-s-t", "prefix",
		"seq-primary_u-s", "double_vs_sequence",
		"double-primary_m", "slot_taken",
		"seq-leader-s", "no_leader",
		"seq-primary_k-s", "",
		"double-primary_u", "",
		"double-primary_j", "",
		"seq-shift-s", "",
		"double-primary_c", "")
	for Trigger, Why in Expected
		AssertEqual(Why, World.Session.RefusalOf(Trigger), Trigger)
	World.Seen.Config[ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS] := Map("leader", "alt_space")
	AssertEqual("", World.Session.RefusalOf("seq-leader-s"), "a configured leader admits its sequences")
	AssertEqual("prefix", World.Session.RefusalOf("seq-leader-z-a"), "and they clash like any other")
}
Test("sequence editor state: a new trigger is refused for the reason the driver would give", _SQES_Refusals)

; A shipped trigger left as it is gives way to the user's, so it refuses nothing.
_SQES_ShippedNeverRefuses() {
	World := _SQES_World()
	World.Session.Bindings := World.Session.ReadBindings(World.Seen.Config)
	AssertEqual("", World.Session.RefusalOf("seq-shift-s"))
}
Test("sequence editor state: an untouched shipped trigger never refuses the user's", _SQES_ShippedNeverRefuses)

_SQES_PortsRunAlone() {
	Seen := { Busy: [], Answer: "" }
	World := _SQES_World()
	Session := World.Session
	Probe(Args*) {
		Seen.Busy.Push(Session.Busy)
		Seen.Answer := Session.Handle("ready")["reply"]
		return "result:" . Args[1]
	}
	Session.Ports["write"] := Probe
	AssertEqual("result:x", Session.CallPort("write", "x"))
	AssertEqual(true, Seen.Busy[1])
	AssertEqual("", Seen.Answer, "a message arriving during a port is ignored")
	AssertFalse(Session.Busy)
	Session.Ports["write"] := (*) => _SQES_Throw()
	AssertThrows(() => Session.CallPort("write", 1))
	AssertFalse(Session.Busy, "a failing port never leaves the window deaf")
}
_SQES_Throw() {
	throw Error("port failure")
}
Test("sequence editor state: no other message is handled while a port runs", _SQES_PortsRunAlone)

_SQES_CommitNotice() {
	World := _SQES_World()
	Updates := [{ Section: "s", Key: "k", Value: 1 }]
	AssertEqual("saved", World.Session.Commit(Updates)["notice"])
	AssertEqual(1, World.Seen.Writes.Length)
	AssertTrue(World.Seen.Writes[1] == Updates, "the rows reach the writer as they are")
	for Answer in [false, "", 2] {
		World.Seen.WriteAnswer := Answer
		AssertEqual("write_refused", World.Session.Commit(Updates)["notice"], "answer " . String(Answer))
	}
}
Test("sequence editor state: only an acknowledged write is called saved", _SQES_CommitNotice)

_SQES_Rows() {
	Session := _SQES_World().Session
	Row := Session.BindingRow("double-shift", "a1")
	AssertEqual(ConfigKey.SHORTCUTS_SEQUENCES, Row.Section)
	AssertEqual("double-shift", Row.Key)
	AssertEqual(1, Row.Delete, "the shipped value stores nothing")
	AssertFalse(Row.HasOwnProp("Value"))
	for Sample in [["double-shift", "a2"], ["double-primary_c", "a1"]] {
		Row := Session.BindingRow(Sample[1], Sample[2])
		AssertEqual(ConfigKey.SHORTCUTS_SEQUENCES, Row.Section)
		AssertEqual(Sample[1], Row.Key)
		AssertEqual(Sample[2], Row.Value)
		AssertFalse(Row.HasOwnProp("Delete"))
	}
	Table := Map("action", "a1")
	Row := Session.BindingRow("double-shift", Table)
	AssertTrue(Row.Value == Table, "a binding with options is always stored")
}
Test("sequence editor state: a row equal to the shipped value is deleted instead of written", _SQES_Rows)

_SQES_BindingLookup() {
	Session := _SQES_World().Session
	AssertEqual("", Session.BindingOf("double-shift"), "nothing is listed before the state was read")
	Session.State()
	AssertEqual("a1", Session.BindingOf("double-shift")["action"])
	AssertEqual("", Session.BindingOf("double-primary_c"))
}
Test("sequence editor state: a binding is looked up in the listed state", _SQES_BindingLookup)

; Only a binding the driver would accept can refuse a new trigger.
_SQES_ScopedBindingsInRefusals() {
	for Sample in [[["code"], "double_vs_sequence"], [[], ""]] {
		World := _SQES_World(_SQES_Sequences(Map("seq-primary_k-s",
			Map("action", "a2", "scope", "only", "apps", Sample[1]))))
		World.Session.Bindings := World.Session.ReadBindings(World.Seen.Config)
		AssertEqual(Sample[2], World.Session.RefusalOf("double-primary_k"), Sample[1].Length . " app(s)")
	}
}
Test("sequence editor state: a binding's applications count when a new trigger is checked", _SQES_ScopedBindingsInRefusals)
