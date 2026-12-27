; packages/features/keyboard/tests/windows/unit/engine/test_keyboard_map_live.ahk

; ==============================================================================
; MODULE: « My keyboard », live state
; DESCRIPTION:
; What the snapshot of the window takes from the engines: the pairs of keys, the
; switches of each category, the pause, and what the layout in use types on each
; key. The layout engines are stood in for, so any machine gives the same map.
; Uses the fixtures of test_keyboard_map_window.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Settings and gates =======
; =====================================
; =====================================

; One text per row of a family: keys, slot kind, action or layer, « off » when off.
_KMV_Rows(Family) {
	Lines := ""
	for Row in KeyboardMap_Snapshot()["rows"] {
		if Row["family"] != Family
			continue
		Keys := ""
		for Key in Row.Get("keys", [])
			Keys .= (Keys = "" ? "" : "+") . Key
		Lines .= Keys . " " . (Row.Has("opens") ? "opens " . Row["opens"] : Row.Get("action", Row.Get("binding", "")))
			. (Row["on"].Value ? "" : " off") . "`n"
	}
	return RTrim(Lines, "`n")
}

_KMV_Pairs() {
	Pair := (First, Second) => KeyCombinationPairId(First, Second)
	Values := Map(
		"KeyCombinationTaps", Map(Pair("caps_lock", "space"), "copy", Pair("space", "space"), "paste"),
		"KeyCombinationHolds", Map(Pair("caps_lock", "space"), "nav", Pair("space", "caps_lock"), "ctrl"),
		"KeyCombinationChords", Map(Pair("caps_lock", "space"), "enter", Pair("space", "caps_lock"), "enter"),
		"KeyCombinationChordConfig", Map(MenuCommand.COMBO_SYMMETRIC, true))
	_KMW_With(Values, () => (
		AssertEqual("caps_lock+space copy`ncaps_lock+space opens nav`nspace+caps_lock hold:ctrl", _KMV_Sorted("pair"),
			"each order of two keys has its tap and its hold, a key alone has none"),
		AssertEqual(1, StrSplit(_KMV_Rows("chord"), "`n").Length, "two keys pressed together are one setting"),
		AssertEqual("caps_lock+space enter", _KMV_Rows("chord"), "shown under the order that owns it")))
}

_KMV_Sorted(Family) => Sort(_KMV_Rows(Family))
Test("keyboard map live: the pairs of keys show their tap, hold and chord", _KMAP_WithSettings.Bind(_KMV_Pairs))

_KMV_Hold() {
	for Value, Kind in Map("nav", "layer", " nav ", "layer", "ctrl", "modifier", "ctrl+shift", "modifier", "copy", "action",
		"ctrl+copy", "action", "", "action") {
		Read := _KeyboardMap_DanceHold(Value)
		AssertEqual(1, Read.Count, Value)
		AssertEqual(Trim(Value), Read.Get(Kind, "(none)"), "a hold after some taps: <" . Value . ">")
	}
}
Test("keyboard map live: a hold after some taps is a layer, modifiers or an action", _KMV_Hold)

; Each category's switch marks its own rows off, the pause all of them.
_KMV_Gates() {
	global CategoryEnabled, Features
	Families := Map("TapHolds", "tap_hold", "KeyCombinations", "pair", "Shortcuts", "shortcut")
	Taps := Map(KeyCombinationPairId("caps_lock", "space"), "copy")
	All := Map("TapHolds", true, "KeyCombinations", true, "Shortcuts", true)
	for Category, Family in Families {
		Switched := All.Clone()
		Switched[Category] := false
		for Shown in ["tap_hold", "pair", "shortcut"]
			AssertEqual(Shown == Family, InStr(_KMW_With(Map("CategoryEnabled", Switched, "KeyCombinationTaps", Taps),
				_KMV_Rows.Bind(Shown)), " off") > 0, Category . " off, " . Shown)
	}
	for Settings, Off in Map('{}', false, '{"enabled":true}', false, '{"enabled":false}', true) {
		Changed := Features.Clone()
		Changed["gestures"] := JsonParse(Settings)
		AssertEqual(Off, InStr(_KMW_With(Map("Features", Changed), _KMV_Rows.Bind("gesture")), " off") > 0, "gestures " . Settings)
	}
	Suspend(1)
	try {
		AssertEqual("true", _LayMgrWeb_Json(KeyboardMap_Snapshot()["paused"]))
		for Family in ["tap_hold", "layer", "pair", "shortcut", "key", "gesture"] {
			Rows := _KMW_With(Map("CategoryEnabled", All, "KeyCombinationTaps", Taps), _KMV_Rows.Bind(Family))
			AssertTrue(Rows != "", Family . " is still shown")
			for Row in StrSplit(Rows, "`n")
				AssertContains(Row, " off", "paused, " . Family)
		}
	} finally Suspend(0)
	AssertEqual("false", _LayMgrWeb_Json(KeyboardMap_Snapshot()["paused"]))
}
Test("keyboard map live: a switched-off category and the pause mark their rows off", _KMAP_WithSettings.Bind(_KMV_Gates))

_KMV_OwnersOfTheRows() {
	global TapKeyAssignments
	Found := Map("kind", "sequence", "scope", "all", "refused", false, "steps", [], "id", "a b", "action", "copy",
		"enabled", true, "count", 0)
	Snapshot := _KMW_Instead([[ShortcutSequencesList, (This) => [Found]], [LayoutManager_ActiveId, (This) => "my_layout"]],
		KeyboardMap_Snapshot)
	AssertEqual("my_layout", Snapshot["layout"], "the layout in use")
	Sequences := 0
	for Row in Snapshot["rows"] {
		Sequences += Row["family"] == "sequence"
		if Row["family"] == "gesture"
			AssertEqual(t("gesture.slots.tap_3"), Row["where"], "a gesture has its name")
	}
	AssertEqual(1, Sequences, "the sequences are shown")
	AssertEqual("Backquote caps_word", _KMV_Rows("key"), "an unassigned tap key is not")
	TapKeyAssignments := Map("number_row_left", "caps_word", "number_row_right_1", "copy", "number_row_right_2", "enter")
	AssertEqual("Backquote caps_word`nEqual enter`nMinus copy", _KMV_Rows("key"), "each tap key is on its own key")
	AssertTrue(_KeyboardMap_Keys() == _KeyboardMap_Keys(), "the names of the keys are read once")
}
Test("keyboard map live: sequences, gestures and tap keys come from their owners",
	_KMAP_WithSettings.Bind(_KMV_OwnersOfTheRows))





; =================================
; =================================
; ======= 2/ What keys type =======
; =================================
; =================================

; The levels of the map with these layout engines, as JSON with single quotes.
_KMV_Levels(Builtin, Registry, Values := Map(), Emulated := (*) => true) {
	Values["KLE_LevelIndex"] := Map("", 1, "s", 2, "o", 3, "so", 4)
	Values["KLE_KeyCodes"] := Map("SC010", 12, "SC012", 14)
	Resolve := (This, Model, Index, Code) => Map("Kind", Index == 4 ? "dead" : "text", "Text", Index . "/" . Code)
	Levels := _KMW_With(Values, () => _KMW_Instead([
		[KLPF_SystemKeycodeLayout, (This) => Map("16", "a", "17", "z", "18", "e")], [Keylayout_Resolve, Resolve],
		[BuiltinNumberRowIsActive, (This) => Builtin], [KeylayoutEmulation_LayerIsActive, (This, Leaf) => Registry],
		[ErgoptiLayout_PlusIsActive, (This, *) => false], [LayoutRowIsEmulated, Emulated]], _KeyboardMap_Levels))
	return StrReplace(_LayMgrWeb_Json(Levels), Chr(34), "'")
}

_KMV_Spec() {
	Text := (Value) => Map("text", Value), None := () => Map()
	return Map("terminators", Map(), "number_row_base", Map(), "levels", Map("base", Map("SC010", Text("b"), "SC011", Text("é")),
		"shift", Map("SC010", Text("B")), "altgr_number_row", None(), "altgr_rows", None(),
		"altgr_number_row_shift", None(), "altgr_rows_shift", None()))
}

_KMV_LayoutInUse() {
	System := "'KeyE':'e','KeyQ':'a','KeyW':'z'"
	AssertEqual("{'base':{" . System . "}}", _KMV_Levels(false, false), "the system's first level without an emulation")
	AssertEqual("{'altgr':{'KeyE':'3/14','KeyQ':'3/12'},'base':{'KeyE':'1/14','KeyQ':'1/12','KeyW':'z'},"
		. "'shift':{'KeyE':'2/14','KeyQ':'2/12'},'shift_altgr':{'KeyE':{'dead':'4/14'},'KeyQ':{'dead':'4/12'}}}",
		_KMV_Levels(false, true), "the four levels of a registry layout, over the system's")
	Rows := (This, Sc) => Sc != "SC012" && Sc != "SC011"
	AssertEqual("{'altgr':{'KeyQ':'3/12'},'base':{'KeyE':'e','KeyQ':'1/12','KeyW':'z'},'shift':{'KeyQ':'2/12'},"
		. "'shift_altgr':{'KeyQ':{'dead':'4/12'}}}", _KMV_Levels(false, true, , Rows), "a row switched off is the system's")
	Spec := () => Map("ERGOPTI_SPEC", _KMV_Spec())
	AssertEqual("{'altgr':{},'base':{'KeyE':'e','KeyQ':'b','KeyW':'é'},'shift':{'KeyQ':'B'},'shift_altgr':{}}",
		_KMV_Levels(true, false, Spec()), "the built-in layout")
	AssertEqual("{'altgr':{},'base':{'KeyE':'e','KeyQ':'b','KeyW':'z'},'shift':{'KeyQ':'B'},'shift_altgr':{}}",
		_KMV_Levels(true, false, Spec(), Rows), "with a row switched off")
	AssertEqual("{'base':{" . System . "}}", _KMV_Levels(true, false, Map("ERGOPTI_SPEC", 0)), "before it is built")
	AssertEqual("{'base':{" . System . "}}", _KMV_Levels(false, false, Spec()), "built but not in use")
}
Test("keyboard map live: the levels are those of the layout in use", _KMV_LayoutInUse)
