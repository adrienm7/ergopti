; tests/unit/settings/data/test_rows_registry_reading.ahk

; ==============================================================================
; MODULE: Layout Row Registry Reading Tests
; DESCRIPTION:
; Which physical keys each emulated row takes from the registry and in which
; order, and which row the number-row ordering reads: a key outside the four
; character rows must never be captured by a layout emulation.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk




_TLRR_Key(Row, Col, Extra := "") {
	Key := Map("kind", "key", "group", "alphanumeric", "geometry", Map("iso", Map("row", Row, "col", Col)))
	if Extra is Map {
		for Name, Value in Extra
			Key[Name] := Value
	}
	return Key
}

_TLRR_Join(List) {
	Out := ""
	for Item in List
		Out .= (A_Index == 1 ? "" : ",") . Item
	return Out
}

_TLRR_OnlyCharacterKeysLeftToRight() {
	Keys := Map(
		"e", _TLRR_Key(1, 5), "d", _TLRR_Key(1, 4), "c", _TLRR_Key(1, 3), "a", _TLRR_Key(1, 1),
		"b", _TLRR_Key(1, 2), "null_send", _TLRR_Key(2, 1, Map("ahk_send", {})),
		"empty_send", _TLRR_Key(3, 1, Map("ahk_send", "")), "bottom", _TLRR_Key(4, 1),
		"named", _TLRR_Key(1, 0, Map("ahk_send", "Tab")),
		"other_kind", _TLRR_Key(1, 0, Map("kind", "modifier")),
		"other_group", _TLRR_Key(1, 0, Map("group", "numpad")),
		"no_geometry", _TLRR_Key(1, 0, Map("geometry", "iso")),
		"no_iso", _TLRR_Key(1, 0, Map("geometry", Map("ansi", Map()))),
		"row_text", _TLRR_Key("1", 0), "row_zero", _TLRR_Key(0, 0), "row_five", _TLRR_Key(5, 0),
		"no_row", _TLRR_Key(1, 0, Map("geometry", Map("iso", Map("col", 0)))),
		"not_a_record", "key")
	Rows := LayoutRowsPolicyKeys(Map("keys", Keys))
	AssertEqual("a,b,c,d,e", _TLRR_Join(Rows["number_row"]), "sorted by column")
	AssertEqual("null_send", _TLRR_Join(Rows["top_row"]))
	AssertEqual("empty_send", _TLRR_Join(Rows["home_row"]))
	AssertEqual("bottom", _TLRR_Join(Rows["bottom_row"]))
	AssertEqual(4, Rows.Count)
	Same := LayoutRowsPolicyKeys(Map("keys", Map("n", _TLRR_Key(1, 2), "m", _TLRR_Key(1, 2), "z", _TLRR_Key(1, 1))))
	AssertEqual("z,m,n", _TLRR_Join(Same["number_row"]), "two keys of one column keep the registry's order")
	Empty := LayoutRowsPolicyKeys(Map("keys", Map()))
	for Row in ["number_row", "top_row", "home_row", "bottom_row"]
		AssertEqual(0, Empty[Row].Length, Row)
	for Registry in ["registry", Map(), Map("keys", [])]
		AssertRefused("TypeError", "The layout rows need the physical-key registry.", LayoutRowsPolicyKeys.Bind(Registry))
	; A key of a row without a place in it: alone, then beside a sound one.
	for Column in ["", "1", [1]]
		for Beside in [false, true]
			AssertRefused("TypeError", "The layout rows need the column of the key lost.",
				LayoutRowsPolicyKeys.Bind(Map("keys", Beside
					? Map("a", _TLRR_Key(1, 1), "lost", _TLRR_Key(1, Column)) : Map("lost", _TLRR_Key(1, Column)))))
	AssertRefused("TypeError", "The layout rows need the column of the key lost.", LayoutRowsPolicyKeys.Bind(
		Map("keys", Map("lost", _TLRR_Key(1, 0, Map("geometry", Map("iso", Map("row", 1))))))))
	AssertEqual("half,one", _TLRR_Join(LayoutRowsPolicyKeys(
		Map("keys", Map("one", _TLRR_Key(1, 1), "half", _TLRR_Key(1, 0.5))))["number_row"]), "a column may be a fraction")
}
Test("layout rows: each row is its character keys, left to right", _TLRR_OnlyCharacterKeysLeftToRight)

_TLRR_SwitchesAreBooleans() {
	Layout := Map("emulate_number_row", false, "emulate_top_row", true, "emulate_home_row", false,
		"emulate_bottom_row", true)
	for Row in ["number_row", "top_row", "home_row", "bottom_row"]
		AssertEqual(Layout["emulate_" . Row], LayoutRowsPolicyEmulates(Layout, Row), Row)
	AssertRefused("ValueError", "Unknown layout row: space_row",
		LayoutRowsPolicyEmulates.Bind(Map("emulate_space_row", true), "space_row"))
	NoSwitch := "The layout row switch emulate_top_row is not a boolean."
	for Value in ["1", 2, 1.0, ""]
		AssertRefused("ValueError", NoSwitch, LayoutRowsPolicyEmulates.Bind(Map("emulate_top_row", Value), "top_row"))
	AssertRefused("ValueError", NoSwitch, LayoutRowsPolicyEmulates.Bind(Map(), "top_row"))
	AssertRefused("ValueError", NoSwitch, LayoutRowsPolicyEmulates.Bind("layout", "top_row"))
}
Test("layout rows: a row is emulated only by its own boolean switch", _TLRR_SwitchesAreBooleans)

_TLRR_NumberRowSource() {
	On := Map("emulate_number_row", true), Off := Map("emulate_number_row", false)
	AssertEqual("emulated", LayoutRowsPolicyNumberRowSource(true, On))
	AssertEqual("native", LayoutRowsPolicyNumberRowSource(true, Off))
	AssertEqual("native", LayoutRowsPolicyNumberRowSource(false, On))
}
Test("layout rows: the number-row ordering reads the row that is typed", _TLRR_NumberRowSource)
