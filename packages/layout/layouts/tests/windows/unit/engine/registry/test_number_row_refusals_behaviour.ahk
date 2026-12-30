; tests/unit/layouts/engine/registry/test_number_row_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Number Row Refusals Behavior Tests
; DESCRIPTION:
; layouts/engine/registry/shift_caps.ahk when something the number row reads is
; missing or broken: its criteria are asked by the keyboard hook, where an error
; is fatal, so the row must fall back to what Windows types and say why. What an
; emulated layout types on that row is here too. No real hotkey is created.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body() on a driver that finished starting, then restores what it changed.
_NRR_WithRow(Body) {
	global Features, CategoryEnabled, LayerEnabled, _NumberRowAvailabilityCache, _NumberRowMenuSignature
	global _DriverBootPhase, ERGOPTI_SPEC, _NumberRowEffectiveLogged, _NumberRowEdgesLogged
	_TestEnsureErgoptiLayout()
	State := MasterGateState()
	Saved := [Features, CategoryEnabled, LayerEnabled, State.Clone(), _NumberRowAvailabilityCache,
		_NumberRowMenuSignature, ERGOPTI_SPEC, _NumberRowEffectiveLogged]
	Phase := IsSet(_DriverBootPhase) ? _DriverBootPhase : unset
	Edges := IsSet(_NumberRowEdgesLogged) ? _NumberRowEdgesLogged : unset
	try {
		_DriverBootPhase := "ready"
		_NumberRowAvailabilityCache := Map()
		_KLT_WithEmulation(Body)
	} finally {
		Features := Saved[1], CategoryEnabled := Saved[2], LayerEnabled := Saved[3]
		State.Clear()
		for Key, Value in Saved[4]
			State[Key] := Value
		_NumberRowAvailabilityCache := Saved[5], _NumberRowMenuSignature := Saved[6], ERGOPTI_SPEC := Saved[7]
		_NumberRowEffectiveLogged := Saved[8]
		_DriverBootPhase := IsSet(Phase) ? Phase : unset
		_NumberRowEdgesLogged := IsSet(Edges) ? Edges : unset
	}
}

_NRR_Layout(Changes*) {
	Layout := Map("emulated_layout", "", "ergopti_base", true, "ergopti_alt_gr", false, "ergopti_variant", "ergopti",
		"direct_access_digits", "symbols", "number_row_reorder_edges", true, "emulate_number_row", true,
		"emulate_top_row", true, "emulate_home_row", true, "emulate_bottom_row", true)
	Loop Changes.Length // 2
		Layout[Changes[2 * A_Index - 1]] := Changes[2 * A_Index]
	return Layout
}





; ===============================
; ===============================
; ======= 2/ Registration =======
; ===============================
; ===============================

_NRR_NoText() => _NRR_WithRow(_NRR_NoTextBody)
_NRR_NoTextBody() {
	global ERGOPTI_SPEC
	for Row in [Map(), Map("SC002", Map("dead", "Circumflex"))] {
		ERGOPTI_SPEC := Map("number_row_base", Row)
		Lines := _LSR_Logged("could not be registered", () => AssertEqual("The Ergopti number row has no text on SC002.",
			_EKT_Thrown(RegisterBuiltinNumberRow).Message))
		AssertEqual(1, Lines.Length, "the refusal is logged once")
		AssertContains(Lines[1], "SC002", "and names the key")
	}
}
Test("number row behavior: a built-in row with a key that types nothing is refused by name", _NRR_NoText)

_NRR_PassthroughRefused() {
	Criteria := []
	Refuse(Name, *) {
		throw Error("no hotkey for " . Name)
	}
	Lines := _LSR_Logged("could not be registered", () => AssertContains(_EKT_Thrown(() => RegisterLayoutRowPassthrough(
		Refuse, (Criterion := 0) => Criteria.Push(Criterion))).Message, "no hotkey for ~"))
	AssertEqual(1, Lines.Length, "the refusal is logged once")
	AssertContains(Lines[1], "no hotkey for ~", "with its cause")
	AssertEqual(2, Criteria.Length)
	AssertEqual(0, Criteria[2], "no later hotkey inherits the row's criterion")
}
Test("number row behavior: a row switch that cannot be registered is reported and leaves no criterion", _NRR_PassthroughRefused)





; ===================================
; ===================================
; ======= 3/ What a key types =======
; ===================================
; ===================================

_NRR_EmulatedBase() => _NRR_WithRow(_NRR_EmulatedBaseBody)
_NRR_EmulatedBaseBody() {
	global KLE_KeyCodes
	_NRP_UseLayout(_NRR_Layout())
	AssertEqual("$ 1 0", NumberRowEmulatedBase("SC029") . " " . NumberRowEmulatedBase("SC002") . " "
		. NumberRowEmulatedBase("SC00B"), "the built-in Ergopti row")
	AssertEqual("", NumberRowEmulatedBase("SC010"), "another row is not asked for")
	_NRP_UseLayout(_NRR_Layout("emulated_layout", "ergol", "ergopti_variant", "none"))
	_KLT_Load("ergol")
	AssertEqual("1 0", NumberRowEmulatedBase("SC002") . " " . NumberRowEmulatedBase("SC00B"), "Ergo-L's own row")
	KLE_KeyCodes := KLE_KeyCodes.Clone()
	KLE_KeyCodes.Delete("SC002")
	AssertEqual("", NumberRowEmulatedBase("SC002"), "a key the layout has no code for is the OS layout's")
	AssertEqual("0", NumberRowEmulatedBase("SC00B"), "and the others keep theirs")
	_NRP_UseLayout(_NRR_Layout("emulate_number_row", false))
	AssertEqual("", NumberRowEmulatedBase("SC002"), "a row switched off is the OS layout's")
}
Test("number row behavior: a key types what the layout in force says, or nothing of its own", _NRR_EmulatedBase)

; A CapsLock layer that lacks a digit key leaves that key to the OS layout.
_NRR_MissingLevel() => _NRR_WithRow(_NRR_MissingLevelBody)
_NRR_MissingLevelBody() {
	global ERGOPTI_SPEC
	_NRP_UseLayout(_NRR_Layout())
	AssertTrue(_DigitRowBuiltinLevels(0x02, false) is Map, "control: the built-in row types its 1 key")
	Levels := ERGOPTI_SPEC["levels"].Clone()
	Levels["shift"] := Levels["shift"].Clone()
	Levels["shift"].Delete("SC002")
	ERGOPTI_SPEC := ERGOPTI_SPEC.Clone()
	ERGOPTI_SPEC["levels"] := Levels
	AssertEqual(0, _DigitRowBuiltinLevels(0x02, false), "without its Shift level the key is not the built-in row's")
	AssertTrue(_DigitRowBuiltinLevels(0x03, false) is Map, "and the others keep theirs")
}
Test("number row behavior: a key without both levels is left to the OS layout", _NRR_MissingLevel)





; ===============================
; ===============================
; ======= 4/ Broken state =======
; ===============================
; ===============================

_NRR_Contained() => _NRR_WithRow(_NRR_ContainedBody)
_NRR_ContainedBody() => _NRP_WithQwertyShapedForeground(_NRR_ContainedOn)
_NRR_ContainedOn(Hkl) {
	global CategoryEnabled, _NumberRowAvailabilityCache
	_NRP_UseLayout(_NRR_Layout("ergopti_base", false, "ergopti_variant", "none"))
	AssertEqual("symbols", NumberRowEffectiveMode(Hkl, false), "control: the stored choice applies on QWERTY")
	CategoryEnabled := Map()
	AssertEqual("native", NumberRowEffectiveMode(Hkl, false), "before the layout category is published the row is native")
	CategoryEnabled := Map("Layout", false)
	AssertEqual("native", NumberRowEffectiveMode(Hkl, false), "and while it is off")
	CategoryEnabled := Map("Layout", true)
	RecordingFieldSet("number row test", true)
	try AssertEqual("native", NumberRowEffectiveMode(Hkl, false), "a field that records a key gets the row Windows types")
	finally RecordingFieldSet("number row test", false)
	AssertEqual("symbols", NumberRowEffectiveMode(Hkl, false), "and the choice applies again once it is left")
	; A state that cannot be read: the row's cache is not a table.
	_NumberRowAvailabilityCache := 0
	Lines := _LSR_Logged("could not be read; the row stays native", () => AssertEqual("native", NumberRowEffectiveMode(Hkl, false)))
	AssertEqual(1, Lines.Length, "the failure is logged")
	AssertContains(Lines[1], "effective number-row ordering")
	Lines := _LSR_Logged("could not be read; the row stays native", () => _LMDB_Watching(
		Map("LayoutRowSwitches", _LMDB_Fails), (Log) => AssertFalse(NumberRowRegistryOwnsRow())))
	AssertEqual(1, Lines.Length, "row switches that cannot be read are logged too")
	AssertContains(Lines[1], "registry ownership of the row")
	Lines := _LSR_Logged("could not be read; the row stays native", () => _LMDB_Watching(
		Map("_DigitRowEffectiveKey", _LMDB_Fails), (Log) => AssertFalse(NumberRowEdgesEffective(Hkl, false))))
	AssertEqual(1, Lines.Length, "and so are the edge keys")
	AssertContains(Lines[1], "edge-key reordering")
}
Test("number row behavior: a state that cannot be read leaves the row native and says so", _NRR_Contained)

_NRR_NoForeground() => _NRR_WithRow(_NRR_NoForegroundBody)
_NRR_NoForegroundBody() {
	global _NumberRowMenuSignature
	_NumberRowMenuSignature := "an older layout"
	Refreshes := []
	AssertFalse(NumberRowLayoutObserved(0, () => Refreshes.Push(1)), "no window in front: no layout to show")
	AssertEqual(0, Refreshes.Length)
	AssertEqual("an older layout", _NumberRowMenuSignature, "the menu still waits for the next layout")
	_NRP_UseLayout(_NRR_Layout())
	_NRP_WithQwertyShapedForeground((Hkl) => AssertTrue(NumberRowLayoutObserved(Hkl, () => Refreshes.Push(1)), "control: a real layout refreshes it"))
	AssertEqual(1, Refreshes.Length)
}
Test("number row behavior: with no window in front the menu is not rebuilt", _NRR_NoForeground)
