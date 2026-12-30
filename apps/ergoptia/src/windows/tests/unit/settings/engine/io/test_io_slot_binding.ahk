; tests/unit/settings/engine/io/test_io_slot_binding.ahk

; ==============================================================================
; MODULE: From a stored keyboard slot to its hotkey
; DESCRIPTION:
; Which slots are read, which physical key and chord each one names, and who
; answers it when the driver starts: its own hotkey, the layout's variant, the
; Win broker or the physical delivery owner.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A Win key no physical registry has: its slot takes a hotkey of its own.
global _TISB_FOREIGN_SCAN := "SC07F"

; A test body: Body(Scope) with private slots, the letter A moved to another key by the
; layout, a registrar that records its calls and no physical slot to deliver.
; Scope.Bound lists "chord" per bind, Scope.Switched "handle=on|off" per switch.
_TISB_Within(Assignments, Body) {
	Run(Scope) {
		global RemappedList
		Remapped := RemappedList
		Chords := _KeyboardShortcutLayoutChords(), SavedChords := Chords.Clone()
		Scope.Bound := [], Scope.Switched := [], Scope.Handles := 0
		Bind(Chord, Callback) {
			Scope.Bound.Push(Chord)
			return InStr(Chord, "refused") ? "" : "h" . ++Scope.Handles
		}
		Scope.Stub(HotkeyRegistrarBind, Bind)
		Scope.Stub(HotkeyRegistrarSetEnabled, _TIOK_Record.Bind(Scope.Switched))
		Physical := PhysicalShortcutDelivery.GetOwnPropDesc("BindAll")
		PhysicalShortcutDelivery.DefineProp("BindAll", { Call: (*) => 0 })
		try {
			RemappedList := Map("a", "sc01e")
			Chords.Clear()
			Body.Call(Scope)
		} finally {
			PhysicalShortcutDelivery.DefineProp("BindAll", Physical)
			RemappedList := Remapped
			Chords.Clear()
			for Spec, Slot in SavedChords
				Chords[Spec] := Slot
		}
	}
	return _TIOK_With.Bind(Assignments, Run)
}

_TISB_Case(Name, Assignments, Body) {
	Test("io slot binding: " . Name, _TISB_Within(Assignments, Body))
}

; The Win key of every slot sits on a key the broker does not serve.
_TISB_ForeignWinKeys(Scope) {
	Scope.Stub(KeyboardSlotWinScan, (*) => _TISB_FOREIGN_SCAN)
}

_TISB_Kind(Slot) {
	Bindings := _KeyboardShortcutBindings()
	return Bindings.Has(Slot) ? Bindings[Slot]["kind"] : "unbound"
}





; ====================================
; ====================================
; ======= 2/ Reading the slots =======
; ====================================
; ====================================

; Runs the reader over private defaults and a private configuration cache.
_TISB_Read(Scope, Defaults, Cache) {
	global KEYBOARD_SHORTCUT_DEFAULTS, _IniCache
	SavedDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	SavedCache := _IniCache
	try {
		KEYBOARD_SHORTCUT_DEFAULTS := Defaults, _IniCache := Cache
		return _TIFW_Logged(ReadKeyboardShortcutsConfig)
	} finally {
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(SavedDefaults) ? SavedDefaults : unset
		_IniCache := SavedCache
	}
}

_TISB_Reading(Scope) {
	global KeyboardShortcutAssignments
	Defaults := Map("primary_a", "tab_next", "primary_b", "tab_previous")
	AssertEqual("", _TISB_Read(Scope, Defaults, Map()), "a file without the section is no fault")
	AssertEqual("tab_next", KeyboardShortcutAssignments["primary_a"], "each shipped slot starts on its preset")
	Log := _TISB_Read(Scope, Defaults, Map(ConfigKey.SHORTCUTS_KEYBOARD,
		Map("primary_a", "", "meta_b", "none", "primary_f1", "tab_next")))
	AssertEqual("tab_next", KeyboardShortcutAssignments["primary_a"], "an empty value is no choice")
	AssertContains(Log, "Keyboard slot 'primary_a' has unknown action ''")
	AssertFalse(InStr(Log, "'primary_b'"), "a slot the file leaves out is no fault")
	AssertEqual("none", KeyboardShortcutAssignments["meta_b"], "an added slot is read back")
	AssertFalse(KeyboardShortcutAssignments.Has("primary_f1"))
	AssertContains(Log,
		"Keyboard slot 'primary_f1' is not a slot of this build; it is left for the configuration cleanup.")
}
_TISB_Case("each stored slot is taken, kept on its preset or left with a word", Map(), _TISB_Reading)

; The file may leave the whole section out: each shipped slot is still asked for.
_TISB_AskedSlots(Scope) {
	Asked := []
	Scope.Stub(IniCacheGet, (Cache, Section, Key, *) => (Asked.Push(Key), "_"))
	_TISB_Read(Scope, Map("primary_a", "tab_next", "primary_b", "tab_next"), Map())
	AssertEqual("primary_a,primary_b", _TIOK_Joined(Asked))
}
_TISB_Case("every shipped slot is looked up in the configuration", Map(), _TISB_AskedSlots)

_TISB_NoSlotAtAll(Scope) {
	Built := []
	Scope.Stub(_KeyboardSlotOrdinarySet, (*) => (Built.Push(1), Map("primary_a", true)))
	for Value in ["", 5, []]
		AssertFalse(KeyboardSlotIsCatalogued(Value))
	AssertEqual(0, Built.Length, "what cannot be a slot is refused without building the slot set")
	AssertTrue(KeyboardSlotIsCatalogued("primary_a"))
}
_TISB_Case("a value that cannot be a slot is refused at once", Map(), _TISB_NoSlotAtAll)

_TISB_Domain() {
	global _MANIFEST_SECTION_INDEX
	Declared := _KeyboardSlotBuildDeclaration()
	AssertEqual(2, Declared.Count)
	AssertEqual(SlotRolesData()["keys"].Length, Declared["keys"].Length)
	for Index, Entry in SlotRolesData()["keys"]
		AssertEqual(Entry["id"], Declared["keys"][Index])
	AssertEqual(_TIOK_Joined(SlotRoleFamilyPrefixes()), _TIOK_Joined(Declared["groups"]))
	Saved := _MANIFEST_SECTION_INDEX
	try {
		_MANIFEST_SECTION_INDEX := Map()
		AssertEqual(0, _KeyboardSlotOrdinarySet(), "no manifest, no judgment")
	} finally _MANIFEST_SECTION_INDEX := Saved
}
Test("io slot binding: the slot domain lists every group and key of the shared data", _TISB_Domain)





; ====================================
; ====================================
; ======= 3/ The key of a slot =======
; ====================================
; ====================================

_TISB_Scans(Scope) {
	Code := 0
	Scope.Stub(GetKeySC, (*) => Code)
	for Slot in ["no_such_slot", "f1"] {
		AssertEqual("", KeyboardSlotLayoutScan(Slot), Slot . " names no key")
		AssertEqual("", KeyboardSlotWinScan(Slot), Slot . " names no key")
	}
	AssertEqual("SC01E", KeyboardSlotWinScan("meta_a"), "the layout's own key wins over the host's")
	AssertEqual("", KeyboardSlotWinScan("meta_b"), "a key the host lacks keeps its chord")
	Code := 1
	AssertEqual("SC001", KeyboardSlotWinScan("meta_b"), "the first scan code is a key like another")
}
_TISB_Case("a slot names the layout's key, the host's key or none", Map(), _TISB_Scans)

_TISB_Chords(Scope) {
	AssertEqual("", _KeyboardSlotBoundChord("no_such_slot", "SC010"), "a scan alone makes no chord")
	AssertEqual("", _KeyboardSlotBoundChord("no_such_slot", ""))
	AssertEqual(ChordFormat(["cmd"], "sc010")["label"], _KeyboardSlotBoundChord("meta_a", "SC010"))
	Scope.Stub(ChordFormat, (*) => Map("ok", false, "err", "refused"))
	AssertEqual("", _KeyboardSlotChord("meta_a"), "a refused chord is no chord")
	Scope.Stub(_KeyboardSlotChord, (*) => "Cmd+A")
	AssertEqual("", _KeyboardSlotBoundChord("meta_a", "SC010"), "nor is a refused physical one")
}
_TISB_Case("a slot without a valid chord binds nothing", Map(), _TISB_Chords)

_TISB_LayoutVariants(Scope) {
	AssertEqual("^SC01E", _KeyboardSlotLayoutVariant("primary_a", "SC01E", "Ctrl+sc01e"))
	AssertEqual("", _KeyboardSlotLayoutVariant("primary_a", "", "Ctrl+sc01e"), "no layout key, no layout variant")
	AssertEqual("", _KeyboardSlotLayoutVariant("primary_b", "SC030", "Ctrl+sc030"), "the layout left B alone")
}
_TISB_Case("only a key the layout moved has a variant of the layout", Map(), _TISB_LayoutVariants)





; =================================
; =================================
; ======= 4/ The Win broker =======
; =================================
; =================================

_TISB_Joining(Scope) {
	AssertEqual(1, _KeyboardShortcutJoinBroker("meta_SC027", "none"), "an explicit physical slot always joins")
	AssertEqual(0, _KeyboardShortcutJoinBroker("meta_a", "none"), "an empty Win slot does not")
	AssertEqual(0, _KeyboardShortcutJoinBroker("primary_a", "tab_next"))
	AssertEqual(2, _KeyboardShortcutJoinBroker("meta_a", "tab_next"), "a Win slot on a physical key joins")
	AssertEqual("meta_a", StarSlotState()["ordinary_physical"]["SC01E"]["slot"])
	_TISB_ForeignWinKeys(Scope)
	AssertEqual(0, _KeyboardShortcutJoinBroker("meta_b", "tab_next"), "a key outside the registry does not")
}
_TISB_Case("the broker takes the slots on its keys", Map(), _TISB_Joining)

_TISB_Serving(Scope) {
	Row := (Slot, Served, Message) => AssertEqual(Served, _KeyboardShortcutBrokerServes(Slot) ? "yes" : "no", Message)
	Row("meta_SC027", "yes", "an explicit physical slot")
	Row("meta_a", "yes", "a Win slot on a physical key")
	Row("primary_a", "no", "a Ctrl slot on that key")
	Row(PhysicalSlots.PREFIX . "a", "no", "a physical slot has its own owner")
	_TISB_ForeignWinKeys(Scope)
	Row("meta_b", "no", "a key outside the registry")
	Scope.Stub(KeyboardSlotWinScan, (*) => "")
	Row("meta_b", "no", "a slot without a key")
	AssertEqual(0, StarSlotState()["ordinary_physical"].Count, "asking records nothing")
}
_TISB_Case("the broker says which slots it serves without taking them", Map(), _TISB_Serving)

_TISB_Recording(Scope) {
	Star := StarSlot()["id"]
	for Slot in ["meta_a", "meta_capslock", "primary_b", Star]
		_KeyboardShortcutRecordBinding(Slot, "handle", "own:" . Slot)
	_KeyboardShortcutRecordBinding("primary_shift_a", "layout")
	_KeyboardShortcutRecordBrokerSlots()
	AssertEqual("own:meta_a=off", _TIOK_Joined(Scope.Switched), "a slot the broker takes gives its hotkey up")
	AssertEqual("broker", _TISB_Kind("meta_a"))
	AssertEqual("broker", _TISB_Kind("meta_SC027"), "a slot never bound before joins too")
	AssertEqual("handle", _TISB_Kind("meta_capslock"))
	AssertEqual("layout", _TISB_Kind("primary_shift_a"))
	AssertEqual("unbound", _TISB_Kind("primary_shift_b"))
	Handles := StarSlotState()["ordinary_handles"]
	AssertEqual("own:meta_capslock", Handles.Get("meta_capslock", ""), "the broker can take this one over")
	AssertEqual(1, Handles.Count, "the ★ slot itself is never handed over")
}
_TISB_Case("a restarted broker is told every slot again",
	Map("meta_a", "tab_next", "meta_SC027", "tab_next", "meta_capslock", "tab_next", "primary_b", "tab_next",
		"primary_shift_a", "tab_next", "primary_shift_b", "none", "meta_star", "tab_next"), _TISB_Recording)





; ===================================
; ===================================
; ======= 5/ Binding at start =======
; ===================================
; ===================================

_TISB_EveryOwner(Scope) {
	PhysicalShortcutDelivery.DefineProp("BindAll", { Call: (*) => 40 })
	Answer := 0
	Log := _TIFW_Logged(() => Answer := KeyboardShortcutsBindAll())
	AssertEqual(43, Answer, "a Win slot, a layout variant, a hotkey and forty physical slots")
	AssertEqual(ChordFormat(["ctrl"], "b")["label"], _TIOK_Joined(Scope.Bound), "one slot needs its own hotkey")
	for Slot, Kind in Map("meta_a", "broker", "meta_SC027", "broker", "primary_a", "layout",
			"primary_b", "handle", "primary_shift_b", "unbound", "meta_star", "unbound", PhysicalSlots.PREFIX . "io", "physical")
		AssertEqual(Kind, _TISB_Kind(Slot), Slot)
	AssertEqual("primary_a", _KeyboardShortcutLayoutChords()["^SC01E"], "the layout's key asks the slot")
	AssertContains(Log, "Registering configurable keyboard hotkeys…")
	AssertContains(Log, "Hotkey 'primary_a' → 'tab_next' shares the layout's ^SC01E.")
	AssertContains(Log, "Hotkey 'primary_b' → 'llm_probe' registered.")
	AssertContains(Log, "Configurable hotkeys registered (3 active).")
	AssertEqual("h1", _KeyboardShortcutAiHandles().Get("primary_b", ""), "an AI slot's hotkey follows the AI switch")
}
_TISB_Case("each slot is bound by its owner and counted once",
	Map("meta_a", "tab_next", "meta_SC027", "tab_next", "meta_SC028", "tab_next", "primary_a", "tab_next",
		"primary_b", "llm_probe", "primary_shift_b", "none", "meta_star", "tab_next", "physical_io", "tab_next"), _TISB_EveryOwner)

_TISB_ForeignKey(Scope) {
	_TISB_ForeignWinKeys(Scope)
	AssertEqual(1, KeyboardShortcutsBindAll())
	AssertEqual(ChordFormat(["cmd"], "sc07f")["label"], _TIOK_Joined(Scope.Bound), "the Win slot binds its physical key")
}
_TISB_Case("a Win slot off the registry binds its key by scan code", Map("meta_b", "tab_next"), _TISB_ForeignKey)

_TISB_Unbindable(Scope) {
	global CategoryEnabled
	Scope.Stub(HotkeyRegistrarBind, (Chord, *) => (Scope.Bound.Push(Chord), ""))
	Answer := 1
	Log := _TIFW_Logged(() => Answer := KeyboardShortcutsBindAll())
	AssertEqual(0, Answer)
	AssertEqual(1, Scope.Bound.Length, "a slot without a chord is not even tried")
	AssertContains(Log, "Slot 'no_such_slot' skipped — chord not resolvable.")
	AssertContains(Log, "Failed to register hotkey 'primary_b' (" . Scope.Bound[1] . ").")
	AssertEqual(0, _KeyboardShortcutBindings().Count, "nothing is recorded as bound")
	CategoryEnabled["Shortcuts"] := false
	Log := _TIFW_Logged(KeyboardShortcutsBindAll)
	AssertEqual(1, Scope.Bound.Length, "a closed category takes no hotkey")
	AssertFalse(InStr(Log, "skipped"), "nor does it judge the chords")
}
_TISB_Case("a slot that cannot be bound is told and left alone",
	Map("primary_b", "tab_next", "no_such_slot", "tab_next"), _TISB_Unbindable)
