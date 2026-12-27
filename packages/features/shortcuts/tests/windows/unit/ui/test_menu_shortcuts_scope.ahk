; tests/unit/shortcuts/ui/test_menu_shortcuts_scope.ahk

; ==============================================================================
; MODULE: Shortcuts Scope Applied Live (Windows)
; DESCRIPTION:
; The state « restore » and « clear » publish without a reload, what follows a
; settled scope, and when a slot that cannot follow leaves the reload instead.
; ==============================================================================

#Requires AutoHotkey v2.0

_SMS_Keyboard(Body) {
	global KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS
	OldAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	OldDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	try {
		KeyboardShortcutAssignments := Map("meta_a", "copy", "meta_b", "copy", "meta_c", "copy")
		KEYBOARD_SHORTCUT_DEFAULTS := Map("meta_a", "paste", "meta_d", "none")
		Body.Call()
	} finally {
		KeyboardShortcutAssignments := IsSet(OldAssignments) ? OldAssignments : unset
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(OldDefaults) ? OldDefaults : unset
	}
}

_SMS_KeyboardRows() {
	Check() {
		global KeyboardShortcutAssignments
		Section := ConfigKey.SHORTCUTS_KEYBOARD
		Changes := Map()
		Result := _SC_ScopeKeyboardCandidate([
			{ Section: "shortcuts.other", Key: "meta_b", Value: "paste" },
			{ Section: Section, Key: "meta_a", Delete: 1 },
			{ Section: Section, Key: "meta_b", Delete: 1 },
			{ Section: Section, Key: "meta_d", Delete: 1 },
			{ Section: Section, Key: "meta_e", Delete: 1 },
			{ Section: Section, Key: "meta_c", Value: "copy" },
			{ Section: Section, Key: "meta_f", Value: "paste" },
			{ Section: Section, Key: "meta_g", Value: "none" }], Changes)
		AssertEqual("paste", Result["meta_a"], "a deleted slot takes its shipped action")
		AssertFalse(Result.Has("meta_b"), "a deleted slot that ships nothing leaves")
		AssertEqual("none", Result["meta_d"])
		AssertEqual("none", Result["meta_e"])
		AssertEqual("copy", Result["meta_c"])
		AssertEqual("paste", Result["meta_f"])
		AssertEqual("none", Result["meta_g"])
		for Slot, Action in Map("meta_a", "paste", "meta_b", "none", "meta_f", "paste")
			AssertEqual(Action, Changes[Slot], Slot)
		AssertEqual(3, Changes.Count, "only the slots whose action changes")
		AssertEqual(3, KeyboardShortcutAssignments.Count, "the live assignments wait for the commit")
		AssertEqual("copy", KeyboardShortcutAssignments["meta_a"])
		Result := _SC_ScopeKeyboardCandidate([{ Section: Section, Key: "meta_b", Delete: 0, Value: "paste" }], Map())
		AssertEqual("paste", Result["meta_b"], "a row that does not delete writes its value")
		for Bad in ["no_such_action", 5] {
			Message := "", Extra := ""
			try _SC_ScopeKeyboardCandidate([{ Section: Section, Key: "meta_a", Value: Bad }], Map())
			catch ValueError as Err
				Message := Err.Message, Extra := Err.Extra
			AssertEqual("A Shortcuts scope row names no keyboard action.", Message, String(Bad))
			AssertEqual("meta_a", Extra)
		}
	}
	_SMS_Keyboard(Check)
}
Test("shortcuts scope: the keyboard slots it leaves follow its rows", _SMS_KeyboardRows)

_SMS_FeatureRows() {
	Desired := Map("shortcuts", Map("personal", Map("tool", true)), "leaf", 1)
	for Sample in [["shortcuts.personal", "tool", true], ["shortcuts", "personal", true],
		["shortcuts.personal", "other", false], ["shortcuts.absent", "tool", false],
		["shortcuts.personal.tool", "x", false], ["leaf", "x", false], ["absent", "tool", false]]
		AssertEqual(Sample[3], !!_SC_ScopeRowNamesFeature(Desired, { Section: Sample[1], Key: Sample[2] }),
			Sample[1] . " " . Sample[2])
}
Test("shortcuts scope: a row is a feature only when the desired tree holds it", _SMS_FeatureRows)

; Runs Body with every global the live state reads and publishes, restored after.
_SMS_LiveState(Body) {
	global Features, KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS, ScriptShortcutAssignments
	global ScriptShortcutChordsOn, TapKeyAssignments, GestureActionParameters, CategoryEnabled
	global KeyCombinationChords, KeyCombinationChordConfig
	OldFeatures := Features, OldCategories := CategoryEnabled, OldTaps := TapKeyAssignments
	OldKeyboard := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	OldDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	OldScript := IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset
	OldChords := IsSet(ScriptShortcutChordsOn) ? ScriptShortcutChordsOn : unset
	OldParameters := IsSet(GestureActionParameters) ? GestureActionParameters : unset
	OldCombos := IsSet(KeyCombinationChords) ? KeyCombinationChords : unset
	OldComboConfig := IsSet(KeyCombinationChordConfig) ? KeyCombinationChordConfig : unset
	OldGate := MasterGateState()["features"]
	OldCaps := CapsWordAutoOff.Values, OldPolicy := CapsWordAutoOff.Configured
	try {
		Features := ManifestBuildFeaturesMap()
		MasterGateState()["features"] := _HSDeepCloneMap(Features)
		CategoryEnabled := CategoryEnabled.Clone()
		CategoryEnabled["KeyCombinations"] := true
		KeyboardShortcutAssignments := Map("meta_b", "copy")
		KEYBOARD_SHORTCUT_DEFAULTS := Map()
		ScriptShortcutAssignments := Map("script_altgr_enter", "none"), ScriptShortcutChordsOn := false
		TapKeyAssignments := Map()
		GestureActionParameters := Map()
		Body.Call()
	} finally {
		Features := OldFeatures, CategoryEnabled := OldCategories, TapKeyAssignments := OldTaps
		KeyboardShortcutAssignments := IsSet(OldKeyboard) ? OldKeyboard : unset
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(OldDefaults) ? OldDefaults : unset
		ScriptShortcutAssignments := IsSet(OldScript) ? OldScript : unset
		ScriptShortcutChordsOn := IsSet(OldChords) ? OldChords : unset
		GestureActionParameters := IsSet(OldParameters) ? OldParameters : unset
		KeyCombinationChords := IsSet(OldCombos) ? OldCombos : unset
		KeyCombinationChordConfig := IsSet(OldComboConfig) ? OldComboConfig : unset
		MasterGateState()["features"] := OldGate
		CapsWordAutoOff.Values := OldCaps, CapsWordAutoOff.Configured := OldPolicy
	}
}

_SMS_Image(Path, Content) => { path: Path, image: Map("content", Content) }

_SMS_PublishesTheImage() {
	Check() {
		global KeyboardShortcutAssignments, ScriptShortcutAssignments, ScriptShortcutChordsOn, TapKeyAssignments
		global KEY_COMBINATION_TAP_SECTION, KEY_COMBINATION_HOLD_SECTION
		Path := "C:\smsfixture\config.toml"
		Content := '[shortcuts.tap_keys]`nnumber_row_left = "copy"`n'
			. '[shortcuts.caps_word]`nidle_timeout_seconds = 0`n'
		Rows := [{ Section: ConfigKey.SHORTCUTS_KEYBOARD, Key: "meta_b", Value: "paste" },
			{ Section: ConfigKey.SHORTCUTS_KEYBOARD, Key: "meta_zz", Value: "copy" },
			{ Section: ConfigKey.SHORTCUTS_SCRIPT_CONTROL, Key: "script_altgr_enter", Value: "copy" }]
		Changes := Map()
		Publish := ShortcutsScopeLiveState(Path, Changes, Rows,
			[_SMS_Image("C:\other.toml", "[shortcuts.tap_keys]`n"), _SMS_Image(StrUpper(Path), Content)])
		AssertEqual("copy", KeyboardShortcutAssignments["meta_b"], "nothing moves before the commit")
		AssertEqual("paste", Changes["meta_b"])
		AssertEqual("copy", Changes["meta_zz"], "a slot the manifest does not declare is taken as written")
		AssertEqual(true, Publish.Call())
		AssertEqual("paste", KeyboardShortcutAssignments["meta_b"])
		AssertEqual("copy", KeyboardShortcutAssignments["meta_zz"])
		AssertEqual("copy", ScriptShortcutAssignments["script_altgr_enter"])
		AssertFalse(ScriptShortcutChordsOn, "the chord switch is left as it was")
		AssertEqual("copy", TapKeyAssignments["number_row_left"], "the tap keys are read from the written file")
		AssertEqual(0, CapsWordAutoOffValues()["idle_timeout_seconds"], "and so is CapsWord")
	}
	_SMS_LiveState(Check)
}
Test("shortcuts scope: the live state is what the written config.toml says, published at once", _SMS_PublishesTheImage)

_SMS_UndeclaredRows() {
	Check() {
		global KEY_COMBINATION_TAP_SECTION, KEY_COMBINATION_HOLD_SECTION
		Path := "C:\smsfixture\config.toml"
		Images := [_SMS_Image(Path, "[script]`n")]
		for Section in [ConfigKey.SHORTCUTS_KEYBOARD, KEY_COMBINATION_TAP_SECTION, KEY_COMBINATION_HOLD_SECTION,
			ConfigLeaf.MOD_COMBOS, ConfigLeaf.MOD_COMBOS . ".sms_pair"] {
			Publish := ShortcutsScopeLiveState(Path, Map(), [{ Section: Section, Key: "sms_unknown", Delete: 1 }], Images)
			AssertTrue(HasMethod(Publish, "Call"), Section)
		}
		for Section in [ConfigLeaf.MOD_COMBOS . "_like", "sms.unknown"] {
			Rows := [{ Section: Section, Key: "sms_unknown", Value: 1 }]
			AssertThrows(() => ShortcutsScopeLiveState(Path, Map(), Rows, Images),
				"a row no reader owns refuses the scope: " . Section)
		}
	}
	_SMS_LiveState(Check)
}
Test("shortcuts scope: keyboard and combination rows are taken, unknown ones refuse", _SMS_UndeclaredRows)

_SMS_NoImage() {
	Path := "C:\smsfixture\config.toml"
	for Images in [[], [_SMS_Image("C:\other.toml", "x = 1")], [_SMS_Image(Path, "")], [_SMS_Image(Path, 5)]] {
		Message := ""
		try ShortcutsScopeLiveState(Path, Map(), [], Images)
		catch Error as Err
			Message := Err.Message
		AssertEqual("The Shortcuts scope rendered no config.toml image.", Message)
	}
}
Test("shortcuts scope: a scope that rendered no config.toml is refused", _SMS_NoImage)

_SMS_RunLive() {
	global ConfigurationFile
	for Status in ["committed", "refused", "pending"] {
		Seen := { Options: 0, Follows: [] }
		Options := Map("path", "C:\sms\config.toml")
		Options["follow"] := _SMS_Follow.Bind(Seen)
		Receipt := ShortcutsScopeRunLive("clear", Options, _SMS_Run.Bind(Seen, Status))
		AssertEqual(Status, Receipt["status"], "the scope's receipt is returned")
		AssertTrue(HasMethod(Seen.Options["live"], "Call"), "the transaction is told the live state")
		AssertEqual(Status == "committed" ? 1 : 0, Seen.Follows.Length, Status . ": followed only once committed")
		if Seen.Follows.Length
			AssertTrue(Seen.Follows[1] is Map)
	}
	Seen := { Options: 0, Follows: [] }
	ShortcutsScopeRunLive("clear", Map("live", 0, "follow", _SMS_Follow.Bind(Seen)), _SMS_Run.Bind(Seen, "refused"))
	AssertEqual(0, Seen.Options["live"], "a caller's own live choice is kept")
}
_SMS_Run(Seen, Status, Options) {
	Seen.Options := Options
	return Map("status", Status)
}
_SMS_Follow(Seen, Changes) {
	Seen.Follows.Push(Changes)
	return true
}
Test("shortcuts scope: a committed scope is followed live, a refused one is not", _SMS_RunLive)

; The live state the default binds reads the caller's own file.
_SMS_RunLiveBindsTheStore() {
	Check() {
		Path := "C:\smsfixture\config.toml"
		Seen := { Options: 0, Follows: [] }
		ShortcutsScopeRunLive("clear", Map("path", Path, "follow", _SMS_Follow.Bind(Seen)), _SMS_Run.Bind(Seen, "refused"))
		Publish := Seen.Options["live"].Call([{ Section: ConfigKey.SHORTCUTS_KEYBOARD, Key: "meta_b", Value: "paste" }],
			[_SMS_Image(Path, "[script]`n")])
		AssertTrue(HasMethod(Publish, "Call"))
	}
	_SMS_LiveState(Check)
}
Test("shortcuts scope: the live state reads the store the scope rewrites", _SMS_RunLiveBindsTheStore)

_SMS_ApplyKeepsCallerOptions() {
	for Command in [MenuCommand.SCOPE_RESTORE, MenuCommand.SCOPE_CLEAR] {
		Options := Map("path", "Z:\sms\absent\config.toml", "backup", (*) => false, "notify", (*) => 0)
		Receipt := _SC_ScopeCommands(Options)[Command].Call()
		AssertEqual("refused", Receipt["status"])
		AssertEqual(3, Options.Count, "the scope adds nothing to the caller's options")
	}
}
Test("shortcuts scope: applying a scope leaves the caller's options as they were", _SMS_ApplyKeepsCallerOptions)

; Runs Body(Path, Rebuilds) over an owned config.toml with the Shortcuts
; category off, so following binds no hotkey.
_SMS_Followable(Source, Body) {
	global ConfigurationFile, KeyboardShortcutAssignments, CategoryEnabled, SHORTCUT_SEQUENCES_RUNTIME
	global CapsWordEnabled, _Stub_ReloadRefused
	AssertEqual("", SHORTCUT_SEQUENCES_RUNTIME)
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	OldKeyboard := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	OldCategories := CategoryEnabled, OldRefused := _Stub_ReloadRefused
	OldCapsOn := IsSet(CapsWordEnabled) ? CapsWordEnabled : unset
	OldArmed := CapsWordAutoOff.Armed, OldEnd := CapsWordAutoOff.EndFn
	Fixture := _ScopeOwnerFixture(Source)
	try {
		ConfigurationFile := Fixture.path
		KeyboardShortcutAssignments := Map()
		CategoryEnabled := CategoryEnabled.Clone()
		CategoryEnabled["Shortcuts"] := false
		CapsWordEnabled := false
		Rebuilds := []
		Body.Call(Rebuilds)
	} finally {
		ShortcutSequencesStop()
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		KeyboardShortcutAssignments := IsSet(OldKeyboard) ? OldKeyboard : unset
		CategoryEnabled := OldCategories, _Stub_ReloadRefused := OldRefused
		CapsWordEnabled := IsSet(OldCapsOn) ? OldCapsOn : unset
		CapsWordAutoOff.Armed := OldArmed, CapsWordAutoOff.EndFn := OldEnd
		_ScopeOwnerCleanup(Fixture)
	}
}

_SMS_Reloads() {
	global _Stub_SentText
	Count := 0
	for Entry in _Stub_SentText
		if IsObject(Entry) && Entry.HasOwnProp("kind") && Entry.kind == "reload_preserving_suspend"
			Count += 1
	return Count
}

_SMS_FollowSettled() {
	Check(Rebuilds) {
		global SHORTCUT_SEQUENCES_RUNTIME
		Generation := StarSlotState()["configuration_generation"]
		Before := _SMS_Reloads()
		AssertEqual(true, ShortcutsScopeFollow(Map(StarSlot()["id"], "copy", "meta_q", "none"),
			() => (Rebuilds.Push(1), 1)))
		AssertEqual(1, Rebuilds.Length, "the tray is rebuilt once")
		AssertEqual(Before, _SMS_Reloads(), "nothing reloads")
		AssertEqual(Generation + 1, StarSlotState()["configuration_generation"])
		AssertTrue(SHORTCUT_SEQUENCES_RUNTIME is Map, "the sequences read the restored file")
	}
	_SMS_Followable('[script]`nlog_level = "INFO"`n', Check)
}
Test("shortcuts scope: a settled scope is followed with one rebuild and no reload", _SMS_FollowSettled)

_SMS_Unsettled(Sabotage, Expected) {
	Check(Rebuilds) {
		global _Stub_ReloadRefused
		Changes := Map()
		Undo := Sabotage.Call(Changes)
		try {
			for Refused in [false, true] {
				_Stub_ReloadRefused := Refused
				Before := _SMS_Reloads()
				Logged := []
				LoggerSetTestSink((Line) => Logged.Push(Line))
				try Result := ShortcutsScopeFollow(Changes, () => (Rebuilds.Push(1), 1))
				finally LoggerClearTestSink()
				AssertEqual(!Refused, !!Result, "the reload's answer is the follow's")
				AssertEqual(Before + 1, _SMS_Reloads(), "one reload")
				AssertEqual(0, Rebuilds.Length, "no live rebuild beside it")
				Joined := ""
				for Line in Logged
					Joined .= Line . "`n"
				AssertContains(Joined, "could not follow live: reloading.")
				AssertContains(Joined, Expected)
			}
		} finally Undo.Call()
	}
	_SMS_Followable('[script]`nlog_level = "INFO"`n', Check)
}

_SMS_BreakSlot(Changes) {
	_KeyboardShortcutBindings()["sms_slot"] := Map("kind", "sms-unusable")
	Changes["sms_slot"] := "copy"
	return () => _KeyboardShortcutBindings().Delete("sms_slot")
}
_SMS_BreakCategory(Changes) {
	global KeyboardShortcutAssignments
	_KeyboardShortcutBindings()["sms_handle"] := Map("kind", "handle", "handle", "sms-no-such-handle")
	KeyboardShortcutAssignments["sms_handle"] := "copy"
	return () => _KeyboardShortcutBindings().Delete("sms_handle")
}
_SMS_BreakSequences(Changes) {
	global ConfigurationFile
	FileAppend("[shortcuts.sequence_settings]`nnext_key_timeout_ms = -1`n", ConfigurationFile, "UTF-8-RAW")
	return () => 0
}
_SMS_BreakCapsWord(Changes) {
	global CapsWordEnabled
	CapsWordEnabled := true, CapsWordAutoOff.Armed := Map(), CapsWordAutoOff.EndFn := 0
	return () => 0
}
Test("shortcuts scope: a slot that cannot follow leaves the reload", _SMS_Unsettled.Bind(_SMS_BreakSlot, "The Shortcuts scope is written"))
Test("shortcuts scope: a slot that cannot follow the category leaves the reload",
	_SMS_Unsettled.Bind(_SMS_BreakCategory, "sms_handle"))
Test("shortcuts scope: sequences that cannot restart leave the reload",
	_SMS_Unsettled.Bind(_SMS_BreakSequences, "The shortcut sequences could not take the restored settings: "))
Test("shortcuts scope: CapsWord that cannot re-arm leaves the reload",
	_SMS_Unsettled.Bind(_SMS_BreakCapsWord, "CapsWord could not take the restored auto-off settings: "))
