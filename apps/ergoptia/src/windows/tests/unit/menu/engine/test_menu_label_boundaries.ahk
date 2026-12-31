; tests/unit/menu/engine/test_menu_label_boundaries.ahk

; ==============================================================================
; MODULE: Menu Label Candidate Boundary Tests
; DESCRIPTION:
; The locale keys a manifest description is looked up under, in order, and what
; an entry that declares nothing asks for (menu/engine/manifest_descriptions.ahk);
; the error of a tray row built without its key (menu/engine/row_entries.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

_DLB_Candidates() {
	for Row in [["", "", ""],
			["menu.", "", "menu."],
			["layout.a_b", "", "layout.a_b"],
			["menu.x.a_b", "", "menu.x.a_b|x.a_b|x.ab"],
			["menu.hotstrings.", "", "menu.hotstrings.|hotstrings.|hotstrings."],
			["menu.hotstrings.a", "", "menu.hotstrings.a|hotstrings.a|hotstrings.a|a|a"],
			["same.a_b", "same.a_b", "same.a_b"],
			["", "x.a_b", "x.a_b|x.ab"],
			["", "hotstrings.", "hotstrings.|hotstrings."],
			["", "hotstrings.a", "hotstrings.a|a|a"],
			["", "k.dynamic.a_b", "k.dynamic.a_b|k.dynamic.ab|dynamichotstrings.a_b|dynamichotstrings.ab"]]
		AssertEqual(Row[3], _TSCS_Join(_MenuLabelCandidateKeys(Row[1], Row[2])),
			"« " . Row[1] . " » and « " . Row[2] . " »")
}
Test("menu label: the keys tried for a description, in order (menu-label-boundaries)", _DLB_Candidates)

; The keys a label asks of the locale while Body runs, when none is there.
_DLB_Asked(Body) {
	Keys := []
	_MWT_Override(I18nProbe, (Self, Key) => (Keys.Push(Key), ""), Body)
	return _TSCS_Join(Keys)
}

_DLB_Nothing() {
	AssertEqual("", MenuLabelFromManifestEntry(Map()), "an entry that declares nothing has no label")
	AssertEqual("no.such.key", MenuLabelFromDescriptionKey("no.such.key"), "a key nothing translates is shown as it is")
	AssertEqual("", _DLB_Asked(() => TryMenuLabelFromManifestEntry(Map())), "nor does it ask the locale")
	AssertEqual("only.this", _DLB_Asked(() => TryMenuLabelFromDescriptionKey("only.this")), "without a path the key alone is asked")
	AssertEqual("menu.__|__", _DLB_Asked(() => TryMenuLabelFromDescriptionKey("menu.__")), "an empty key is never asked")
}
Test("menu label: an entry asks only for what it declares (menu-label-boundaries)", _DLB_Nothing)

_DLB_Unkeyed(&Line) => (Line := A_LineNumber, MenuRowEntry("", false))

_DLB_RowKey() {
	Refusal := 0
	try _DLB_Unkeyed(&Line)
	catch as Err
		Refusal := Err
	AssertTrue(Refusal is ValueError)
	AssertEqual("A menu row entry needs its stable key.", Refusal.Message)
	AssertEqual(A_LineFile . ":" . Line, Refusal.File . ":" . Refusal.Line, "the error points at the line that built the row")
}
Test("row entry: a row without a key names who built it (menu-label-boundaries)", _DLB_RowKey)
