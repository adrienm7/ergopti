; tests/unit/keyboard/engine/altgr/test_star_slot_evidence.ahk

; ==============================================================================
; MODULE: Finding The Key That Types ★
; DESCRIPTION:
; What the driver reads to know which physical key types ★: the registry of
; physical keys, what each key types, and the claims other owners of a
; Windows-key shortcut hand to the broker before it starts. Everything runs on
; small keyboards the test describes, so no layout of the computer is read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The fixture =======
; ==============================
; ==============================

; Runs Body over a broker that has not started, holding Fields; the state of
; the suite comes back afterwards.
_SSTA_With(Fields, Body) {
	State := StarSlotState(), Saved := State.Clone()
	State.Clear()
	for Name, Value in Map("initialized", false, "layouts", Map(), "legacy", Map(), "ordinary_handles", Map(),
		"ordinary_physical", Map(), "native_handles", Map(), "ordinary_restore", Map(),
		"configuration_generation", 0, "source_generation", 0, "source_signature", "", "hkl", 0, "decision", 0,
		"ordinary_claim", 0)
		State[Name] := _SSTA_Copy(Fields.Get(Name, Value))
	try return Body.Call(State)
	finally {
		State.Clear()
		for Name, Value in Saved
			State[Name] := Value
	}
}

; A case may run twice: what the broker changes must be its own.
_SSTA_Copy(Value) {
	if !(Value is Map) && !(Value is Array)
		return Value
	Copy := Value.Clone()
	for Name, Item in Value
		Copy[Name] := _SSTA_Copy(Item)
	return Copy
}

; A keyboard of the given keys: "KeyA" "SC01E", "KeyB" "SC030"…
_SSTA_Keyboard(Pairs*) {
	Keys := []
	loop Pairs.Length // 2
		Keys.Push(Map("code", Pairs[A_Index * 2 - 1], "ahk", Pairs[A_Index * 2], "kind", "key"))
	return Map("keys", Keys)
}

; What Fn says when it refuses, or "" when it does not.
_SSTA_Refusal(Fn) {
	try Fn.Call()
	catch Error as Refusal
		return Type(Refusal) . ": " . Refusal.Message
	return ""
}

; Each row is [what is refused, the call, the words the reason must hold].
_SSTA_ExpectRefusals(Rows*) {
	for Row in Rows
		AssertContains(_SSTA_Refusal(Row[2]), Row[3], Row[1])
}

_SSTA_FreshBroker(*) {
	State := StarSlotState()
	AssertEqual("0 0 0 0 0", State["initialized"] . " " . State["configuration_generation"] . " "
		. State["source_generation"] . " " . State["hkl"] . " " . State["ordinary_claim"], "nothing has started")
	AssertEqual("", State["source_signature"])
	AssertEqual(0, State["decision"])
	for Name in ["layouts", "legacy", "ordinary_handles", "ordinary_physical", "native_handles", "ordinary_restore"]
		AssertEqual(0, State[Name].Count, "the broker owns no " . Name)
}
Test("★ key broker: before the boot starts it, the broker owns nothing", _SSTA_FreshBroker)





; ========================================
; ========================================
; ======= 2/ The physical registry =======
; ========================================
; ========================================

; The registry of a computer whose file parses as Root.
_SSTA_Registry(Root, Name) => _HUI_With([[FSReadStrict, (Path) => Path], [JsonParseShared, (Path, Text) =>
	(AssertEqual(Name . "\layouts\data\keycodes\physical_keys.json", Text, "the registry's own file is read"), Root)]],
	() => StarSlotPhysicalCatalogue(Name))

_SSTA_CatalogueKeepsTheKeys() {
	Registry := Map("keys", Map(
		"KeyA", Map("kind", "key", "ahk", "SC01E"),
		"Quote", Map("kind", "key", "ahk", "sc028"),
		"Wheel", Map("kind", "wheel", "ahk", "WheelUp")))
	Catalogue := _SSTA_Registry(Registry, "star_keyboard_1")
	Text := ""
	for Key in Catalogue["keys"]
		Text .= Key["code"] . "=" . Key["ahk"] . " "
	AssertEqual("KeyA=SC01E Quote=sc028 ", Text, "only what is a key is kept")
	AssertTrue(Catalogue == StarSlotPhysicalCatalogue("star_keyboard_1"), "the file is read once")
}
Test("★ key registry: every key, and only the keys, read once", _SSTA_CatalogueKeepsTheKeys)

_SSTA_CatalogueRefusals() {
	Broken := "requires the actual key registry"
	_SSTA_ExpectRefusals(
		["no root", () => StarSlotPhysicalCatalogue(""), "requires its actual shared source root"],
		["a root that is no path", () => StarSlotPhysicalCatalogue(5), "requires its actual shared source root"],
		["a list", () => _SSTA_Registry([], "star_keyboard_2"), Broken],
		["no keys", () => _SSTA_Registry(Map(), "star_keyboard_3"), Broken],
		["keys that are a list", () => _SSTA_Registry(Map("keys", []), "star_keyboard_4"), Broken],
		["a key with no Windows scan code", () => _SSTA_Registry(Map("keys", Map("KeyA", Map("kind", "key", "ahk", "vk41"))),
			"star_keyboard_5"), "contains an invalid Windows identity"])
}
Test("★ key registry: a registry that does not name the keys is refused with its reason", _SSTA_CatalogueRefusals)

_SSTA_Normalizes() {
	Keyboard := _SSTA_Keyboard("KeyA", "sc01e", "Escape", "SC001")
	for Written, Expected in Map("SC1E", "SC01E", "sc01e", "SC01E", "SC1", "SC001")
		AssertEqual(Expected, StarSlotNormalizeScan(Written, Keyboard), Written)
	AssertEqual("SC1FF", StarSlotNormalizeScan("sc1ff"), "the last scan code there is")
	Shape := "requires an actual native scan identity", Range := "outside the native identity range"
	_SSTA_ExpectRefusals(
		["a number", () => StarSlotNormalizeScan(0x1E), Shape],
		["a virtual key", () => StarSlotNormalizeScan("vk41"), Shape],
		["scan code zero", () => StarSlotNormalizeScan("SC000"), Range],
		["above the last scan code", () => StarSlotNormalizeScan("SC200"), Range],
		["a key this keyboard lacks", () => StarSlotNormalizeScan("SC030", Keyboard), "not present in the actual key registry"])
}
Test("★ key registry: a scan code is written one way, and only for a real key", _SSTA_Normalizes)





; ======================================
; ======================================
; ======= 3/ What each key types =======
; ======================================
; ======================================

; A key that types Count characters: below zero for a dead key.
_SSTA_Types(Count, Text) => { Count: Count, Text: Text }

_SSTA_Text(Candidates) {
	Text := ""
	for Row in Candidates
		Text .= Row["code"] . "/" . Row["native_code"] . "/" . Row["identity"] . "/" . Row["text"]
			. "/" . Row["direct"] . "/" . Row["dead"] . " "
	return Text
}

_SSTA_ProbesEveryKey() {
	Keyboard := _SSTA_Keyboard("KeyA", "SC01E", "KeyB", "SC030", "KeyC", "SC02E", "Enter", "SC11C")
	Typed := Map(0x1E, _SSTA_Types(1, "a"), 0x30, _SSTA_Types(0, ""), 0x2E, _SSTA_Types(-1, "^"), 0x11C, _SSTA_Types(2, "ij"))
	Native := (Scan, Hkl) => (AssertEqual(77, Hkl, "the layout asked for"), Typed[Scan])
	Receipt := StarSlotProbeSource(77, 0, Keyboard, Native)
	AssertEqual("0 ready 77", Receipt["generation"] . " " . Receipt["status"] . " " . Receipt["hkl"])
	AssertEqual("KeyA/30/win:SC01E/a/1/0 KeyC/46/win:SC02E/^/0/1 Enter/284/win:SC11C/ij/1/0 ",
		_SSTA_Text(Receipt["candidates"]), "a key typing nothing is left out, a dead key is told apart")
	Swap := (Code, Scan, Output) => Code == "KeyB" ? _SSTA_Types(1, "★" . Scan) : _SSTA_Types(0, "")
	AssertEqual("KeyB/48/win:SC030/★SC030/1/0 ",
		_SSTA_Text(StarSlotProbeSource(77, 0, Keyboard, Native, Swap)["candidates"]), "what the driver types wins")
	_HUI_With([[StarSlotPhysicalCatalogue, () => _SSTA_Keyboard("KeyA", "SC01E")]], () =>
		AssertEqual("KeyA/30/win:SC01E/a/1/0 ", _SSTA_Text(StarSlotProbeSource(77, 0, , Native)["candidates"]),
			"with no keyboard named, the driver's own is read"))
}
Test("★ key probe: every key is asked what it types", _SSTA_ProbesEveryKey)

_SSTA_NoLayoutIsNotRead() {
	Asked := []
	Receipt := StarSlotProbeSource(0, 4, _SSTA_Keyboard("KeyA", "SC01E"), (*) => Asked.Push("read"))
	AssertEqual("4 unavailable 0 0 0", Receipt["generation"] . " " . Receipt["status"] . " " . Receipt["hkl"] . " "
		. Receipt["candidates"].Length . " " . Asked.Length)
}
Test("★ key probe: without a window in front, no key is asked", _SSTA_NoLayoutIsNotRead)

_SSTA_AsksWindowsForThePlainKey() {
	Calls := []
	Typed := _HUI_With([[KS_ScancodeToVk, (Scan, Hkl) => 0x41],
		[KS_KeyTextNoStateChange, _HUI_Note(Calls, "read", _SSTA_Types(1, "a"))]],
		() => StarSlotProbeSource(77, 0, _SSTA_Keyboard("KeyA", "SC01E")))
	AssertEqual("read:65|30|77|0|0", _HUI_Join(Calls), "without Shift and without CapsLock")
	AssertEqual("KeyA/30/win:SC01E/a/1/0 ", _SSTA_Text(Typed["candidates"]))
}
Test("★ key probe: Windows is asked for the key alone", _SSTA_AsksWindowsForThePlainKey)

_SSTA_ProbeRefusals() {
	Keyboard := _SSTA_Keyboard("KeyA", "SC01E")
	Answer(Output) => () => StarSlotProbeSource(77, 0, Keyboard, (*) => Output)
	Inputs := "requires exact source inputs", Registry := "requires the physical registry", Evidence := "returned invalid tap evidence"
	_SSTA_ExpectRefusals(
		["a generation below zero", () => StarSlotProbeSource(77, -1, Keyboard), Inputs],
		["a layout that is no handle", () => StarSlotProbeSource("fr", 0, Keyboard), Inputs],
		["a list for a keyboard", () => StarSlotProbeSource(77, 0, []), Registry],
		["a keyboard without keys", () => StarSlotProbeSource(77, 0, Map()), Registry],
		["a key without a scan code", () => StarSlotProbeSource(77, 0, _SSTA_Keyboard("KeyA", "vk41")), "contains an invalid native scan"],
		["an answer that is text", Answer("a"), Evidence],
		["an answer without its count", Answer({ Text: "a" }), Evidence],
		["an answer without its text", Answer({ Count: 1 }), Evidence])
}
Test("★ key probe: an answer that proves nothing is refused with its reason", _SSTA_ProbeRefusals)





; ==========================================
; ==========================================
; ======= 4/ Claims before the start =======
; ==========================================
; ==========================================

_SSTA_OrdinaryHandles(State) {
	StarSlotRecordOrdinaryHandle("meta_c", "handle-c")
	StarSlotRecordOrdinaryHandle("ctrl_c", "handle-ctrl")
	StarSlotRecordOrdinaryHandle("meta_d", "")
	AssertEqual("handle-c", State["ordinary_handles"].Get("meta_c", ""))
	AssertEqual(1, State["ordinary_handles"].Count, "only a Windows-key shortcut that was registered can be handed over")
	State["initialized"] := true
	_SSTA_ExpectRefusals(["after the start", () => StarSlotRecordOrdinaryHandle("meta_e", "handle-e"),
		"cannot mutate an initialized Win broker"])
}
Test("★ key broker: a registered Windows-key shortcut can be handed over until the start",
	_SSTA_With.Bind(Map(), _SSTA_OrdinaryHandles))

_SSTA_LayoutFallbacks(State) {
	Keyboard := _SSTA_Keyboard("KeyA", "SC01E")
	First := (*) => 1, Second := (*) => 2, Third := (*) => 3, InGame := (*) => true
	StarSlotRecordLayoutFallback("sc1e", First, , Keyboard)
	StarSlotRecordLayoutFallback("SC01E", Second, InGame, Keyboard)
	StarSlotRecordLayoutFallback("SC01E", Third, 0, Keyboard)
	Rows := State["layouts"]["SC01E"]
	AssertEqual("1 2", State["layouts"].Count . " " . Rows.Length, "one key, two contexts")
	AssertTrue(Rows[1]["callback"] == Third, "a later write in the same context replaces the first")
	AssertTrue(Rows[2]["callback"] == Second && Rows[2]["criterion"] == InGame, "another context keeps its own")
	Reason := "requires an unstarted Win broker and its actual callback"
	_SSTA_ExpectRefusals(["no callback", () => StarSlotRecordLayoutFallback("SC01E", 5, 0, Keyboard), Reason])
	State["initialized"] := true
	_SSTA_ExpectRefusals(["after the start", () => StarSlotRecordLayoutFallback("SC01E", First, 0, Keyboard), Reason])
}
Test("★ key broker: the layout's own Windows-key remaps join it once per context",
	_SSTA_With.Bind(Map(), _SSTA_LayoutFallbacks))

_SSTA_LegacyShortcuts(State) {
	Keyboard := _SSTA_Keyboard("KeyA", "SC01E"), Callback := (*) => 1
	AssertTrue(StarSlotRecordLegacy("sc1e", Callback, Keyboard) == true)
	AssertTrue(State["legacy"]["SC01E"] == Callback)
	Reason := "requires an unstarted broker and its actual callback"
	_SSTA_ExpectRefusals(["no callback", () => StarSlotRecordLegacy("SC01E", 5, Keyboard), Reason])
	State["initialized"] := true
	_SSTA_ExpectRefusals(["after the start", () => StarSlotRecordLegacy("SC01E", Callback, Keyboard), Reason])
}
Test("★ key broker: a feature's Windows-key shortcut joins it until the start",
	_SSTA_With.Bind(Map(), _SSTA_LegacyShortcuts))

_SSTA_ShortcutsNamedByTheirKey(State) {
	Keyboard := _SSTA_Keyboard("KeyA", "sc01e", "KeyB", "SC030")
	AssertTrue(StarSlotRecordOrdinaryPhysical("meta_d", "copy", Keyboard) == false, "a shortcut on a letter has its own hotkey")
	AssertEqual(0, State["ordinary_physical"].Count)
	AssertTrue(StarSlotRecordOrdinaryPhysical("meta_sc01e", "copy", Keyboard) == true, "a shortcut on a key joins the broker")
	AssertEqual("meta_sc01e copy", State["ordinary_physical"]["SC01E"]["slot"] . " " . State["ordinary_physical"]["SC01E"]["action"])
}
Test("★ key broker: a shortcut named by its key joins it, one on a letter does not",
	_SSTA_With.Bind(Map(), _SSTA_ShortcutsNamedByTheirKey))

_SSTA_PhysicalShortcuts(State) {
	Keyboard := _SSTA_Keyboard("KeyA", "SC01E"), Warned := []
	Record(Slot, Action) => _HUI_With([[LoggerWarn, (Source, Text, Args*) => Warned.Push(_HUI_Join(Args))]],
		() => StarSlotRecordOrdinaryScan("sc1e", Slot, Action, Keyboard))
	Record("meta_4", "copy")
	AssertEqual("", _HUI_Join(Warned), "one shortcut on a key is ordinary")
	Record("meta_quote", "paste")
	AssertEqual("meta_quote|meta_4|SC01E", _HUI_Join(Warned), "two on one key: the log names both and the key")
	AssertEqual("meta_quote paste", State["ordinary_physical"]["SC01E"]["slot"] . " "
		. State["ordinary_physical"]["SC01E"]["action"], "the last one answers")
	Unknown := "must name an actual unacquired key"
	_SSTA_ExpectRefusals(["a key this keyboard lacks", () => StarSlotRecordOrdinaryPhysical("meta_sc030", "copy", Keyboard), Unknown])
	State["initialized"] := true
	_SSTA_ExpectRefusals(
		["after the start", () => StarSlotRecordOrdinaryPhysical("meta_sc01e", "copy", Keyboard), Unknown],
		["after the start, by its key", () => StarSlotRecordOrdinaryScan("SC01E", "meta_4", "copy", Keyboard), "requires an unstarted broker"])
}
Test("★ key broker: two shortcuts on one key are told, and the last one answers",
	_SSTA_With.Bind(Map(), _SSTA_PhysicalShortcuts))

_SSTA_ConfigurationChanges(State) {
	StarSlotConfigurationChanged()
	AssertEqual(8, State["configuration_generation"], "each change is the next generation")
}
Test("★ key broker: a changed shortcut opens the next configuration generation",
	_SSTA_With.Bind(Map("configuration_generation", 7), _SSTA_ConfigurationChanges))
