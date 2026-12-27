; tests/unit/keyboard/engine/altgr/test_star_slot_effective_text.ahk

; ==============================================================================
; MODULE: What A Key Types Once The Driver Is On
; DESCRIPTION:
; The driver looks for ★ in what a key really types: its tap-hold, the chosen
; number row, the emulated registry layout or the built-in Ergopti layout may
; each type something else than Windows' own layout. Each case describes those
; owners and reads one key; no layout of the computer is read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The keyboard =======
; ===============================
; ===============================

; A driver where nobody but Windows types: each case turns some owners on.
_SSTE_Owners(Changes) {
	Owners := { Layout: 77, LayoutReads: 0, Mode: "native", ModeReads: 0, Taps: Map(), TapsActive: true, Edges: Map(),
		Layer: false, SymbolsFirst: Map(), Registry: false, Codes: Map(), Steps: Map(), Capable: true, Levels: Map(),
		Builtin: false, EmulatedRow: true, Row: Map(), Dead: Map(), Table: Map(), DeadReads: 0, TableReads: 0 }
	for Name, Value in Changes.OwnProps()
		Owners.%Name% := Value
	return Owners
}

; A plain read: neither Shift nor CapsLock, on the layout the probe read first.
_SSTE_Plain(Owners, Answers, Default) =>
	(Key, Shift, Hkl, Caps) => (AssertEqual("0 77 0", Shift . " " . Hkl . " " . Caps), Answers.Get(Key, Default))

_SSTE_CountLayout(Owners) => (Owners.LayoutReads += 1, Owners.Layout)
_SSTE_CountMode(Owners) => (Owners.ModeReads += 1, Owners.Mode)
_SSTE_CountDead(Owners) => (Owners.DeadReads += 1, Owners.Dead)
_SSTE_CountTable(Owners) => (Owners.TableReads += 1, Owners.Table)

_SSTE_Fakes(Owners) => [
	[TapHoldResolveKeyIdFromVkSc, (Vk, Sc) => (AssertEqual(0, Vk, "a key is named by its place"), Owners.Taps.Get(Sc, ""))],
	[TapHoldIsActive, (Settings, KeyId) => Owners.TapsActive],
	[NumberRowForegroundLayout, () => _SSTE_CountLayout(Owners)],
	[NumberRowEffectiveMode, () => _SSTE_CountMode(Owners)],
	[NumberRowEdgeText, _SSTE_Plain(Owners, Owners.Edges, "")],
	[NumberRowSymbolsFirstText, _SSTE_Plain(Owners, Owners.SymbolsFirst, "")],
	[KeylayoutEmulation_LayerIsActive, (Feature) => Feature == "ergopti_base" && Owners.Layer],
	[_KLE_BaseCriterion, (Scan, Shift, *) => Owners.Registry && !Shift],
	[NumberRowSymbolsCapable, (Caps) => Owners.Capable && !Caps],
	[NumberRowSymbolsLevel, (Sc, Caps) => Caps ? Map("supported", false) : Owners.Levels[Sc]],
	[Keylayout_Step, (Model, State, Level, Code) => (AssertEqual("none", State, "no dead key is pending"), Owners.Steps[Level . Code])],
	[LayoutRowIsEmulated, (Scan) => Owners.EmulatedRow],
	[NumberRowEmulatedBase, (Scan) => Owners.Row.Get(Scan, "")],
	[ErgoptiBaseDeadKeys, () => _SSTE_CountDead(Owners)],
	[ErgoptiBaseMapping, () => _SSTE_CountTable(Owners)]]

; Runs Body over the owners, with the settings and tables they read.
_SSTE_With(Owners, Body) {
	global Features, KLE_KeyCodes, KLE_LevelIndex, KLE_Model
	Saved := [Features, KLE_KeyCodes, KLE_LevelIndex, KLE_Model]
	Features := Map("layout", Map("ergopti_base", Owners.Builtin))
	KLE_KeyCodes := Owners.Codes, KLE_LevelIndex := Map("", "plain ", "s", "shift "), KLE_Model := 0
	try return _HUI_With(_SSTE_Fakes(Owners), Body)
	finally Features := Saved[1], KLE_KeyCodes := Saved[2], KLE_LevelIndex := Saved[3], KLE_Model := Saved[4]
}

; What the key types, as "count:text"; "9:own" is what Windows' layout types.
_SSTE_Read(Probe, Scan) {
	Typed := _StarSlotEffectivePlain(Probe, "Key", Scan, { Count: 9, Text: "own" })
	return Typed.Count . ":" . Typed.Text
}

; Each row of Rows is [scan code, what it types, why].
_SSTE_Expect(Changes, Rows*) {
	Owners := _SSTE_Owners(Changes)
	for Row in Rows
		AssertEqual(Row[2], _SSTE_With(Owners, _SSTE_Read.Bind(Map(), Row[1])), Row[1] . ": " . Row[3])
	return Owners
}





; ==================================
; ==================================
; ======= 2/ Who types a key =======
; ==================================
; ==================================

_SSTE_TapHoldKeys() {
	Taps := Map(0x1D, "left_ctrl", 0x11C, "numpad_enter")
	_SSTE_Expect({ Taps: Taps },
		["SC01D", "0:", "a tap-hold owns the tap"],
		["SC11C", "0:", "an extended key is not the key without its prefix"],
		["SC01E", "9:own", "no tap-hold can hold this key"])
	_SSTE_Expect({ Taps: Taps, TapsActive: false }, ["SC01D", "9:own", "the tap-hold is off"])
}
Test("★ key text: a key with an active tap-hold types nothing of its own", _SSTE_TapHoldKeys)

_SSTE_NumberRow() {
	_SSTE_Expect({ Edges: Map(0x29, "$", 0x0D, "ab") },
		["SC029", "1:$", "the reordered edge key types its other level"],
		["SC00D", "2:ab", "every character counts"],
		["SC01E", "9:own", "no edge key"])
	_SSTE_Expect({ Mode: "digits", SymbolsFirst: Map(0x0C, ")") },
		["SC001", "9:own", "Escape is no digit"],
		["SC002", "1:1", "the first digit"],
		["SC00A", "1:9", "the ninth digit"],
		["SC00B", "1:0", "the last digit is 0"],
		["SC00C", "9:own", "the row ends there, and digits first is not symbols first"])
	Symbols := Map(0x02, "&", 0x03, "ij")
	_SSTE_Expect({ Mode: "symbols", SymbolsFirst: Symbols },
		["SC002", "1:&", "symbols first types the symbol"],
		["SC003", "2:ij", "every character counts"],
		["SC01E", "9:own", "a letter keeps its layout"])
	_SSTE_Expect({ Mode: "symbols", SymbolsFirst: Symbols, Layer: true },
		["SC002", "9:own", "a registry layout has its own symbols"])
}
Test("★ key text: the chosen number row types before the layout", _SSTE_NumberRow)

_SSTE_Step(Output, Next) => Map("Output", Output, "Next", Next)

_SSTE_RegistryLayout() {
	Codes := Map("SC01E", "A", "SC01A", "D", "SC01F", "B", "SC002", "1")
	Steps := Map("plain A", _SSTE_Step("★", "none"), "plain D", _SSTE_Step("", "accent"), "plain B", _SSTE_Step("bc", ""),
		"plain 1", _SSTE_Step("1", "none"), "shift 1", _SSTE_Step("&", "none"))
	Shifted := Map(0x02, Map("supported", true, "shift", true))
	Rows(First) => [["SC01E", "1:★", "the emulated layout's character"], ["SC01A", "-1:", "a dead key waits for the next key"],
		["SC01F", "2:bc", "nothing is pending"], ["SC030", "9:own", "a key the layout does not hold"], ["SC002", First, "the first digit key"]]
	_SSTE_Expect({ Registry: true, Layer: true, Codes: Codes, Steps: Steps, Levels: Map(0x02, 0) }, Rows("1:1")*)
	Symbols := { Registry: true, Layer: true, Mode: "symbols", Codes: Codes, Steps: Steps, Levels: Shifted }
	_SSTE_Expect(Symbols, ["SC002", "1:&", "symbols first takes the Shift level"])
	Symbols.Capable := false
	_SSTE_Expect(Symbols, ["SC002", "1:1", "a layout without a full row of symbols keeps its digits"])
	Symbols.Capable := true
	for Level in [Map("supported", false, "shift", true), Map("supported", true, "shift", false)] {
		Symbols.Levels := Map(0x02, Level)
		_SSTE_Expect(Symbols, ["SC002", "1:1", "this key keeps its plain level"])
	}
	_SSTE_Expect({ Registry: false, Layer: true, Codes: Codes, Steps: Steps }, ["SC01E", "9:own", "the emulated layout is off"])
}
Test("★ key text: the emulated registry layout types its own characters", _SSTE_RegistryLayout)

_SSTE_BuiltinLayout() {
	Owners := { Builtin: true, Row: Map("SC002", '"', "SC003", "<<"), Dead: Map("SC01A", Map("chain", "^")),
		Table: Map(0x1E, "★", 0x1F, { alt: "é", c: "e" }, 0x20, { alt: "", c: "d" }, 0x21, { c: "fg" }) }
	Read := [["sc002", '1:"', "the built-in number row"], ["SC003", "2:<<", "every character counts"],
		["SC01A", "-1:^", "a dead key"], ["SC01E", "1:★", "a plain character"],
		["SC01F", "1:é", "an accented key types its accent"], ["SC020", "1:d", "no accent there"],
		["SC021", "2:fg", "a key that names no accent"], ["SC022", "9:own", "a key the layout leaves alone"]]
	_SSTE_Expect(Owners, Read*)
	Owners.EmulatedRow := false
	_SSTE_Expect(Owners, ["SC01E", "9:own", "this row was left to Windows"])
	Owners.EmulatedRow := true, Owners.Builtin := false
	_SSTE_Expect(Owners, ["SC01E", "9:own", "the built-in layout is off"])
}
Test("★ key text: the built-in Ergopti layout types its own characters", _SSTE_BuiltinLayout)

; A probe asks every key: what does not change between two keys is read once.
_SSTE_OneProbeReadsOnce() {
	Owners := _SSTE_Owners({ Builtin: true, Table: Map(0x1E, "a") })
	Text := _SSTE_With(Owners, () => _SSTE_ReadAll(["SC01E", "SC01F", "SC020"]))
	AssertEqual("1:a 9:own 9:own ", Text)
	AssertEqual("1 1 1 1", Owners.LayoutReads . " " . Owners.ModeReads . " " . Owners.DeadReads . " " . Owners.TableReads,
		"the layout, the number row and both tables")
}
_SSTE_ReadAll(Scans) {
	Probe := Map(), Text := ""
	for Scan in Scans
		Text .= _SSTE_Read(Probe, Scan) . " "
	return Text
}
Test("★ key text: a probe reads what its keys share once", _SSTE_OneProbeReadsOnce)

; The whole keyboard is probed through these owners.
_SSTE_ProbeUsesTheOwners() {
	Owners := _SSTE_Owners({ Builtin: true, Table: Map(0x1E, "★") })
	Receipt := _SSTE_With(Owners, () => _HUI_With([[_StarSlotNativeText, (*) => _SSTA_Types(1, "x")]],
		() => _StarSlotCurrentSource(3, _SSTA_Keyboard("KeyA", "SC01E", "KeyB", "SC030"), 77)))
	AssertEqual("KeyA/30/win:SC01E/★/1/0 KeyB/48/win:SC030/x/1/0 ", _SSTA_Text(Receipt["candidates"]))
	AssertEqual("3 77", Receipt["generation"] . " " . Receipt["hkl"])
}
Test("★ key text: the driver looks for ★ in what its own layout types", _SSTE_ProbeUsesTheOwners)
