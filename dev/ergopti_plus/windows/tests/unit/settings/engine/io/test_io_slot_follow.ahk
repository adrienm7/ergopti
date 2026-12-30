; tests/unit/settings/engine/io/test_io_slot_follow.ahk

; ==============================================================================
; MODULE: Keyboard and script slots following changes
; DESCRIPTION:
; Which hotkeys are bound, switched or released when slots, the category or
; the AI switch change, and what the script chord commands answer.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body with private assignments and a recording registrar, then restores
; the slot bindings, the Win broker's records and the category gates.
_TIOK_With(Assignments, Body) {
	global KeyboardShortcutAssignments, CategoryEnabled
	SavedAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	SavedGates := CategoryEnabled
	Bindings := _KeyboardShortcutBindings(), SavedBindings := Bindings.Clone()
	Ai := _KeyboardShortcutAiHandles(), SavedAi := Ai.Clone()
	State := StarSlotState(), SavedState := State.Clone()
	Scope := _MNU_Scope()
	try {
		KeyboardShortcutAssignments := Assignments.Clone()
		CategoryEnabled := CategoryEnabled.Clone()
		CategoryEnabled["Shortcuts"] := true
		Bindings.Clear(), Ai.Clear()
		State["initialized"] := false
		State["ordinary_handles"] := Map(), State["ordinary_physical"] := Map()
		Body.Call(Scope)
	} finally {
		Scope.Restore()
		KeyboardShortcutAssignments := IsSet(SavedAssignments) ? SavedAssignments : unset
		CategoryEnabled := SavedGates
		Bindings.Clear(), Ai.Clear()
		for Key, Value in SavedBindings
			Bindings[Key] := Value
		for Key, Value in SavedAi
			Ai[Key] := Value
		State.Clear()
		for Key, Value in SavedState
			State[Key] := Value
	}
}

_TIOK_Case(Name, Assignments, Body) {
	Test("io slot follow: " . Name, _TIOK_With.Bind(Assignments, Body))
}

_TIOK_Record(List, Handle, Enabled) {
	List.Push(Handle . "=" . (Enabled ? "on" : "off"))
	return true
}

_TIOK_Joined(List) {
	Text := ""
	for Item in List
		Text .= (Text == "" ? "" : ",") . Item
	return Text
}





; ===================================
; ===================================
; ======= 2/ Binding at start =======
; ===================================
; ===================================

_TIOK_ExplicitPhysicalSlot(Scope) {
	KeyboardShortcutsBindAll()
	AssertTrue(_KeyboardShortcutBindings().Has("meta_SC027"), "the broker's slot is recorded")
	AssertEqual("broker", _KeyboardShortcutBindings()["meta_SC027"]["kind"])
}
_TIOK_Case("an emptied physical Win slot still belongs to the broker", Map("meta_SC027", "none"),
	_TIOK_ExplicitPhysicalSlot)

_TIOK_OwnHotkey(Scope) {
	Chords := []
	Scope.Stub(HotkeyRegistrarBind, (Chord, Callback) => (Chords.Push(Chord), "io-slot-handle"))
	KeyboardShortcutsBindAll()
	AssertEqual(1, Chords.Length, "a slot off the layout takes its own hotkey")
	Binding := _KeyboardShortcutBindings()["meta_capslock"]
	AssertEqual("handle", Binding["kind"])
	AssertEqual("io-slot-handle", Binding["handle"])
	AssertEqual("io-slot-handle", StarSlotState()["ordinary_handles"].Get("meta_capslock", ""),
		"the Win broker can take that hotkey over")
}
_TIOK_Case("a Win slot with its own hotkey is known to the broker", Map("meta_capslock", "tab_next"),
	_TIOK_OwnHotkey)

_TIOK_EmptiedSlotStaysUnbound(Scope) {
	Chords := []
	AssertTrue(KeyboardShortcutsFollowCategory((*) => true, (Chord, *) => (Chords.Push(Chord), "h"),
		(*) => true))
	AssertEqual(0, Chords.Length, "an emptied slot takes no hotkey when the category comes on")
}
_TIOK_Case("the category switch binds no emptied slot", Map("primary_b", "none"), _TIOK_EmptiedSlotStaysUnbound)





; ===============================
; ===============================
; ======= 3/ Live changes =======
; ===============================
; ===============================

_TIOK_BrokerKeepsOtherHotkeys(Scope) {
	Calls := [], Restarts := []
	Scope.Stub(HotkeyRegistrarSetEnabled, _TIOK_Record.Bind(Calls))
	_KeyboardShortcutRecordBinding("primary_shift_v", "handle", "ctrl-handle")
	_KeyboardShortcutRecordBinding("meta_capslock", "handle", "win-handle")
	AssertTrue(KeyboardShortcutsFollowBroker((*) => (Restarts.Push(1), true)))
	AssertEqual("win-handle=off", _TIOK_Joined(Calls), "only Win hotkeys follow the broker")
	AssertFalse(KeyboardShortcutsFollowBroker((*) => (Restarts.Push(1), false)), "a refused restart is told")
	AssertEqual(2, Restarts.Length, "the given restart is the one used")
}
_TIOK_Case("a broker restart touches only the Win slots' hotkeys",
	Map("primary_shift_v", "none", "meta_capslock", "none"), _TIOK_BrokerKeepsOtherHotkeys)

; However config.toml spells [shortcuts.keyboard], the broker is told the same slots.
_TIOK_BrokerReadsEverySpelling(Scope) {
	global ConfigurationFile
	Saved := ConfigurationFile
	Path := A_Temp . "\io_slot_spelling_" . A_TickCount . ".toml"
	try {
		StarSlotState()["initialized"] := true
		ConfigurationFile := Path
		for Text in ['[shortcuts.keyboard]`nmeta_a = "tab_next"`n', '[shortcuts]`nkeyboard.meta_a = "tab_next"`n',
			'shortcuts.keyboard.meta_a = "tab_next"`n', '[shortcuts]`nkeyboard = { meta_a = "tab_next" }`n'] {
			FileOpen(Path, "w", "UTF-8-RAW").Write(Text)
			Told := 0
			AssertTrue(KeyboardShortcutsFollowBroker((Record, Present) => (Told := Present, true)))
			AssertEqual("tab_next", Told.Get("meta_a", ""), Text)
			AssertEqual(1, Told.Count, Text)
		}
		FileOpen(Path, "w", "UTF-8-RAW").Write("[gestures]`n")
		AssertTrue(KeyboardShortcutsFollowBroker((Record, Present) => (Told := Present, true)))
		AssertEqual(0, Told.Count, "a file without the table stores no slot")
		FileOpen(Path, "w", "UTF-8-RAW").Write("[shortcuts]`nkeyboard..meta_a = 1`n")
		Told := 0
		AssertFalse(KeyboardShortcutsFollowBroker((Record, Present) => (Told := Present, true)))
		AssertEqual(0, Told, "a file that cannot be decoded changes nothing")
		FileDelete(Path)
		AssertTrue(KeyboardShortcutsFollowBroker((Record, Present) => (Told := Present, true)))
		AssertEqual(0, Told.Count, "nor does a missing file store a slot")
	} finally {
		ConfigurationFile := Saved
		if FileExist(Path)
			FileDelete(Path)
	}
}
_TIOK_Case("the broker reads every spelling of the stored slots", Map(), _TIOK_BrokerReadsEverySpelling)

_TIOK_PhysicalOwnerFollows(Scope) {
	Seen := []
	Slot := PhysicalSlots.PREFIX . "io_probe"
	; The class owns Follow: put its own descriptor back, a delete would remove it.
	Original := PhysicalShortcutDelivery.GetOwnPropDesc("Follow")
	PhysicalShortcutDelivery.DefineProp("Follow",
		{ Call: (This, S, A, *) => (Seen.Push(S . "=" . A), true) })
	try {
		AssertTrue(KeyboardShortcutApplyLive(Slot, "tab_next", (*) => true))
		AssertEqual(Slot . "=tab_next", _TIOK_Joined(Seen), "the delivery owner follows the slot")
	} finally PhysicalShortcutDelivery.DefineProp("Follow", Original)
}
_TIOK_Case("a physical slot is handed to its delivery owner", Map(), _TIOK_PhysicalOwnerFollows)

_TIOK_AiHotkeyFollowsTheSwitch(Scope) {
	global KeyboardShortcutAssignments
	Calls := []
	_KeyboardShortcutRecordBinding("primary_shift_v", "handle", "ai-handle")
	AssertTrue(KeyboardShortcutApplyLive("primary_shift_v", "llm_io_probe", (*) => true))
	KeyboardShortcutAssignments["primary_shift_v"] := "llm_io_probe"
	Scope.Stub(LLM_Menu_AiEnabled, (*) => false)
	AssertTrue(KeyboardShortcutsFollowAiSwitch(_TIOK_Record.Bind(Calls)))
	AssertEqual("ai-handle=off", _TIOK_Joined(Calls), "switching the AI off releases the chord")
}
_TIOK_Case("a slot given an AI action follows the AI switch", Map(), _TIOK_AiHotkeyFollowsTheSwitch)

_TIOK_RefusedToggleIsLogged(Scope) {
	_KeyboardShortcutRecordBinding("primary_shift_v", "handle", "stuck-handle")
	Log := _TIOC_Logged(() => AssertFalse(KeyboardShortcutApplyLive("primary_shift_v", "tab_next", (*) => false)))
	AssertContains(Log, "Slot 'primary_shift_v' could not be turned on live.")
}
_TIOK_Case("a hotkey that refuses to follow is logged", Map(), _TIOK_RefusedToggleIsLogged)

_TIOK_UnappliedCommandReloads(Scope) {
	global ConfigurationFile, KeyboardShortcutAssignments
	Fixture := _ScopeOwnerFixture()
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Rebuilds := []
	try {
		ConfigurationFile := Fixture.path
		; A physical record on an ordinary slot cannot be applied live.
		_KeyboardShortcutRecordBinding("primary_shift_v", "physical")
		Before := _MLA_ReloadCount()
		SetKeyboardShortcutAction("primary_shift_v", "tab_next", () => (Rebuilds.Push(1), 1))
		AssertEqual(Before + 1, _MLA_ReloadCount(), "the saved choice takes effect by a reload")
		AssertEqual(0, Rebuilds.Length)
	} finally {
		ConfigurationFile := IsSet(Saved) ? Saved : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
_TIOK_Case("a slot change that cannot apply live reloads", Map(), _TIOK_UnappliedCommandReloads)





; =======================================
; =======================================
; ======= 4/ Catalogue and labels =======
; =======================================
; =======================================

_TIOK_NoManifestJudgesNothing() {
	global _MANIFEST_SECTION_INDEX
	AssertTrue(KeyboardSlotCatalogueIds() is Array, "the shipped manifest publishes its slots")
	Saved := _MANIFEST_SECTION_INDEX
	try {
		_MANIFEST_SECTION_INDEX := Map()
		AssertEqual(0, KeyboardSlotCatalogueIds(), "an incomplete set must judge nothing")
	} finally _MANIFEST_SECTION_INDEX := Saved
}
Test("io slot follow: without the manifest no slot is judged", _TIOK_NoManifestJudgesNothing)

_TIOK_UnknownGroup() {
	Caught := ""
	try _KeyboardSlotFamilyLabel("no_such_group_")
	catch ValueError as Err
		Caught := Err.Message
	AssertContains(Caught, "The keyboard-slot group names no modifier.")
}
Test("io slot follow: a group without modifiers is refused by name", _TIOK_UnknownGroup)





; ================================
; ================================
; ======= 5/ Script chords =======
; ================================
; ================================

_TIOK_ChordsBecomeKnown() {
	global _IniCache, ScriptShortcutChordsRead
	SavedCache := _IniCache
	SavedRead := IsSet(ScriptShortcutChordsRead) ? ScriptShortcutChordsRead : unset
	try {
		_IniCache := Map()
		ScriptShortcutChordsRead := unset
		AssertFalse(ScriptShortcutChordsAreRead())
		ReadScriptShortcutsConfig()
		AssertTrue(ScriptShortcutChordsAreRead(), "the tray hint may now name the chords")
	} finally {
		_IniCache := SavedCache
		ScriptShortcutChordsRead := IsSet(SavedRead) ? SavedRead : unset
	}
}
Test("io slot follow: reading the configuration makes the script chords known",
	_TIOS_With.Bind(_TIOK_ChordsBecomeKnown))

_TIOK_Refusals() {
	Messages := []
	for Attempt in [() => ScriptShortcutPausedChordsParse(5), () => ScriptShortcutScopeRows("reset")] {
		try Attempt.Call()
		catch ValueError as Err
			Messages.Push(Err.Message)
	}
	AssertEqual(2, Messages.Length)
	AssertContains(Messages[1], "The paused script chords are not text.")
	AssertContains(Messages[2], "Unknown script shortcut scope mode.")
}
Test("io slot follow: bad script chord inputs are refused by name", _TIOK_Refusals)

_TIOK_RefusedRebuildIsLogged() {
	Log := _TIOC_Logged(() => AssertTrue(MenuFollowLiveChange("IoProbe", () => 0)))
	AssertContains(Log, "The setting changed live, but the tray rebuild was refused")
}
Test("io slot follow: a refused tray rebuild is logged", _TIOK_RefusedRebuildIsLogged)

_TIOK_ScopeAsksItsBackup() {
	Fixture := _ScopeOwnerFixture()
	Asked := []
	try {
		AssertFalse(ScriptShortcutsApplyScope("clear", Map("path", Fixture.path, "stamp", "io-probe",
			"backup", (Path, Text) => (Asked.Push(Path), false), "notify", (*) => 0, "rebuild", (*) => 1)),
			"no scope is applied without its backup")
		AssertEqual(1, Asked.Length, "the given backup writer is the one asked")
		AssertTrue(FSUtf8ExactMatches(Fixture.path, Fixture.source), "the file is unchanged")
	} finally _ScopeOwnerCleanup(Fixture)
}
Test("io slot follow: a script chord scope without a backup changes nothing",
	_TIOS_With.Bind(_TIOK_ScopeAsksItsBackup))
