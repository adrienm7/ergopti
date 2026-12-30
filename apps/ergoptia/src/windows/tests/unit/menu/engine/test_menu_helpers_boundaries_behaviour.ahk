; tests/unit/menu/engine/test_menu_helpers_boundaries_behaviour.ahk

; ==============================================================================
; MODULE: Menu Helper Boundary Tests
; DESCRIPTION:
; Counts at their exact length, what a default-section choice draws and refuses,
; the entries an extension file really holds, and the order of its sections
; (menu/engine/helpers.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

_MHB_Counts() {
	global _TomlCountCache
	_TMFB_Count("iban_prefixes", Map("iban", "FR76 3"), 0, "five characters and a space are too few")
	_TMFB_Count("iban_prefixes", Map("iban", "FR7630001"), 1, "a longer unspaced account has one trigger too")
	_TMFB_Count("ssn_prefixes", Map("social_security_number", "1850578"), 1, "as has a longer unspaced number")
	_TMFB_Count("phone_prefixes", Map("phone_number", "0712345678", "phone_number_clean", "07 12"), 6,
		"five characters are enough for a formatted number")
	_TomlCountCache := Map("date", 99)
	AssertEqual(1, CountDynamicSection("date"), "a count kept for a file of that name is another one")
}
Test("menu helper boundaries: a count follows the exact length of the value (menu-helper-boundaries)",
	(*) => _TMFB_WithPersonal(_MHB_Counts))

; Chooses a default section with the renderer replaced. Returns what it drew.
_MHB_Choose(SecName, Answers) {
	global _PrevDefaultLabel
	Seen := {Captions: [], Checked: "never", Result: "", Label: ""}
	Saved := IsSet(_PrevDefaultLabel) ? _PrevDefaultLabel : unset
	Row(Self, Key, Id, Child, Getters) {
		Seen.Captions.Push(Getters["personal_default_label"].Call())
		return Seen.Captions.Length == 2 && !Answers.NewRow ? false : Map("label", "row")
	}
	Repaint(Self, Child, Parent, Old, New, Checked, Commit) => (Seen.Checked := Checked, Answers.Repaint)
	Toml := Map("sections", Map("alpha", Map()))
	try {
		_PrevDefaultLabel := "before"
		Choose() => _SetPersonalDefaultSection(SecName, 0, Toml, 0, Map("alpha", "Alpha #2"))
		Seen.Result := _MWT_Override(MenuRenderer_GroupRow, Row,
			() => _MWT_Override(MenuRenderer_RepaintTemplateChild, Repaint, Choose))
		Seen.Label := _PrevDefaultLabel
	} finally _PrevDefaultLabel := IsSet(Saved) ? Saved : unset
	return Seen
}

_MHB_DefaultSection() {
	None := t("menu.hotstrings.default_none")
	for Row in [["", None, None], ["alpha", "Alpha #2", "Alpha #2"], ["gone", "gone", ""]] {
		Seen := _MHB_Choose(Row[1], {NewRow: true, Repaint: true})
		AssertEqual("before|" . Row[2], _TSCS_Join(Seen.Captions), "from the old caption to the new")
		AssertEqual(Row[3], Seen.Checked, "the ticked row of « " . Row[1] . " »")
		AssertEqual(true, Seen.Result)
		AssertEqual(Row[2], Seen.Label, "the next choice starts from this caption")
	}
	Refused := _MHB_Choose("alpha", {NewRow: true, Repaint: false})
	AssertEqual(false, Refused.Result)
	AssertEqual("before", Refused.Label, "a refused repaint keeps the caption that is drawn")
	Unnamed := _MHB_Choose("alpha", {NewRow: false, Repaint: true})
	AssertEqual(false, Unnamed.Result)
	AssertEqual("never", Unnamed.Checked, "without a new caption nothing is repainted")
}
Test("menu helper boundaries: a default section is drawn whole or not at all (menu-helper-boundaries)",
	_MHB_DefaultSection)

_MHB_Files() {
	global _ParseExtTomlSectionsCache
	Saved := IsSet(_ParseExtTomlSectionsCache) ? _ParseExtTomlSectionsCache : unset
	Path := A_Temp . "\menu_mhb_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	try {
		_ParseExtTomlSectionsCache := Map()
		Lines := _DRB_Logged(() => AssertEqual(0, _ParseExtTomlSections(Path).Length))
		AssertEqual(0, Lines.Length, "a file that is gone is no failure to report")
		_ParseExtTomlSectionsCache := Map()
		AssertEqual(0, _PBB_Calls(HotstringsFileText, () => _ParseExtTomlSections(Path)).Length, "nor is it read")
		_ParseExtTomlSectionsCache := Map()
		FileAppend('[one]`n"#tag" = "v"`nplain = "v"`n', Path, "UTF-8-RAW")
		AssertEqual(2, _ParseExtTomlSections(Path)[1]["count"], "a quoted key may start with a number sign")
	} finally {
		_ParseExtTomlSectionsCache := IsSet(Saved) ? Saved : unset
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("menu helper boundaries: an extension file counts what it holds (menu-helper-boundaries)", _MHB_Files)

_MHB_Lists() {
	global _FmtCountCache
	Names := ["c", "b", "a"]
	_HS_BubbleSort(Names)
	AssertEqual("a|b|c", _TSCS_Join(Names), "a reversed list is sorted whole")
	Twins := ["Same", "same"]
	_HS_BubbleSort(Twins)
	AssertEqual("Same|same", _TSCS_Join(Twins), "names that differ by case alone keep their order")
	Labels := _HS_BuildDisambiguatedSectionLabels(Map("sections_order", ["-", "a"],
		"sections", Map("-", Map("description", "separator"), "a", Map("description", "A"))))
	AssertEqual(1, Labels.Count, "a separator is never a section, whatever the file declares")
	Saved := _FmtCountCache
	try {
		_FmtCountCache := Map()
		AssertEqual("1 234", FmtCount(1234))
		AssertEqual("1 234", _FmtCountCache.Get(1234, ""), "a formatted count is formatted once")
	} finally _FmtCountCache := Saved
}
Test("menu helper boundaries: section names are sorted and told apart (menu-helper-boundaries)", _MHB_Lists)
