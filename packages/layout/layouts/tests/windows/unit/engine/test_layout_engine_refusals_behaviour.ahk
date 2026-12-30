; tests/unit/layouts/engine/test_layout_engine_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Layout Engine Refusals Behavior Tests
; DESCRIPTION:
; What the layout engine's modules answer when a shipped table is damaged, when
; Windows refuses a layout, and before the settings are read. A module that reads
; its shared table once and keeps it is loaded in a child process of its own,
; where its one read answers the damaged table; the others are asked here, with
; the owners they call watched in their place (_LMDB_Watching).
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shipped tables =======
; =================================
; =================================

; A child that loads the owner of Symbol among Ports (AutoHotkey source) and
; passes when Body throws exactly Message.
_LER_ChildSource(Symbol, Ports, Body, Message) {
	global _DriverDir
	return "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
		. "#Include " . _DriverDir . "\_generated\config_keys.ahk`n" . _LEB_Owner(Symbol) . Ports . "`n"
		. "Answer := 'nothing was refused'`ntry " . Body . "`ncatch as Err`n`tAnswer := Err.Message`n"
		. "if Answer == '" . StrReplace(Message, "'", "``'") . "' {`n`tFileAppend('PASS shipped-table', '*')`n`tExitApp(0)`n}`n"
		. "FileAppend(Answer, '**')`nExitApp(1)`n"
}
_LER_Refuses(Symbol, Ports, Body, Message) => _LRPS_LevelCustody(0, false,
	_LER_ChildSource.Bind(Symbol, Ports, Body, Message), [], "PASS shipped-table")

_LER_ShortcutLetters() {
	Ports(Table) => "global _SharedDir := 'S:'`nFSReadStrict(Path) => Path`nJsonParse(Text) => " . Table
	Path := "S:\layouts\data\ergopti_shortcut_letters.json"
	for Table in ["[]", "Map()", "Map('letters', 'a')"]
		_LER_Refuses("AccentedShortcutLayoutLetter", Ports(Table), "AccentedShortcutLayoutLetter('e_acute')",
			"The Ergopti shortcut letters are malformed: " . Path)
	_LER_Refuses("AccentedShortcutLayoutLetter", Ports("Map('letters', Map())"), "AccentedShortcutLayoutLetter('e_acute')",
		"The Ergopti shortcut letter of a_grave is not one letter a-z: " . Path)
	AssertEqual("The Ergopti shortcut letters lack nothing_known.",
		_EKT_Thrown(() => AccentedShortcutLayoutLetter("nothing_known")).Message, "an accented key the shared table does not list")
}
Test("layout engine refusals: a damaged table of accented letters is refused with its path", _LER_ShortcutLetters)

_LER_Choices() {
	AssertTrue(GameKeys_Choices().Length > 1, "control: the shipped manifest declares its choices")
	AssertTrue(EmulationRecents_Count() >= 1, "control: the shipped defaults keep recent layouts")
	for Entry in ["false", "Map()", "Map('enum_values', 'physical')", "Map('enum_values', [])"]
		_LER_Refuses("GameKeys_Choices", "ManifestFindEntryByPath(Path) => " . Entry, "GameKeys_Choices()",
			"The manifest declares no layout.game_keys choices.")
	for Count in ["0", "'3'", "1.5"]
		_LER_Refuses("EmulationRecents_Count", "_LayoutRegistryReadJson(Path) => Map('emulation', Map('recent_count', " . Count . "))",
			"EmulationRecents_Count()",
			"_shared/layouts/data/defaults.json declares no whole emulation.recent_count of at least 1.")
}
Test("layout engine refusals: a manifest or defaults file without usable choices is refused by name", _LER_Choices)

_LER_CorpusText() {
	AssertTrue(LayoutEditorWindow_CorpusTextSettings()["max_bytes"] > 0, "control: the shipped settings are accepted")
	Good := Map("corpus_text_cache_folder", "'corpus'", "max_corpus_text_bytes", "5", "failures", "Map('corpus_text', 'no_text')")
	Refused(Key, Value, Folder, Message) {
		Studio := ""
		for Name, Shipped in Good
			Studio .= (A_Index > 1 ? ", " : "") . "'" . Name . "', " . (Name == Key ? Value : Shipped)
		_LER_Refuses("LayoutEditorWindow_CorpusTextSettings",
			"class RepoPaths {`n`tstatic Ids := Map('corpus', '" . Folder . "')`n}`n"
			. "_LayoutRegistryReadJson(Path) => Map('studio', Map(" . Studio . "))", "LayoutEditorWindow_CorpusTextSettings()", Message)
	}
	Refused("corpus_text_cache_folder", "'..\up'", "data/corpus", "layouts defaults: studio.corpus_text_cache_folder is not a plain name")
	Refused("", "", "data/texts", "the paths manifest's corpus folder is not named corpus")
	Refused("max_corpus_text_bytes", "0", "data/corpus", "layouts defaults: studio.max_corpus_text_bytes is not a positive integer")
	Refused("failures", "Map('corpus_text', 'No text')", "data/corpus", "layouts defaults: studio.failures.corpus_text names no refusal code")
}
Test("layout engine refusals: damaged corpus text settings are refused by name", _LER_CorpusText)

_LER_ShortcutTables() {
	Path := "\layouts\data\shortcut_layouts.json"
	Refusal(Layouts) {
		Answer := ""
		_LMDB_Watching(Map("JsonParse", (*) => Layouts), (Log) => Answer := _EKT_Thrown(() => _ShortcutLayout_Read("azerty")).Message)
		return Answer
	}
	for Layouts in [[], Map(), Map("layouts", Map()), Map("layouts", Map("azerty", Map()))] {
		Message := Refusal(Layouts)
		AssertContains(Message, "The shared table holds no azerty shortcuts: ")
		AssertContains(Message, Path, "case " . A_Index)
	}
	AssertContains(Refusal(Map("layouts", Map("azerty", Map("KeyNowhere", "a")), "keys", [])),
		"The azerty shortcuts name a key the shared key table lacks: ")
}
Test("layout engine refusals: a shortcut table without the chosen layout is refused with its path", _LER_ShortcutTables)





; ============================
; ============================
; ======= 2/ Shortcuts =======
; ============================
; ============================

_LER_ShortcutChoice() => _ETR_WithFeatures(_LER_ShortcutChoiceBody)
_LER_ShortcutChoiceBody() {
	global Features
	Features := Map("layout", Map("shortcut_layout", "azerty"))
	AssertEqual("azerty", ShortcutLayout_Choice(), "control: the live choice")
	Features := unset
	AssertEqual("own", ShortcutLayout_Choice(), "before the settings are read the layout keeps its own shortcuts")
	AssertEqual("own", ShortcutLayout_Choice(Map()), "and so it does without a layout section")
}
Test("layout engine refusals: the emulated layout keeps its own shortcuts until a choice is read", _LER_ShortcutChoice)

_LER_ShortcutStore() => _SCL_With("qwerty", Map(), _LER_ShortcutStoreBody)
_LER_ShortcutStoreBody() {
	global Features
	State := _ShortcutLayout_State(), Owner := _LayoutEmulationState()
	Err := _EKT_Thrown(() => (State["registered"] := true, ShortcutLayout_RegisterBuiltin((*) => 0, (*) => 0, (*) => 0, (*) => 0, (*) => 0)))
	AssertEqual("The shortcut layout's chords are already registered.", Err.Message)
	_LMDB_Watching(Map("WriteFeatureV2", (*) => false, "ConfigReportPersistenceFailure", (What) => "told"), (Log) => (
		AssertEqual("told", ShortcutLayout_Choose("azerty"), "a choice that is not stored is told"),
		AssertContains(_LMDB_Take(Log), "ConfigReportPersistenceFailure:the shortcut layout")))
	AssertTrue(_ShortcutLayout_Follow(Map("slots", () => true, "broker", () => true)), "control: slots and broker follow")
	Refused(Slots, Broker, Told) {
		Lines := _LSR_Logged("could not follow the shortcut layout", () => AssertFalse(_ShortcutLayout_Follow(
			Map("slots", () => Slots, "broker", () => Broker)), Told))
		AssertEqual(1, Lines.Length, "a refusal is reported")
		AssertContains(Lines[1], Told)
	}
	Refused(false, true, "slots=refused, Win broker=ok")
	Refused(true, false, "slots=ok, Win broker=refused")
	Owner["on"] := false
	AssertTrue(_ShortcutLayout_Follow(Map("slots", () => false, "broker", () => false)),
		"with the emulation off its hotkeys have nothing to follow")
}
Test("layout engine refusals: a shortcut layout that is not stored or not followed is told", _LER_ShortcutStore)

; A keyboard slot set on a chord runs its action instead of the letter.
_LER_ShortcutSlot() => _SCL_With("qwerty", Map(), _LER_ShortcutSlotBody)
_LER_ShortcutSlotBody() {
	Sent := [], Taken := true
	_LMDB_Watching(Map("KeyboardShortcutRunLayoutChord", (*) => Taken), Body)
	Body(Log) {
		_ShortcutLayout_Chord((Keys, Char) => Sent.Push(Keys), "^", "sc010")
		AssertEqual("KeyboardShortcutRunLayoutChord:^SC010", _LMDB_Take(Log))
		AssertEqual(0, Sent.Length, "the slot's action runs, and no letter is sent")
		Taken := false
		_ShortcutLayout_Chord((Keys, Char) => Sent.Push(Keys), "^", "SC010")
		AssertEqual(1, Sent.Length, "without a slot the letter goes to the application")
	}
}
Test("layout engine refusals: a slot set on a chord runs instead of the letter", _LER_ShortcutSlot)

_LER_AccentedPress() {
	AssertEqual("", AccentedShortcutResolve("^e", Map(0x10, "e_grave")), "a hotkey that names no key position is not ours")
	AssertEqual("", AccentedShortcutResolve("^SC011", Map(0x10, "e_grave")), "nor is another key's")
}
Test("layout engine refusals: a press on no accented key sends no letter", _LER_AccentedPress)





; =============================
; =============================
; ======= 3/ Number row =======
; =============================
; =============================

_LER_RowSends() {
	global _SendHook
	Saved := IsSet(_SendHook) ? _SendHook : unset
	Source := "emulated", Kind := "text"
	try {
		_SendHook := 0
		_LMDB_Watching(Map("NumberRowForegroundLayout", () => 1, "KS_CapsLockToggleState", () => false, "NumberRowEdgeText", (*) => "$",
			"_DigitRowEffectiveKey", (*) => Map("source", Source), "GetForegroundKeyboardLayout", () => 1,
			"_DigitRowSwapResolution", (*) => Map("swap", true, "source", Source, "descriptor", Map("Kind", Kind, "Text", "&")),
			"_KLE_Emit", (*) => true, "_DigitShiftSend", (*) => true), Body)
	} finally _SendHook := IsSet(Saved) ? Saved : unset
	Body(Log) {
		Sent(Fn) {
			_LMDB_Take(Log)
			Fn.Call()
			Out := ""
			for Line in Log
				if InStr(Line, "_KLE_Emit") == 1 || InStr(Line, "_DigitShiftSend") == 1
					Out .= Line
			return Out
		}
		AssertEqual("_KLE_Emit:SC029,0,0", Sent(() => _NumberRowEdgeSend(0x29, true)), "a registry layout types the edge key's other level itself")
		AssertEqual("_KLE_Emit:SC029,1,0", Sent(() => _NumberRowEdgeSend(0x29, false)))
		AssertEqual("_KLE_Emit:SC002,0,0", Sent(() => _DigitRowSwapSend(0x02)), "and its unshifted symbol")
		Source := "builtin"
		AssertEqual("_DigitShiftSend:$", Sent(() => _NumberRowEdgeSend(0x29, true)), "any other row is typed as text")
		AssertEqual("_DigitShiftSend:&", Sent(() => _DigitRowSwapSend(0x02)))
		Kind := "dead"
		Lines := _LSR_Logged("is not text", () => AssertEqual("", Sent(() => _DigitRowSwapSend(0x02)), "a dead key there types nothing"))
		AssertEqual(1, Lines.Length, "and is reported")
	}
}
Test("layout engine refusals: a swapped digit row key is typed by whichever layout owns the row", _LER_RowSends)





; ================================
; ================================
; ======= 4/ System layout =======
; ================================
; ================================

_LER_PauseDefaults() => _ETR_WithFeatures(_LER_PauseDefaultsBody)
_LER_PauseDefaultsBody() {
	global Features
	Applied := PauseLayoutSwitchState.event_applied
	try {
		Features := ManifestBuildFeaturesMap()
		_LMDB_Watching(Map("KLS_Select", (*) => 1, "WriteFeatureV2", (*) => 1, "RebuildTrayMenu", (*) => 1,
			"PauseSwitchPolicyTarget", (Settings, Event) => Event == "pause" ? "0000040c" : ""), Body)
		Features := unset
		AssertEqual("the layout settings are not loaded", _EKT_Thrown(() => PauseLayoutSwitch_Apply("pause")).Message)
	} finally PauseLayoutSwitchState.event_applied := Applied
	Body(Log) {
		AssertEqual(1, PauseLayoutSwitch_Apply("pause"))
		AssertContains(_LMDB_Take(Log), "KLS_Select:0000040c", "a pause asks Windows for the chosen layout")
		AssertEqual(1, PauseLayoutSwitch_Set("layout.pause_layout", "0000040c"))
		AssertEqual("WriteFeatureV2:Map,layout.pause_layout,0000040c|RebuildTrayMenu:", _LMDB_Take(Log), "a choice is stored, then shown")
	}
}
Test("layout engine refusals: pausing switches Windows' layout, never before the settings are read", _LER_PauseDefaults)

; Answers User32's Name with Answer(Args), every other native call with Windows'
; own. AutoHotkey resolves a literal function name to its address as it loads.
_LER_WithNative(Name, Answer, Body) {
	Address := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "user32", "Ptr"), "AStr", Name, "Ptr")
	AssertTrue(Address != 0, "PRECONDITION: " . Name . " exists")
	Call(This, Function, Args*) {
		if Function == Address || (Function is String && InStr(Function, Name))
			return Answer.Call(Args*)
		return Func.Prototype.Call.Call(This, Function, Args*)
	}
	try {
		DllCall.DefineProp("Call", { call: Call })
		Body.Call()
	} finally DllCall.DeleteProp("Call")
}

_LER_LayoutRefused() {
	Asked := []
	_LER_WithNative("LoadKeyboardLayoutW", (Kind, Klid, *) => (Asked.Push(Klid), 0), Body)
	AssertEqual(2, Asked.Length, "Windows was asked both times")
	Body() {
		Lines := _LSR_Logged("did not load the keyboard layout", () => AssertFalse(LayoutInstallActivate("a000040c"), "not activated"))
		AssertEqual(1, Lines.Length, "and it is reported")
		AssertContains(Lines[1], "a000040c")
		AssertContains(_EKT_Thrown(() => KLS_Load("a000040c")).Extra, "LoadKeyboardLayoutW refused a000040c")
	}
}
Test("layout engine refusals: a layout Windows does not load is reported by its id", _LER_LayoutRefused)
