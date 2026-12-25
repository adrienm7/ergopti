; tests/unit/layouts/engine/keylayout/test_keylayout_criteria_behaviour.ahk

; ==============================================================================
; MODULE: Layout Emulation Criteria Behaviour Tests (Windows)
; DESCRIPTION:
; Which presses layouts/engine/keylayout/emulation.ahk takes and which it leaves
; to Windows: the layer and row switches, a game, a recording field, the
; navigation layer and the number-row choice.
; The layout, the recorded sends and the stand-ins are the helpers of
; test_keylayout_typing_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Criteria =======
; ===========================
; ===========================

_KTB_SelectedId() {
	global Features
	Saved := Features
	try {
		Features := Map("layout", Map("emulated_layout", "live"))
		AssertEqual("live", KeylayoutEmulation_SelectedId())
		AssertEqual("given", KeylayoutEmulation_SelectedId(Map("layout", Map("emulated_layout", "given"))), "the Map passed wins")
		for Absent in [Map(), Map("layout", Map()), Map("layout", Map("emulated_layout", 7))]
			AssertEqual("", KeylayoutEmulation_SelectedId(Absent), "no choice #" . A_Index)
		Features := unset
		AssertEqual("", KeylayoutEmulation_SelectedId(), "before the configuration is read")
		AssertFalse(KeylayoutEmulation_LayerIsActive(ConfigLeaf.ERGOPTI_BASE))
		AssertEqual(4, LayoutRowSwitches().Count, "the row switches are at their defaults then")
		Features := Map("layout", "broken")
		AssertEqual(ManifestDefaultFor("layout.emulate_top_row"), LayoutRowSwitches("top_row")["emulate_top_row"])
		Features := Map("layout", Map("emulate_top_row", false, "emulate_home_row", true))
		One := LayoutRowSwitches("top_row")
		AssertTrue(One.Count == 1 && One["emulate_top_row"] == false, "one row asked, one switch read")
		AssertTrue(LayoutRowSwitches()["emulate_home_row"] == true && LayoutRowSwitches()["emulate_top_row"] == false)
	} finally Features := Saved
}
Test("keylayout criteria behaviour: the chosen layout and the row switches read as stored", _KTB_SelectedId)

_KTB_HotkeyNames() => _KTB_With(_KTB_Layout("emulate_top_row", false), _KTB_HotkeyNamesBody)
_KTB_HotkeyNamesBody(Sent) {
	AssertFalse(LayoutRowIsEmulatedHotkey("SC01E & SC010"), "the last key of the name is the one typed")
	AssertTrue(LayoutRowIsEmulatedHotkey("SC010 & SC01E"))
	AssertFalse(LayoutRowIsEmulatedHotkey("^+sc010"), "in either case")
	for Other in ["", "^q", "SC01", 0x10]
		AssertTrue(LayoutRowIsEmulatedHotkey(Other), "a name without a scan code sits in no row: " . Other)
	_KTB_Doubled([GameKeys_PassThrough, () => true], () => (AssertFalse(LayoutRowIsEmulated("SC01E"),
		"the installed layout types in this game"), AssertFalse(LayoutRowIsEmulated("SC039"), "the space bar too")))
	AssertTrue(LayoutRowIsEmulated("SC01E") && LayoutRowIsEmulated("SC039"))
}
Test("keylayout criteria behaviour: a hotkey follows the row of its last key", _KTB_HotkeyNames)

_KTB_BaseCriterion() => _KTB_With(_KTB_Layout("emulate_top_row", false), _KTB_BaseCriterionBody)
_KTB_BaseCriterionBody(Sent) {
	global KLE_State, LayerEnabled, CategoryEnabled, _GCM
	Base := (Sc := "SC01E") => _KLE_BaseCriterion(Sc, false) ? true : false
	KeylayoutEmulation_Unload()
	AssertFalse(Base(), "no layout loaded")
	KLE_State := "acute"
	AssertFalse(Base() || _KLE_PendingDeadKeyCriterion(), "whatever the state says")
	_KTB_Load()
	AssertTrue(Base())
	AssertFalse(_KLE_PendingDeadKeyCriterion(), "no dead key to cancel")
	AssertFalse(Base("SC010"), "the top row is off")
	KLE_State := "acute"
	AssertTrue(Base("SC010"), "a pending dead key takes its continuation there too")
	AssertTrue(_KLE_PendingDeadKeyCriterion())
	; In a game, or in a field recording a shortcut, not even the dead key takes a key.
	_GCM := Map("machine", Map("state", GameKeysName.ChatState.GAME))
	AssertFalse(Base("SC010") || Base() || LayoutRowIsEmulated("SC01E"), "a game in game mode")
	_GCM := Map("machine", Map("state", GameKeysName.ChatState.CHAT))
	AssertTrue(Base("SC010") && LayoutRowIsEmulated("SC01E"), "its chat types with the layout")
	_GCM := 0
	RecordingFieldSet("kemu", true)
	try AssertFalse(Base("SC010") || Base() || LayoutRowIsEmulated("SC01E"), "a recording field")
	finally RecordingFieldSet("kemu", false)
	LayerEnabled := true
	AssertFalse(Base() || KeylayoutEmulation_IsActive() || _KLE_PendingDeadKeyCriterion(), "the navigation layer owns the keys")
	LayerEnabled := false
	CategoryEnabled["Layout"] := false
	AssertFalse(Base() || KeylayoutEmulation_IsActive(), "the Layout category is off")
	CategoryEnabled["Layout"] := true
	AssertTrue(Base() && KeylayoutEmulation_IsActive())
	AssertFalse(KeylayoutEmulation_LayerIsActive("unknown_layer"), "a layer the settings do not name is off")
}
Test("keylayout criteria behaviour: what leaves a base key to Windows", _KTB_BaseCriterion)

_KTB_LayerCriteria() {
	_KTB_With(_KTB_Layout("emulate_top_row", false), _KTB_LayersOn)
	_KTB_With(_KTB_Layout(ConfigLeaf.ERGOPTI_BASE, false), _KTB_BaseOff)
	_KTB_With(_KTB_Layout(ConfigLeaf.ERGOPTI_ALT_GR, false), _KTB_AltGrOff)
}
_KTB_LayersOn(Sent) {
	_KTB_Load()
	AssertTrue(_KLE_ShortcutCriterion("^SC01E"))
	AssertTrue(_KLE_ShortcutCriterion(), "a caller naming no key asks for the layer alone")
	AssertFalse(_KLE_ShortcutCriterion("^SC010"), "a chord follows its row")
	_KTB_Doubled([IsRealAltGrPress, (*) => true], () => (AssertTrue(_KLE_AltGrCriterion("SC138 & SC01E")),
		AssertFalse(_KLE_AltGrCriterion("SC138 & SC010"), "AltGr follows the row of the key"), AssertTrue(_KLE_AltGrCriterion())))
	_KTB_Doubled([IsRealAltGrPress, (*) => false], () => AssertFalse(_KLE_AltGrCriterion("SC138 & SC01E"), "a right Alt is no AltGr"))
}
_KTB_BaseOff(Sent) {
	_KTB_Load()
	AssertFalse(_KLE_BaseCriterion("SC01E", false) || _KLE_ShortcutCriterion("^SC01E"), "the base layer types and sends chords")
	AssertEqual(0, KeylayoutEmulation_NumberRowLevels(0x02, false), "and names the number row")
	_KTB_Doubled([IsRealAltGrPress, (*) => true], () => AssertTrue(_KLE_AltGrCriterion("SC138 & SC01E"), "AltGr is its own switch"))
}
_KTB_AltGrOff(Sent) {
	_KTB_Load()
	AssertTrue(_KLE_BaseCriterion("SC01E", false) && _KLE_ShortcutCriterion("^SC01E"))
	_KTB_Doubled([IsRealAltGrPress, (*) => true], () => AssertFalse(_KLE_AltGrCriterion("SC138 & SC01E")))
}
Test("keylayout criteria behaviour: base, chords and AltGr follow their own switch", _KTB_LayerCriteria)

_KTB_DigitKeys() {
	_KTB_With(_KTB_Layout("direct_access_digits", "digits"), _KTB_DigitsFirstOwns)
	_KTB_With(_KTB_Layout(), _KTB_NativeOwnsNone)
}
_KTB_DigitsFirstOwns(Sent) {
	_KTB_Load("synthetic", 0, true)
	Asked := []
	Foreground := () => (Asked.Push(1), 0x04090409)
	Owned := ""
	for Shift in [false, true]
		for Sc in ["SC001", "SC002", "SC006", "SC00B", "SC00C", "SC029", "SC01E"]
			Owned .= _KLE_DigitsOwnKey(Sc, Shift, Foreground) ? (Shift ? "+" : "") . Sc . " " : ""
	AssertEqual("SC002 SC006 SC00B +SC002 +SC006 +SC00B ", Owned, "the ten digit keys and no edge key")
	AssertEqual(14, Asked.Length, "each press reads the layout in front once")
	AssertFalse(_KLE_BaseCriterion("SC002", false, Foreground) || _KLE_BaseCriterion("SC002", true, Foreground),
		"a digit key is left to the ordering")
	AssertTrue(_KLE_BaseCriterion("SC00C", false, Foreground) && _KLE_BaseCriterion("SC01E", true, Foreground))
}
_KTB_NativeOwnsNone(Sent) {
	_KTB_Load("synthetic", 0, true)
	AssertFalse(_KLE_DigitsOwnKey("SC002", false, () => 0x04090409) || _KLE_DigitsOwnKey("SC002", true, () => 0x04090409))
	AssertTrue(_KLE_BaseCriterion("SC002", false, () => 0x04090409))
}
Test("keylayout criteria behaviour: digits first takes the ten digit keys only", _KTB_DigitKeys)

_KTB_RowLevels() => _KTB_With(_KTB_Layout(), _KTB_RowLevelsBody)
_KTB_RowLevelsBody(Sent) {
	global Features, KLE_State
	_KTB_Load("synthetic", Map(2, Map(18, "C"), 5, Map(18, "D")))
	Read := (Sc, Caps) => (Levels := KeylayoutEmulation_NumberRowLevels(Sc, Caps), Levels is Map
		? Levels["plain"]["Text"] . Levels["shift"]["Text"] : Levels)
	KLE_State := "acute"
	AssertEqual("1!", Read(0x02, false))
	AssertEqual("CD", Read(0x02, true), "with Caps Lock")
	AssertEqual("acute", KLE_State, "a pending dead key is left alone")
	AssertEqual(0, Read(0x3B, false), "F1 is no key of the layout")
	Features["layout"]["emulate_number_row"] := false
	AssertEqual(0, Read(0x02, false), "the number row is off")
	AssertEqual("qQ", Read(0x10, false), "another row is not")
}
Test("keylayout criteria behaviour: the number row names both levels", _KTB_RowLevels)
