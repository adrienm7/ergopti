; tests/unit/settings/engine/io/test_io_slot_changes.ahk

; ==============================================================================
; MODULE: Keyboard slots changed while the driver runs
; DESCRIPTION:
; What one slot's new action, the Shortcuts category, the AI switch, the Win
; broker and the layout each change in the running hotkeys, what they leave
; alone, and the words of every refusal.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_TISL_Case(Name, Assignments, Body) {
	Test("io slot changes: " . Name, _TISB_Within(Assignments, Body))
}

; Marks Slot as the one whose hotkey the running Win broker holds.
_TISL_Claim(Slot) {
	State := StarSlotState()
	State["initialized"] := true
	State["ordinary_claim"] := Map("slot", Slot, "slots", [Slot])
}

_TISL_AiOff(Scope) {
	Scope.Stub(LLM_Menu_AiEnabled, (*) => false)
}

; A switch that records its calls and gives Answer; the registrar's own switch
; records in Scope.Switched instead, so a port that is ignored shows.
_TISL_Switch(Calls, Answer := true) {
	return (Handle, On) => (_TIOK_Record(Calls, Handle, On), Answer)
}

_TISL_Logged(Expected, Call) {
	Answer := "none"
	Log := _TIFW_Logged(() => Answer := Call.Call())
	AssertEqual(Expected, Answer ? "yes" : "no", "the answer")
	return Log
}





; ====================================
; ====================================
; ======= 2/ One slot's action =======
; ====================================
; ====================================

_TISL_OtherOwners(Scope) {
	Calls := [], Turn := _TISL_Switch(Calls)
	AssertTrue(KeyboardShortcutApplyLive("meta_star", "tab_next", Turn))
	AssertEqual("unbound", _TISB_Kind("meta_star"), "the ★ slot is the broker's own")
	Physical := PhysicalSlots.PREFIX . "io"
	AssertFalse(KeyboardShortcutApplyLive(Physical, "tab_next", Turn, , (*) => false), "a refusal is passed on")
	AssertEqual("unbound", _TISB_Kind(Physical))
	AssertTrue(KeyboardShortcutApplyLive(Physical, "tab_next", Turn, , (*) => true))
	AssertEqual("physical", _TISB_Kind(Physical))
	_KeyboardShortcutRecordBinding("meta_a", "broker")
	AssertTrue(KeyboardShortcutApplyLive("meta_a", "tab_next", Turn), "the broker asks at each press")
	_KeyboardShortcutRecordBinding("meta_capslock", "handle", "held")
	_TISL_Claim("meta_capslock")
	AssertTrue(KeyboardShortcutApplyLive("meta_capslock", "tab_next", Turn))
	AssertEqual(0, Calls.Length + Scope.Switched.Length + Scope.Bound.Length, "no hotkey of the driver's own moves")
}
_TISL_Case("a slot another owner answers keeps its hotkeys", Map(), _TISL_OtherOwners)

_TISL_OwnHotkey(Scope) {
	Calls := []
	_KeyboardShortcutRecordBinding("primary_b", "handle", "own")
	AssertTrue(KeyboardShortcutApplyLive("primary_b", "tab_next", _TISL_Switch(Calls)))
	AssertEqual("own=on", _TIOK_Joined(Calls))
	AssertEqual(0, _KeyboardShortcutAiHandles().Count, "an ordinary action does not follow the AI switch")
}
_TISL_Case("an ordinary action leaves the AI switch alone", Map(), _TISL_OwnHotkey)

_TISL_FirstAction(Scope) {
	AssertTrue(KeyboardShortcutApplyLive("primary_b", "none"))
	AssertEqual(0, Scope.Bound.Length, "an empty slot takes no hotkey")
	AssertTrue(KeyboardShortcutApplyLive("primary_b", "llm_probe", , (Chord, *) => (Scope.Bound.Push(Chord), "ai")))
	AssertEqual(ChordFormat(["ctrl"], "b")["label"], _TIOK_Joined(Scope.Bound), "a first action takes one")
	AssertEqual("ai", _KeyboardShortcutAiHandles().Get("primary_b", ""), "and an AI one follows the AI switch")
	AssertEqual("handle", _TISB_Kind("primary_b"))
	AssertTrue(KeyboardShortcutApplyLive("primary_a", "tab_next"))
	AssertEqual("primary_a", _KeyboardShortcutLayoutChords().Get("^SC01E", ""), "a key the layout moved shares its variant")
	AssertEqual("layout", _TISB_Kind("primary_a"))
	AssertEqual("", _KeyboardShortcutBindings()["primary_a"]["handle"] . _KeyboardShortcutBindings()["primary_a"]["chord"])
	AssertEqual(1, Scope.Bound.Length)
	_TISB_ForeignWinKeys(Scope)
	AssertTrue(KeyboardShortcutApplyLive("meta_b", "tab_next"))
	AssertEqual(ChordFormat(["cmd"], "sc07f")["label"], Scope.Bound[2], "a Win slot binds its physical key")
}
_TISL_Case("an unbound slot is bound by its first action", Map(), _TISL_FirstAction)

; The hotkey given to Windows runs the action of its own slot.
_TISL_BoundPress(Scope) {
	global KeyboardShortcutAssignments
	Pressed := [], Handlers := []
	Take(Chord, Callback, *) => (Handlers.Push(Callback), "held")
	Scope.Stub(RunKeyboardShortcutAction, (Slot) => Pressed.Push(Slot))
	Scope.Stub(HotkeyRegistrarBind, Take)
	KeyboardShortcutApplyLive("primary_b", "tab_next")
	Handlers[1].Call("^b")
	KeyboardShortcutAssignments := Map("primary_b", "tab_next")
	KeyboardShortcutsBindAll()
	Handlers[2].Call("^b")
	AssertEqual("primary_b,primary_b", _TIOK_Joined(Pressed), "bound live or at the start")
}
_TISL_Case("the hotkey of a slot runs that slot", Map(), _TISL_BoundPress)

_TISL_FirstActionRefused(Scope) {
	global CategoryEnabled
	Log := _TISL_Logged("yes", () => KeyboardShortcutApplyLive("no_such_slot", "tab_next"))
	AssertContains(Log, "Slot 'no_such_slot' skipped — chord not resolvable.")
	AssertEqual(0, Scope.Bound.Length, "a slot without a chord is not tried")
	Log := _TISL_Logged("yes", () => KeyboardShortcutApplyLive("primary_b", "tab_next", , (*) => ""))
	AssertContains(Log, "Failed to register hotkey 'primary_b' (" . ChordFormat(["ctrl"], "b")["label"] . ").")
	AssertEqual(0, _KeyboardShortcutBindings().Count, "nothing is recorded as bound")
	CategoryEnabled["Shortcuts"] := false
	AssertTrue(KeyboardShortcutApplyLive("primary_b", "tab_next"), "the category binds it when it opens")
	AssertEqual(0, Scope.Bound.Length)
}
_TISL_Case("a first action that cannot bind is told", Map(), _TISL_FirstActionRefused)

_TISL_FirstAiAction(Scope) {
	Calls := []
	_TISL_AiOff(Scope)
	Log := _TISL_Logged("yes", () => KeyboardShortcutApplyLive("primary_b", "llm_probe", _TISL_Switch(Calls)))
	AssertEqual("h1=off", _TIOK_Joined(Calls), "the new hotkey is held back at once")
	AssertFalse(InStr(Log, "held back"))
	Log := _TISL_Logged("no",
		() => KeyboardShortcutApplyLive("primary_shift_b", "llm_probe", _TISL_Switch(Calls, false)))
	AssertContains(Log, "Slot 'primary_shift_b' could not be held back while the AI is off.")
}
_TISL_Case("a first AI action is held back while the AI is off", Map(), _TISL_FirstAiAction)

_TISL_Command(Scope) {
	Accepted := true, Seen := []
	Assign(This, &Assignments, Domain, Section, Slot, Action, *) {
		Seen.Push(Domain . "/" . Section . "/" . Slot . "=" . Action)
		return Accepted
	}
	Scope.StubRaw(GestureAssignConfiguredAction, Assign)
	Scope.Stub(KeyboardShortcutsFollowBroker, (*) => true)
	_KeyboardShortcutRecordBinding("primary_b", "handle", "own")
	Generation := StarSlotState()["configuration_generation"]
	Log := _TISL_Logged("yes", () => SetKeyboardShortcutAction("primary_b", "tab_next", () => 0))
	AssertEqual("keyboard/" . ConfigKey.SHORTCUTS_KEYBOARD . "/primary_b=tab_next", _TIOK_Joined(Seen))
	AssertEqual(Generation + 1, StarSlotState()["configuration_generation"], "the broker's old variants stop answering")
	AssertContains(Log, "Slot 'primary_b' runs 'tab_next' from now on, without a reload.")
	AssertContains(Log, "[KeyboardShortcuts] The setting changed live, but the tray rebuild was refused")
	Scope.Stub(KeyboardShortcutsFollowBroker, (*) => false)
	Log := _TIFW_Logged(() => SetKeyboardShortcutAction("primary_b", "tab_next", () => 1))
	AssertContains(Log, "Slot 'primary_b' could not be applied live: reloading.")
	Scope.Stub(SetKeyboardShortcutAction, (Slot, Action, *) => Slot . "=" . Action)
	AssertEqual("meta_b=copy", _MakeKeyboardShortcutHandler("meta_b", "copy").Call("label", 1, 0))
}
_TISL_Case("the slot command saves, applies and tells", Map(), _TISL_Command)

_TISL_NotCommitted() {
	Seams := _TXM_Seams(), Followed := []
	try {
		Seams.Stub(GestureAssignConfiguredAction, (*) => false)
		Seams.Stub(StarSlotConfigurationChanged, () => Followed.Push("star"))
		Seams.Stub(KeyboardShortcutApplyLive, (*) => Followed.Push("live"))
		AssertEqual(0, SetKeyboardShortcutAction("primary_b", "tab_next", () => 1))
		AssertEqual(0, Followed.Length, "a choice that was not written changes no running shortcut")
	} finally Seams.Restore()
}
Test("config slot changes: a choice that could not be written is answered and applied nowhere", _TISL_NotCommitted)





; ===================================
; ===================================
; ======= 3/ The press itself =======
; ===================================
; ===================================

_TISL_Pressing(Scope) {
	Ran := []
	Scope.Stub(CapsWordAutoOffRunShortcut, (Run) => Run.Call())
	Scope.Stub(GestureInvokeAction, (Action, Binding) => Ran.Push(Action . "@" . Binding))
	for Slot in ["primary_a", "primary_b", "primary_c", "primary_d"]
		RunKeyboardShortcutAction(Slot)
	AssertEqual("tab_next@keyboard__primary_a", _TIOK_Joined(Ran), "only a catalogue action runs, with its parameters")
	_KeyboardShortcutLayoutChords()["^SC020"] := "primary_d"
	AssertFalse(KeyboardShortcutRunLayoutChord("^SC020"), "a slot without a record leaves the chord to the layout")
	_TISL_AiOff(Scope)
	Log := _TIFW_Logged(() => RunKeyboardShortcutAction("primary_e"))
	AssertContains(Log, "Slot 'primary_e' -> 'llm_generate_prediction' held back: the AI is off.")
	AssertEqual(1, Ran.Length)
}
_TISL_Case("a press runs a catalogue action only",
	Map("primary_a", "tab_next", "primary_b", "none", "primary_c", "gone", "primary_e", "llm_generate_prediction"),
	_TISL_Pressing)





; =================================================
; =================================================
; ======= 4/ The category and the AI switch =======
; =================================================
; =================================================

_TISL_Category(Scope) {
	Calls := [], Physical := PhysicalSlots.PREFIX . "io"
	for Slot in ["meta_star", Physical, "primary_b", "primary_c"]
		_KeyboardShortcutRecordBinding(Slot, "handle", Slot)
	_KeyboardShortcutRecordBinding("primary_a", "layout", "layout")
	_KeyboardShortcutRecordBinding("meta_capslock", "handle", "claimed")
	_TISL_Claim("meta_capslock")
	AssertTrue(KeyboardShortcutsFollowCategory(_TISL_Switch(Calls), , (*) => true))
	AssertEqual("primary_b=off,primary_c=on", _TIOK_Joined(Calls),
		"only the slots with a hotkey of their own move, and an emptied one stays off")
}
_TISL_Case("the category moves only the slots' own hotkeys",
	Map("meta_star", "tab_next", "physical_io", "tab_next", "primary_a", "tab_next", "primary_b", "none",
		"primary_c", "tab_next", "meta_capslock", "tab_next"), _TISL_Category)

_TISL_CategoryRefused(Scope) {
	_TISL_AiOff(Scope)
	AssertFalse(KeyboardShortcutsFollowCategory(_TISL_Switch([], false), , (*) => true),
		"a new hotkey that cannot be held back is a refusal")
}
_TISL_Case("the category answers for the slots it binds", Map("primary_b", "llm_probe"), _TISL_CategoryRefused)

_TISL_AiSwitch(Scope) {
	global CategoryEnabled
	Calls := []
	_KeyboardShortcutAiHandles()["primary_b"] := "ai"
	CategoryEnabled["Shortcuts"] := false
	AssertTrue(KeyboardShortcutsFollowAiSwitch(_TISL_Switch(Calls)))
	AssertEqual("ai=off", _TIOK_Joined(Calls), "a closed category keeps the hotkey released")
	Log := _TISL_Logged("no", () => KeyboardShortcutsFollowAiSwitch(_TISL_Switch(Calls, false)))
	AssertContains(Log, "Slot 'primary_b' could not follow the AI switch (enabled=false).")
	Log := _TISL_Logged("no", () => KeyboardShortcutsFollowAiSwitch(_TIOC_Raise.Bind("gone")))
	AssertContains(Log, "Slot 'primary_b' raised while following the AI switch: gone.")
}
_TISL_Case("the AI switch respects the category and tells its refusals", Map("primary_b", "tab_next"), _TISL_AiSwitch)





; =================================
; =================================
; ======= 5/ The Win broker =======
; =================================
; =================================

_TISL_Broker(Scope) {
	global ConfigurationFile, CategoryEnabled
	Saved := ConfigurationFile
	Told := 0, Restart := (Record, Present) => (Told := Present, true)
	Path := TestLongTemp() . "\io_slot_changes_" . A_TickCount . ".toml"
	for Slot in ["meta_a", "meta_b", "meta_c"]
		_KeyboardShortcutRecordBinding(Slot, "handle", Slot)
	try {
		ConfigurationFile := Path
		FileOpen(Path, "w", "UTF-8-RAW").Write('[shortcuts.keyboard]`nmeta_a = "tab_next"`n')
		_TISL_AiOff(Scope)
		AssertTrue(KeyboardShortcutsFollowBroker(Restart))
		AssertEqual(0, Told.Count, "a broker that never started claims nothing from the file")
		AssertEqual("meta_a=on,meta_b=off,meta_c=off", _TIOK_Joined(Scope.Switched),
			"a slot given back follows its action, and a slot without one stays off")
		CategoryEnabled["Shortcuts"] := false
		Scope.Switched.Length := 0
		KeyboardShortcutsFollowBroker(Restart)
		AssertEqual("meta_a=off,meta_b=off,meta_c=off", _TIOK_Joined(Scope.Switched), "a closed category keeps all off")
		StarSlotState()["initialized"] := true
		FileOpen(Path, "w", "UTF-8-RAW").Write("[shortcuts.keyboard`n")
		Log := _TISL_Logged("no", () => KeyboardShortcutsFollowBroker(Restart))
		AssertContains(Log, "The Win slots of '" . Path . "' cannot be read: ")
		AssertContains(Log, "The broker keeps the ones it serves.")
		FileDelete(Path)
		AssertEqual("", _TISL_Logged("yes", () => KeyboardShortcutsFollowBroker(Restart)), "a missing file is no fault")
		AssertEqual(0, Told.Count, "and stores no slot")
		Read := []
		Scope.Stub(ConfigTomlDecodeSnapshotShared, (Source) => (Read.Push(Source), { Cache: Map() }))
		KeyboardShortcutsFollowBroker(Restart)
		AssertTrue(Read.Length == 1 && Read[1] == "", "it reads as an empty configuration")
	} finally {
		ConfigurationFile := Saved
		if FileExist(Path)
			FileDelete(Path)
	}
}
_TISL_Case("slots the broker gives back follow their action", Map("meta_a", "tab_next", "meta_b", "llm_probe"),
	_TISL_Broker)





; =============================
; =============================
; ======= 6/ The layout =======
; =============================
; =============================

; Follows the layout with a release that records and gives Answer.
_TISL_Follow(Released, Answer := true, SetEnabled := 0) {
	return KeyboardShortcutsFollowLayout((Handle) => (Released.Push(Handle), Answer), SetEnabled)
}

; Slots that keep what they have, whatever the layout does.
_TISL_LayoutLeavesAlone(Scope) {
	global KeyboardShortcutAssignments
	_TISB_ForeignWinKeys(Scope)
	Bindings := _KeyboardShortcutBindings()
	for Slot in ["meta_star", PhysicalSlots.PREFIX . "io", "meta_capslock"]
		_KeyboardShortcutRecordBinding(Slot, "handle", Slot, "old chord")
	_KeyboardShortcutRecordBinding("meta_a", "broker")
	_KeyboardShortcutRecordBinding("meta_b", "handle", "meta_b", ChordFormat(["cmd"], "sc07f")["label"])
	; A hotkey recorded without a chord, on a slot that names none.
	Bindings["no_such_slot"] := Map("kind", "handle", "handle", "no_such_slot")
	_TISL_Claim("meta_capslock")
	Released := []
	AssertEqual("", _TISL_Logged("yes", () => _TISL_Follow(Released)))
	AssertEqual("", _TIOK_Joined(Released), "no hotkey is released")
	AssertEqual(0, Scope.Bound.Length, "none is taken")
	AssertEqual(6, Bindings.Count)
	AssertEqual("broker", _TISB_Kind("meta_a"))
}
_TISL_Case("a layout change leaves the slots it does not move",
	Map("meta_star", "tab_next", "physical_io", "tab_next", "meta_capslock", "tab_next", "meta_a", "tab_next",
		"meta_b", "tab_next", "no_such_slot", "tab_next", "primary_c", "none"), _TISL_LayoutLeavesAlone)

_TISL_LayoutMoves(Scope) {
	global CategoryEnabled
	; The layout's variants ask the category at each press: they are recorded even now.
	CategoryEnabled["Shortcuts"] := false
	Chords := _KeyboardShortcutLayoutChords()
	_KeyboardShortcutRecordBinding("primary_a", "handle", "own", "old chord")
	_KeyboardShortcutAiHandles()["primary_a"] := "own"
	_KeyboardShortcutRecordBinding("primary_b", "layout")
	Chords["^SC099"] := "primary_a", Chords["^SC030"] := "primary_b"
	Released := []
	AssertEqual("", _TISL_Logged("yes", () => _TISL_Follow(Released)), "a slot without a chord is passed over quietly")
	AssertEqual("own", _TIOK_Joined(Released), "the hotkey the layout replaces is released")
	AssertEqual(0, _KeyboardShortcutAiHandles().Count, "a released hotkey no longer follows the AI switch")
	AssertEqual("layout", _TISB_Kind("primary_a"))
	AssertEqual("layout", _TISB_Kind("primary_shift_a"))
	AssertEqual("unbound", _TISB_Kind("primary_b"), "an emptied slot leaves its variant")
	AssertEqual("primary_a", Chords.Get("^SC01E", ""))
	AssertEqual("primary_shift_a", Chords.Get("^+SC01E", ""), "each slot keeps its own variant")
	AssertEqual(2, Chords.Count, "the variants of before are given up")
}
_TISL_Case("a layout change moves its slots to its own keys",
	Map("primary_a", "llm_probe", "primary_shift_a", "tab_next", "primary_b", "none", "no_such_slot", "tab_next"),
	_TISL_LayoutMoves)

_TISL_LayoutRefusals(Scope) {
	Calls := [], Released := []
	_KeyboardShortcutRecordBinding("primary_a", "handle", "stuck", "old chord")
	Log := _TISL_Logged("no", () => _TISL_Follow(Released, false))
	AssertContains(Log, "Slot 'primary_a' could not release its hotkey to follow the layout.")
	AssertEqual("handle", _TISB_Kind("primary_a"), "a stuck hotkey stays known")
	_KeyboardShortcutBindings().Clear()
	_TISL_AiOff(Scope)
	KeyboardShortcutAssignments["primary_b"] := "llm_probe"
	AssertFalse(_TISL_Follow(Released, true, _TISL_Switch(Calls, false)), "a new hotkey that cannot be held back")
	AssertEqual("h2=off", _TIOK_Joined(Calls), "the given switch is the one asked")
}
_TISL_Case("a slot that cannot follow the layout is told", Map("primary_a", "tab_next", "primary_b", "tab_next"),
	_TISL_LayoutRefusals)

; The chord decides the variant: without one, the layout is not asked at all.
_TISL_LayoutWithoutChord(Scope) {
	Scope.Stub(_KeyboardSlotBoundChord, (*) => "")
	AssertEqual("", _TISL_Logged("yes", () => _TISL_Follow([])))
	AssertEqual("unbound", _TISB_Kind("primary_a"))
	AssertEqual(0, Scope.Bound.Length)
}
_TISL_Case("a layout key without a chord binds nothing", Map("primary_a", "tab_next"), _TISL_LayoutWithoutChord)
