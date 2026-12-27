; tests/unit/shortcuts/ui/test_sequences_editor_window.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor Window (Windows)
; DESCRIPTION:
; What Windows adds around the editor session: the JSON and the trigger names
; the page and the picker show, the modifiers the tap-holds keep, the writer,
; the suspension while recording, and the window that carries the messages.
; ==============================================================================

#Requires AutoHotkey v2.0

; A window host that records the scripts it is given and its closing.
class _SQEW_Host {
	__New() {
		this.Scripts := []
		this.Closes := 0
	}
	Eval(Js) {
		this.Scripts.Push(Js)
	}
	Close() {
		this.Closes += 1
	}
}

; Runs Body over an admitted config.toml of the current schema, with the
; Shortcuts category off so the runtime a reload starts binds no hotkey. Leaves
; no runtime behind.
_SQEW_WithConfig(Body) {
	global ConfigurationFile, SHORTCUT_SEQUENCES_RUNTIME, CategoryEnabled
	AssertEqual("", SHORTCUT_SEQUENCES_RUNTIME, "no other test left the shortcuts running")
	WasSet := IsSet(ConfigurationFile), Saved := WasSet ? ConfigurationFile : ""
	SavedCategories := CategoryEnabled
	Fixture := _ScopeOwnerFixture('[script]`nlog_level = "INFO"`n')
	try {
		ConfigurationFile := Fixture.path
		CategoryEnabled := CategoryEnabled.Clone()
		CategoryEnabled["Shortcuts"] := false
		Body.Call(Fixture.path)
	} finally {
		ShortcutSequencesStop()
		CategoryEnabled := SavedCategories
		ConfigurationFile := WasSet ? Saved : unset
		_ScopeOwnerCleanup(Fixture)
	}
}

_SQEW_State(Swallow, Shipped, Changed, Hints, Stopped) => Map(
	"bindings", [Map("trigger", "double-shift", "swallow", Swallow, "shipped", Shipped, "changed", Changed, "apps", [])],
	"settings", Map("show_hints", Hints, "hint_delay_ms", 1),
	"layout_switch", Map("pairs", [["left_ctrl", "left_shift"]], "stopped", Stopped))

_SQEW_JsonFlags() {
	State := _SQEW_State(1, 0, 1, 0, 1)
	Json := ShortcutSequencesEditorJson(State)
	for Fragment in ['"swallow":true', '"shipped":false', '"changed":true', '"show_hints":false',
		'"stopped":true', '"hint_delay_ms":1']
		AssertContains(Json, Fragment)
	Json := ShortcutSequencesEditorJson(_SQEW_State(0, 1, 0, 1, 0))
	for Fragment in ['"swallow":false', '"shipped":true', '"changed":false', '"show_hints":true', '"stopped":false']
		AssertContains(Json, Fragment)
	Page := JsonParse(Json)
	AssertEqual("double-shift", Page["bindings"][1]["trigger"])
	AssertEqual("left_shift", Page["layout_switch"]["pairs"][1][2])
	AssertContains(Json, '"layout_switch":{"pairs":[["left_ctrl","left_shift"]],"stopped":false}')
	AssertEqual(1, State["bindings"][1]["swallow"], "the session keeps its own values")
	AssertEqual(0, State["bindings"][1]["shipped"])
	AssertEqual(0, State["settings"]["show_hints"])
	AssertEqual(1, State["layout_switch"]["stopped"])
}
Test("sequence editor window: the page reads real booleans and the state is not changed", _SQEW_JsonFlags)

_SQEW_Times(Keys, Count) => StrReplace(StrReplace(t("shortcut_sequences.editor.times"), "{keys}", Keys), "{n}", Count)

_SQEW_TriggerLabels() {
	Shift := ShortcutSequencesStepLabel("shift")
	AssertEqual(_SQEW_Times(Shift, "2"), ShortcutSequencesTriggerLabel("double-shift"))
	AssertEqual(_SQEW_Times(Shift, "3"), ShortcutSequencesTriggerLabel("tap3-shift"))
	AssertEqual(ShortcutSequencesStepLabel("primary_k") . ", " . ShortcutSequencesStepLabel("s"),
		ShortcutSequencesTriggerLabel("seq-primary_k-s"), "a sequence is its steps, without a count")
	Released := ShortcutSequencesTriggerLabel("release-left_ctrl-left_shift")
	AssertEqual(StrReplace(t("shortcut_sequences.editor.released"), "{keys}",
		KeyNameModifiersLabel(["left_ctrl", "left_shift"])), Released)
	AssertEqual(ShortcutSequencesStepLabel("alt_space") . ", " . ShortcutSequencesStepLabel("s"),
		ShortcutSequencesTriggerLabel("seq-leader-s", "alt_space"), "the leader is named by its keys")
	AssertEqual(t("shortcut_sequences.leader_unset") . ", " . ShortcutSequencesStepLabel("s"),
		ShortcutSequencesTriggerLabel("seq-leader-s"))
	Message := ""
	try ShortcutSequencesTriggerLabel("double-s")
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("sequence display: " . ShortcutSequenceParse("double-s")["refusal"], Message)
}
Test("sequence editor window: a trigger is named by its keys, count and release", _SQEW_TriggerLabels)

_SQEW_WithTapHold(Value, Body) {
	global TapHold
	Saved := IsSet(TapHold) ? TapHold : unset
	TapHold := IsSet(Value) ? Value : unset
	try Body.Call()
	finally TapHold := IsSet(Saved) ? Saved : unset
}

_SQEW_Roles(Claimed) {
	Text := ""
	for Role in Claimed["free_roles"]
		Text .= Role . " "
	return Trim(Text)
}

_SQEW_NothingClaimed() {
	Check() {
		Claimed := ShortcutSequencesClaimedModifiers()
		AssertEqual(0, Claimed["claimed"].Length)
		AssertEqual("alt meta primary shift", _SQEW_Roles(Claimed))
		AssertEqual(2, Claimed.Count)
	}
	_SQEW_WithTapHold(Map("keys", Map()), Check)
}
Test("sequence editor window: without a tap-hold every modifier role is free", _SQEW_NothingClaimed)

_SQEW_ClaimedByTapHolds() {
	Keys := Map(
		"left_shift", Map("tap_action", "copy"),
		"right_shift", Map("tap_action", "none"),
		"left_ctrl", Map("tap_action", "paste"),
		"right_ctrl", Map("tap_action", "cut"),
		"left_alt", Map("tap_action", "enter"),
		"win", Map("tap_action", "tab"))
	Check() {
		global TapHold
		Claimed := ShortcutSequencesClaimedModifiers()
		ByKey := Map()
		for Entry in Claimed["claimed"]
			ByKey[Entry["key"]] := Entry
		AssertEqual(5, Claimed["claimed"].Length, "right_shift taps nothing of its own")
		for KeyId, Role in Map("left_shift", "shift", "left_ctrl", "primary", "right_ctrl", "primary",
			"left_alt", "alt") {
			AssertEqual(Role, ByKey[KeyId]["role"], KeyId)
			AssertEqual(TapHoldCurrentTapLabel(KeyId), ByKey[KeyId]["label"], KeyId)
		}
		AssertEqual("meta", ByKey["win"]["role"])
		AssertFalse(ByKey.Has("right_shift"))
		AssertEqual("meta shift", _SQEW_Roles(Claimed), "the right Shift and the right Windows key still tap alone")
	}
	_SQEW_WithTapHold(Map("keys", Keys), Check)
}
Test("sequence editor window: a modifier with a tap of its own is claimed, with its action's name", _SQEW_ClaimedByTapHolds)

_SQEW_WriterStores() {
	Body(Path) {
		global SHORTCUT_SEQUENCES_RUNTIME
		AssertEqual(true, _SequenceEditorWrite([{ Section: ConfigKey.SHORTCUTS_SEQUENCES,
			Key: "double-primary_u", Value: "none" }]))
		AssertContains(FSReadStrict(Path), "double-primary_u")
		AssertTrue(SHORTCUT_SEQUENCES_RUNTIME is Map, "the running shortcuts read the file again")
	}
	_SQEW_WithConfig(Body)
}
Test("sequence editor window: a saved row is in the file and the shortcuts read it again", _SQEW_WriterStores)

_SQEW_SuspendAndResume() {
	Body(Path) {
		global SHORTCUT_SEQUENCES_RUNTIME
		_SequenceEditorSuspend(false)
		AssertTrue(SHORTCUT_SEQUENCES_RUNTIME is Map, "resuming starts them from the file")
		_SequenceEditorSuspend(true)
		AssertEqual("", SHORTCUT_SEQUENCES_RUNTIME, "recording stops every hotkey and watcher")
		_SequenceEditorSuspend(false)
		AssertTrue(SHORTCUT_SEQUENCES_RUNTIME is Map)
	}
	_SQEW_WithConfig(Body)
}
Test("sequence editor window: recording stops the shortcuts and they start again from the file", _SQEW_SuspendAndResume)

_SQEW_AssignedSlots() {
	global KeyboardShortcutAssignments
	Saved := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	try {
		KeyboardShortcutAssignments := Map("meta_a", "none", "meta_b", "copy", "meta_c", "", "meta_d", "paste")
		Slots := _SequenceEditorSlots()
		AssertEqual(2, Slots.Length)
		AssertEqual("meta_b", Slots[1])
		AssertEqual("meta_d", Slots[2])
		KeyboardShortcutAssignments := unset
		AssertEqual(0, _SequenceEditorSlots().Length, "before the slots are read none is taken")
	} finally KeyboardShortcutAssignments := IsSet(Saved) ? Saved : unset
}
Test("sequence editor window: only slots that run an action block a first step", _SQEW_AssignedSlots)

_SQEW_PickerGraysValueActions() {
	Items := _SequenceEditorPickerItems()
	Grayed := 0, Open := 0
	for Item in Items {
		if Item.Type != "action" {
			AssertFalse(Item.HasOwnProp("Disabled") && Item.Disabled, "a heading is left as it is")
			continue
		}
		if GestureActionParameterSpec(Item.Id) != "" {
			Grayed += 1
			AssertEqual(true, !!Item.Disabled, Item.Id)
			AssertEqual(t("shortcut_sequences.editor.needs_value"), Item.Hint, Item.Id)
		} else {
			Open += 1
			AssertFalse(Item.HasOwnProp("Hint") && Item.Hint == t("shortcut_sequences.editor.needs_value"), Item.Id)
		}
	}
	AssertTrue(Grayed > 0 && Open > 0, "the catalogue holds both kinds")
}
Test("sequence editor window: the picker grays the actions that need a value, with the reason", _SQEW_PickerGraysValueActions)

_SQEW_Deliver() {
	World := { Closes: 0 }
	Session := ShortcutSequencesEditorSession(Map(
		"read", () => Map(), "write", (*) => true, "pick", (*) => true, "label", (A) => A,
		"slots", () => [], "claimed", () => Map("claimed", [], "free_roles", []), "rows", () => [],
		"default", (Key) => 1, "presets", (Key) => [], "suspend", (*) => 0,
		"layout_switch", () => Map("pairs", [], "stopped", true), "push", (*) => 0))
	Host := _SQEW_Host()
	ShortcutSequencesEditor_Deliver(Host, Session, "hello")
	AssertEqual(0, Host.Scripts.Length, "an ignored message sends nothing")
	ShortcutSequencesEditor_Deliver(Host, Session, "ready")
	AssertEqual(1, Host.Scripts.Length)
	Script := Host.Scripts[1]
	Prefix := "window.receiveShortcutSequences("
	AssertEqual(Prefix, SubStr(Script, 1, StrLen(Prefix)))
	AssertEqual(")", SubStr(Script, -1))
	AssertEqual(Session.Token, JsonParse(SubStr(Script, StrLen(Prefix) + 1, -1))["session"])
	AssertEqual(0, Host.Closes)
	ShortcutSequencesEditor_Deliver(Host, Session, Map("action", "cancel", "session", Session.Token))
	AssertEqual(1, Host.Closes)
	AssertEqual(1, Host.Scripts.Length, "a closing window gets no state")
}
Test("sequence editor window: an answer is handed to the page, a cancel closes the window", _SQEW_Deliver)

_SQEW_OpenCarriesTheMessages() {
	Body(Path) {
		global SHORTCUT_SEQUENCES_RUNTIME
		Seen := { Opts: 0 }
		Host := _SQEW_Host()
		AssertEqual(true, ShortcutSequencesEditor_Open((Opts) => (Seen.Opts := Opts, Host)))
		Opts := Seen.Opts
		AssertEqual(true, !!Opts["RunsWhilePaused"], "the window opens while paused")
		Opts["OnReady"].Call(Host)
		AssertEqual(1, Host.Scripts.Length)
		Page := JsonParse(SubStr(Host.Scripts[1], InStr(Host.Scripts[1], "(") + 1, -1))
		AssertEqual("windows", Page["platform"])
		AssertEqual(ManifestDefaultFor(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_DOUBLE_TAP_WINDOW_MS),
			Page["settings"]["double_tap_window_ms"])
		AssertTrue(Page["presets"]["hint_delay_ms"].Length > 0, "the manifest's presets are offered")
		AssertEqual(ManifestFeaturesForSection(ConfigKey.SHORTCUTS_SEQUENCES).Length, Page["bindings"].Length)
		AssertContains(Host.Scripts[1], '"stopped":true')
		Token := Page["session"]
		Second := _SQEW_Host()
		Opts["OnMessage"].Call(Second, Map("action", "setting", "session", Token,
			"key", "double_tap_window_ms", "value", 500))
		AssertEqual(1, Second.Scripts.Length, "the answer goes to the window that asked")
		AssertContains(Second.Scripts[1], '"notice":"saved"')
		AssertContains(Second.Scripts[1], '"double_tap_window_ms":500')
		AssertContains(FSReadStrict(Path), "double_tap_window_ms = 500")
		Opts["OnMessage"].Call(Second, Map("action", "recording", "session", Token, "on", 1))
		AssertEqual("", SHORTCUT_SEQUENCES_RUNTIME)
		Opts["OnClosed"].Call()
		AssertTrue(SHORTCUT_SEQUENCES_RUNTIME is Map, "closing the window gives the keys back")
		Opts["OnMessage"].Call(Second, "ready")
		AssertEqual(1, Second.Scripts.Length, "a closed window's session answers nothing")
	}
	_SQEW_WithConfig(Body)
}
Test("sequence editor window: the opened window reads, writes and suspends through its session", _SQEW_OpenCarriesTheMessages)

_SQEW_OpenRefused() {
	AssertEqual(false, ShortcutSequencesEditor_Open((Opts) => ""), "no window, no success")
}
Test("sequence editor window: a window that cannot open is reported", _SQEW_OpenRefused)

; Without a test opener the shared WebView host opens the editor's page.
_SQEW_DefaultOpener() {
	Seen := { Apps: [], Paused: [] }
	Host := _SQEW_Host()
	Original := WebViewHost.GetOwnPropDesc("TryOpen")
	TryOpen(Cls, AppId, Opts) {
		Seen.Apps.Push(AppId)
		Seen.Paused.Push(Opts["RunsWhilePaused"])
		return Host
	}
	try {
		WebViewHost.DefineProp("TryOpen", { Call: TryOpen })
		AssertEqual(true, ShortcutSequencesEditor_Open())
		AssertEqual(1, Seen.Apps.Length)
		AssertEqual("shortcut_sequences_editor", Seen.Apps[1])
	} finally WebViewHost.DefineProp("TryOpen", Original)
}
Test("sequence editor window: the editor opens its shared page", _SQEW_DefaultOpener)
