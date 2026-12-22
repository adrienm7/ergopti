; shortcuts/ui/sequences_editor.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor Window
; DESCRIPTION:
; The editor of the double taps and sequences on Windows: the shared page
; (_shared/ui/shortcut_sequences_editor) in a WebView2 window. Each message
; changes one thing of config.toml [shortcuts.sequences], [shortcuts.sequence_groups]
; or [shortcuts.sequence_settings]; the running shortcuts then read the file
; again and the page gets the state that results. Port of the session macOS and
; Linux share (_shared/shortcuts/engine/sequences/editor.lua, whose header holds
; the rules); both answer the shared conversations of
; _shared/tests/corpus/shortcuts/sequence_editor_vectors.json.
; ==============================================================================

#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\utils.ahk
#Include %A_LineFile%\..\..\engine\sequences\runtime.ahk

; The settings the page edits: leaf -> dotted key.
_SequenceEditorSettings() {
	static Settings := Map(
		ConfigLeaf.DOUBLE_TAP_WINDOW_MS, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_DOUBLE_TAP_WINDOW_MS,
		ConfigLeaf.NEXT_KEY_TIMEOUT_MS, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_NEXT_KEY_TIMEOUT_MS,
		ConfigLeaf.HINT_DELAY_MS, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_HINT_DELAY_MS,
		ConfigLeaf.LEADER, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_LEADER,
		ConfigLeaf.UNKNOWN_CONTINUATION, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_UNKNOWN_CONTINUATION,
		ConfigLeaf.SHOW_HINTS, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_SHOW_HINTS)
	return Settings
}

; Whether a value is admitted for a setting, by its declaration; the leader and
; the choices have their own rule in the grammar and the data.
_SequenceEditorSettingFits(Leaf, Value) {
	if Leaf == ConfigLeaf.LEADER
		return (Value is String) && !ShortcutSequenceLeader(Value).Has("refusal")
	if Leaf == ConfigLeaf.SHOW_HINTS
		return (Value is Integer) && (Value == 0 || Value == 1)
	if Leaf == ConfigLeaf.UNKNOWN_CONTINUATION
		return (Value is String) && _SeqListHas(ShortcutSequencesData().UnknownContinuation, Value)
	return ValueCheckValue(ValueCheckEntryFor(_SequenceEditorSettings()[Leaf]), Value)["ok"] == true
}

; Whether a page text can be stored: one short line.
_SequenceEditorIsText(Value) {
	return (Value is String) && Value != "" && StrLen(Value) <= ShortcutSequencesData().EditorTextMax && !RegExMatch(Value, "[[:cntrl:]]")
}

/**
 * The stored form of a binding: its action alone, or a table with its options.
 * @param {String} Action
 * @param {Map} Options { swallow?, scope?, apps? }.
 * @returns {String|Map}
 */
ShortcutSequenceBindingValue(Action, Options) {
	Scoped := Options.Get("scope", "all") != "all"
	if !Scoped && Options.Get("swallow", false) != true
		return Action
	Value := Map("action", Action)
	if Options.Get("swallow", false) == true
		Value["swallow"] := TOML_Bool(true)
	if Scoped
		Value["scope"] := Options["scope"], Value["apps"] := Options["apps"]
	return Value
}

/**
 * The page contract of one editor window (editor.lua Session).
 */
class ShortcutSequencesEditorSession {
	static Sequence := 0
	Closed := false
	Busy := false
	Suspended := false
	Ready := false
	Bindings := []

	/**
	 * @param {Map} Ports Func values: read () => the config Map; write(Updates)
	 *   => committed; pick(Trigger, Current, OnPicked) => opened; label(Action) =>
	 *   text; slots () => Array; claimed () => Map("claimed", "free_roles");
	 *   rows () => the manifest rows; default(Key); presets(Key) => Array;
	 *   suspend(On); push(State) for an answer that comes later; layout_switch () =>
	 *   Map("pairs", the pairs Windows switches the layout with, "stopped", Bool).
	 */
	__New(Ports) {
		for Name in ["read", "write", "pick", "label", "slots", "claimed", "rows", "default", "presets", "suspend", "push", "layout_switch"]
			if !(Ports is Map) || !Ports.Has(Name) || !HasMethod(Ports[Name], "Call")
				throw TypeError("The sequence editor needs its " . Name . " port.")
		ShortcutSequencesEditorSession.Sequence += 1
		this.Token := "shortcut-sequences-" . ShortcutSequencesEditorSession.Sequence
		this.Ports := Ports
	}

	; A section of the configuration, empty when absent.
	Section(Cache, Key) {
		Found := (Cache is Map) ? Cache.Get(Key, "") : ""
		return Found is Map ? Found : Map()
	}

	; The settings in force: each stored value its declaration admits, else the default.
	ReadSettings(Cache) {
		Stored := this.Section(Cache, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS)
		Settings := Map()
		for Leaf, Key in _SequenceEditorSettings() {
			Settings[Leaf] := Stored.Has(Leaf) && _SequenceEditorSettingFits(Leaf, Stored[Leaf])
				? Stored[Leaf] : this.Ports["default"].Call(Key)
		}
		return Settings
	}

	; The bindings the page lists: the user's rows, switched-off ones included,
	; then the shipped triggers left as they are.
	ReadBindings(Cache) {
		Raw := this.Section(Cache, ConfigKey.SHORTCUTS_SEQUENCES)
		Shipped := Map()
		for Row in this.Ports["rows"].Call()
			Shipped[Row["id"]] := Row["default"]
		List := [], Listed := Map()
		Add(Binding, Changed) {
			Listed[Binding["trigger"]] := true
			Action := Binding["action"]
			Scope := Binding.Get("scope", "all")
			List.Push(Map("trigger", Binding["trigger"], "action", Action,
				"label", Action != ShortcutSequencesData().NoAction && Action != "" ? this.Ports["label"].Call(Action) : "",
				"swallow", Binding.Get("swallow", false) == true, "scope", Scope == "" ? "all" : Scope,
				"apps", Binding.Get("apps", []), "shipped", Shipped.Has(Binding["trigger"]), "changed", Changed))
		}
		for Binding in ShortcutSequencesReadBindings(Cache, [])
			Add(Binding, true)
		for Trigger, _ in Raw {
			if !Listed.Has(Trigger)
				Add(Map("trigger", Trigger, "action", ShortcutSequencesData().NoAction), true)
		}
		for Row in this.Ports["rows"].Call() {
			if !Listed.Has(Row["id"])
				Add(Map("trigger", Row["id"], "action", Row["default"]), false)
		}
		return List
	}

	/**
	 * The state the page receives.
	 * @param {String} Notice "saved", the last part of a refusal's locale key, or "".
	 * @returns {Map}
	 */
	State(Notice := "") {
		Cache := this.Ports["read"].Call()
		Groups := Map()
		for Prefix, Label in this.Section(Cache, ConfigKey.SHORTCUTS_SEQUENCE_GROUPS) {
			if (Label is String) && Label != ""
				Groups[Prefix] := Label
		}
		Presets := Map()
		for Leaf in [ConfigLeaf.DOUBLE_TAP_WINDOW_MS, ConfigLeaf.NEXT_KEY_TIMEOUT_MS, ConfigLeaf.HINT_DELAY_MS]
			Presets[Leaf] := this.Ports["presets"].Call(_SequenceEditorSettings()[Leaf])
		Claimed := this.Ports["claimed"].Call()
		this.Bindings := this.ReadBindings(Cache)
		State := Map("session", this.Token, "platform", "windows", "bindings", this.Bindings,
			"slots", this.Ports["slots"].Call(), "claimed", Claimed["claimed"], "free_roles", Claimed["free_roles"],
			"settings", this.ReadSettings(Cache), "presets", Presets, "groups", Groups,
			"layout_switch", this.Ports["layout_switch"].Call())
		if Notice != ""
			State["notice"] := Notice
		return State
	}

	BindingOf(Trigger) {
		for Binding in this.Bindings {
			if Binding["trigger"] == Trigger
				return Binding
		}
		return ""
	}

	; Why the driver would refuse a trigger beside the user's own bindings, or "".
	RefusalOf(Trigger) {
		if ShortcutSequenceTooManyTaps(Trigger)
			return "too_many_taps"
		if ShortcutSequenceParse(Trigger).Has("refusal")
			return "invalid"
		List := []
		for Binding in this.Bindings {
			if Binding["changed"] && Binding["trigger"] != Trigger && Binding["action"] != ShortcutSequencesData().NoAction
				List.Push(Map("trigger", Binding["trigger"], "action", Binding["action"],
					"scope", Binding["scope"], "apps", Binding["apps"]))
		}
		List.Push(Map("trigger", Trigger, "action", "candidate"))
		Leader := this.ReadSettings(this.Ports["read"].Call())[ConfigLeaf.LEADER]
		for Problem in ShortcutSequenceCheck(List, Map("leader", Leader, "slots", this.Ports["slots"].Call()))["problems"] {
			; A chord the system keeps only warns, and this check names no driver.
			if Problem["trigger"] == Trigger
				return Problem["kind"]
		}
		return ""
	}

	; Runs one port while the session refuses every other message.
	CallPort(Name, Args*) {
		this.Busy := true
		try Result := this.Ports[Name].Call(Args*)
		finally this.Busy := false
		return Result
	}

	; Writes rows and answers with the state that results.
	Commit(Updates) => this.State(this.CallPort("write", Updates) == true ? "saved" : "write_refused")

	; The row that stores a binding, deleted when it says what the manifest says.
	BindingRow(Trigger, Value) {
		for Row in this.Ports["rows"].Call() {
			if Row["id"] == Trigger && (Value is String) && Row["default"] == Value
				return { Section: ConfigKey.SHORTCUTS_SEQUENCES, Key: Trigger, Delete: 1 }
		}
		return { Section: ConfigKey.SHORTCUTS_SEQUENCES, Key: Trigger, Value: Value }
	}

	; Opens the action picker for a trigger, then binds what it returns.
	OnAssign(Message) {
		Trigger := Message.Get("trigger", "")
		if !(Trigger is String)
			return ""
		Existing := this.BindingOf(Trigger)
		if Existing == "" || Existing["action"] == ShortcutSequencesData().NoAction {
			if this.RefusalOf(Trigger) != ""
				return this.State("refused")
		} else if ShortcutSequenceParse(Trigger).Has("refusal")
			return ""
		Current := Existing == "" ? ShortcutSequencesData().NoAction : Existing["action"]
		if this.CallPort("pick", Trigger, Current, (Action) => this.OnPicked(Trigger, Action)) != true
			return this.State("picker_refused")
		return ""
	}

	; « None » in the picker unbinds: a row of the user's own goes away.
	OnPicked(Trigger, Action) {
		if this.Closed || !(Action is String) || Action == ""
			return false
		Now := this.BindingOf(Trigger)
		if Action == ShortcutSequencesData().NoAction && !(Now != "" && Now["shipped"])
			Row := { Section: ConfigKey.SHORTCUTS_SEQUENCES, Key: Trigger, Delete: 1 }
		else
			Row := this.BindingRow(Trigger, Action == ShortcutSequencesData().NoAction ? Action
				: ShortcutSequenceBindingValue(Action, Now == "" ? Map() : Now))
		State := this.Commit([Row])
		this.Ports["push"].Call(State)
		return State["notice"] == "saved"
	}

	; Unbinds a trigger, or switches a shipped one off.
	OnRemove(Message) {
		Binding := this.BindingOf(Message.Get("trigger", ""))
		if Binding == ""
			return ""
		return this.Commit([Binding["shipped"]
			? { Section: ConfigKey.SHORTCUTS_SEQUENCES, Key: Binding["trigger"], Value: ShortcutSequencesData().NoAction }
			: { Section: ConfigKey.SHORTCUTS_SEQUENCES, Key: Binding["trigger"], Delete: 1 }])
	}

	; Gives a shipped trigger its shipped action back.
	OnRestore(Message) {
		Binding := this.BindingOf(Message.Get("trigger", ""))
		if Binding == "" || !Binding["shipped"]
			return ""
		return this.Commit([{ Section: ConfigKey.SHORTCUTS_SEQUENCES, Key: Binding["trigger"], Delete: 1 }])
	}

	; Changes what a binding does with its first presses and where it works.
	OnOptions(Message) {
		Binding := this.BindingOf(Message.Get("trigger", ""))
		Swallow := Message.Get("swallow", ""), Scope := Message.Get("scope", ""), Apps := Message.Get("apps", "")
		if Binding == "" || Binding["action"] == ShortcutSequencesData().NoAction || !(Swallow is Integer)
			|| !(Apps is Array) || Apps.Length > ShortcutSequencesData().EditorAppsMax
			|| !(Scope is String) || !_SeqListHas(ShortcutSequencesData().ScopeModes, Scope)
			return ""
		for App in Apps {
			if !_SequenceEditorIsText(App)
				return ""
		}
		if Scope != "all" && Apps.Length == 0
			return ""
		return this.Commit([this.BindingRow(Binding["trigger"], ShortcutSequenceBindingValue(Binding["action"],
			Map("swallow", Swallow == 1, "scope", Scope, "apps", Apps)))])
	}

	; Changes one setting.
	OnSetting(Message) {
		Leaf := Message.Get("key", ""), Value := Message.Get("value", "")
		if !(Leaf is String) || !_SequenceEditorSettings().Has(Leaf) || !Message.Has("value")
			|| !_SequenceEditorSettingFits(Leaf, Value)
			return ""
		if this.Ports["default"].Call(_SequenceEditorSettings()[Leaf]) == Value
			return this.Commit([{ Section: ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Key: Leaf, Delete: 1 }])
		return this.Commit([{ Section: ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Key: Leaf,
			Value: Leaf == ConfigLeaf.SHOW_HINTS ? TOML_Bool(Value == 1) : Value }])
	}

	; Names a group of sequences, or forgets its name.
	OnGroup(Message) {
		Prefix := Message.Get("prefix", ""), Label := Message.Get("label", 0)
		if ShortcutSequenceParse(Prefix).Get("kind", "") != "sequence" || !(Label is String)
			return ""
		if Label == ""
			return this.Commit([{ Section: ConfigKey.SHORTCUTS_SEQUENCE_GROUPS, Key: Prefix, Delete: 1 }])
		if !_SequenceEditorIsText(Label)
			return ""
		return this.Commit([{ Section: ConfigKey.SHORTCUTS_SEQUENCE_GROUPS, Key: Prefix, Value: Label }])
	}

	; Lets every key through while the page records, and back.
	OnRecording(Message) {
		On := Message.Get("on", "")
		if On is Integer
			this.Suspend(On == 1)
		return ""
	}

	; Suspends or resumes the running shortcuts, once per change.
	Suspend(On) {
		if this.Suspended == On
			return
		this.Suspended := On
		this.Ports["suspend"].Call(On)
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action, session, … }.
	 * @returns {Map} { reply: the state Map or "", close: whether the window closes }.
	 */
	Handle(Message) {
		static Handlers := Map("assign", "OnAssign", "remove", "OnRemove", "restore", "OnRestore",
			"options", "OnOptions", "setting", "OnSetting", "group", "OnGroup", "recording", "OnRecording")
		Ignored := Map("reply", "", "close", false)
		if this.Closed || this.Busy
			return Ignored
		if Message is String {
			if Message != "ready"
				return Ignored
			this.Ready := true
			return Map("reply", this.State(), "close", false)
		}
		if !(Message is Map)
			return Ignored
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		; The page may close before its state arrived: it has no token yet.
		if Action == "cancel" && (Token == this.Token || Token == "") {
			this.Close()
			return Map("reply", "", "close", true)
		}
		if !(Token == this.Token) || !this.Ready || !(Action is String) || !Handlers.Has(Action)
			return Ignored
		return Map("reply", this.%Handlers[Action]%(Message), "close", false)
	}

	/** Ends the session: later messages are refused and the shortcuts run again. */
	Close() {
		this.Closed := true
		this.Suspend(false)
	}
}

/**
 * The state as the JSON the page reads: its flags are booleans there.
 * @param {Map} State
 * @returns {String}
 */
ShortcutSequencesEditorJson(State) {
	global JSON_TRUE, JSON_FALSE
	Flag := (Value) => Value ? JSON_TRUE : JSON_FALSE
	Out := State.Clone()
	Out["bindings"] := []
	for Binding in State["bindings"] {
		Row := Binding.Clone()
		for Name in ["swallow", "shipped", "changed"]
			Row[Name] := Flag(Row[Name])
		Out["bindings"].Push(Row)
	}
	Out["settings"] := State["settings"].Clone()
	Out["settings"][ConfigLeaf.SHOW_HINTS] := Flag(State["settings"][ConfigLeaf.SHOW_HINTS])
	Out["layout_switch"] := Map("pairs", State["layout_switch"]["pairs"], "stopped", Flag(State["layout_switch"]["stopped"]))
	return WorkflowJsonEncode(Out)
}

; Names a trigger: its steps, how many times a repeated tap is pressed, and that
; the two keys of a release are let go together.
ShortcutSequencesTriggerLabel(Trigger, Leader := "") {
	Parsed := ShortcutSequenceParse(Trigger)
	if Parsed.Has("refusal")
		throw ValueError("sequence display: " . Parsed["refusal"], -1)
	if Parsed["kind"] == "release"
		return _ShortcutSequencesFill(t("shortcut_sequences.editor.released"), Map("keys", KeyNameModifiersLabel(Parsed["steps"])))
	Keys := ShortcutSequencesPathLabel(Parsed["steps"], Leader)
	return Parsed["kind"] != "taps" ? Keys
		: _ShortcutSequencesFill(t("shortcut_sequences.editor.times"), Map("keys", Keys, "n", String(Parsed["count"])))
}

/**
 * What the tap-holds take from the lone modifier taps.
 * @returns {Map} "claimed", Array of { role, key, label? }, and "free_roles".
 */
ShortcutSequencesClaimedModifiers() {
	global SHORTCUT_SEQUENCES_MODIFIER_ROLES, SHORTCUT_SEQUENCES_TAP_HOLD_IDS, TapHold
	Claimed := [], Free := Map()
	for Name, Role in SHORTCUT_SEQUENCES_MODIFIER_ROLES {
		if !_ShortcutSequencesTapHoldTaps(Name) {
			Free[Role] := true
			continue
		}
		KeyId := SHORTCUT_SEQUENCES_TAP_HOLD_IDS[Name]
		Entry := Map("role", Role, "key", KeyId)
		if TapHoldTapAction(TapHold, KeyId) != ""
			Entry["label"] := TapHoldCurrentTapLabel(KeyId)
		Claimed.Push(Entry)
	}
	Roles := []
	for Role, _ in Free
		Roles.Push(Role)
	return Map("claimed", Claimed, "free_roles", Roles)
}

; Writes rows to config.toml, then has the running shortcuts read them.
_SequenceEditorWrite(Updates) {
	global ConfigurationFile
	if ConfigCommitBuilt(ConfigurationFile, "the shortcut sequences", () => { updates: Updates }) != true
		return false
	ShortcutSequencesReload(ParseConfigTomlFile(ConfigurationFile))
	return true
}

; Lets every key through while the page records: the sequence hotkeys and
; watchers stop, and start again from the file.
_SequenceEditorSuspend(On) {
	global ConfigurationFile
	if On
		ShortcutSequencesStop()
	else
		ShortcutSequencesReload(ParseConfigTomlFile(ConfigurationFile))
}

; The picker's items, an action that needs a value greyed with the reason.
_SequenceEditorPickerItems() {
	Items := GestureActionPickerItems()
	for Item in Items {
		if Item.Type == "action" && GestureActionParameterSpec(Item.Id) != ""
			Item.Disabled := true, Item.Hint := t("shortcut_sequences.editor.needs_value")
	}
	return Items
}

; Opens the shared action picker for a trigger.
_SequenceEditorPick(Trigger, Current, OnPicked) {
	return ShowActionPicker(ShortcutSequencesTriggerLabel(Trigger), Current,
		(Action) => GestureActionParameterSpec(Action) == "" && OnPicked.Call(Action), false, "", 0,
		_SequenceEditorPickerItems()) == true
}

; The assigned keyboard slots, which a first step may not take.
_SequenceEditorSlots() {
	global KeyboardShortcutAssignments
	Slots := []
	if IsSet(KeyboardShortcutAssignments) {
		for Slot, Action in KeyboardShortcutAssignments {
			if Action != "none" && Action != ""
				Slots.Push(Slot)
		}
	}
	return Slots
}

/**
 * Opens the editor, or brings forward the one already open.
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether a window is open.
 */
ShortcutSequencesEditor_Open(OpenFn := 0) {
	global ConfigurationFile
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen("shortcut_sequences_editor", Opts)
	Window := { Host: 0 }
	Session := ShortcutSequencesEditorSession(Map(
		"read", () => ParseConfigTomlFile(ConfigurationFile),
		"write", _SequenceEditorWrite,
		"pick", _SequenceEditorPick,
		"label", (Action) => GestureActionDisplayLabel(Action),
		"slots", _SequenceEditorSlots,
		"claimed", ShortcutSequencesClaimedModifiers,
		"rows", () => ManifestFeaturesForSection(ConfigKey.SHORTCUTS_SEQUENCES),
		"default", (Key) => ManifestDefaultFor(Key),
		"presets", (Key) => ManifestFindEntryByPath(Key)["preset_values"],
		"suspend", _SequenceEditorSuspend,
		"layout_switch", () => Map("pairs", LayoutSwitchPairs(LayoutSwitchHotkey()), "stopped", true),
		"push", (State) => _SequenceEditorPush(Window.Host, State)))
	LoggerInfo("ShortcutSequencesEditor", "Opening the shortcut sequence editor.")
	; A configuration window opens while paused, as the menu does (EDD-1).
	Host := OpenFn.Call(Map("RunsWhilePaused", true,
		"OnReady", (ReadyHost) => (Window.Host := ReadyHost, ShortcutSequencesEditor_Deliver(ReadyHost, Session, "ready")),
		"OnMessage", (MessageHost, Message) => (Window.Host := MessageHost, ShortcutSequencesEditor_Deliver(MessageHost, Session, Message)),
		"OnClosed", (*) => Session.Close()))
	return IsObject(Host)
}

; Hands a state to the page.
_SequenceEditorPush(Host, State) {
	Host.Eval("window.receiveShortcutSequences(" . ShortcutSequencesEditorJson(State) . ")")
}

/**
 * Hands one page message to its session and carries out the answer.
 * @param {Object} Host The window's WebViewHost.
 * @param {ShortcutSequencesEditorSession} Session
 * @param {String|Map} Message
 */
ShortcutSequencesEditor_Deliver(Host, Session, Message) {
	Result := Session.Handle(Message)
	if Result["close"] {
		Host.Close()
		LoggerInfo("ShortcutSequencesEditor", "Shortcut sequence editor closed.")
		return
	}
	if Result["reply"] is Map
		_SequenceEditorPush(Host, Result["reply"])
}
