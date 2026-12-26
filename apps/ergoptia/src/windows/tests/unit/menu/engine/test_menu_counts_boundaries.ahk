; tests/unit/menu/engine/test_menu_counts_boundaries.ahk

; ==============================================================================
; MODULE: Menu Counts and Labels Boundaries
; DESCRIPTION:
; The cases at the edges of the menu helpers: a section an extension declares
; with no entry, sections given in reverse order, and three sections sharing one
; description.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMCB_EmptyAndReversedSections() {
	global _ParseExtTomlSectionsCache
	Saved := IsSet(_ParseExtTomlSectionsCache) ? _ParseExtTomlSectionsCache : unset
	Path := A_Temp . "\menu_tmcb_" . A_TickCount . ".toml"
	FileAppend('[delta]`nd = "1"`n[charlie]`n[bravo]`nb = "1"`n[alpha]`n', Path, "UTF-8-RAW")
	try {
		_ParseExtTomlSectionsCache := Map()
		Seen := ""
		for Row in _ParseExtTomlSections(Path)
			Seen .= Row["description"] . "=" . Row["count"] . ";"
		AssertEqual("alpha=0;bravo=1;charlie=0;delta=1;", Seen,
			"an empty section is listed with a count of zero, and all are sorted")
	} finally {
		_ParseExtTomlSectionsCache := IsSet(Saved) ? Saved : unset
		FileDelete(Path)
	}
}
Test("menu counts: empty extension sections are listed, in order", _TMCB_EmptyAndReversedSections)

_TMCB_RepeatedDescriptions() {
	Sections := Map()
	Order := []
	for Name, Description in Map("a", "Same", "b", "same", "c", "Same", "d", "Same #2")
		Sections[Name] := Map("description", Description)
	for Name in ["a", "-", "b", "c", "d", "gone"]
		Order.Push(Name)
	Labels := _HS_BuildDisambiguatedSectionLabels(Map("sections_order", Order, "sections", Sections))
	AssertEqual(4, Labels.Count)
	AssertEqual("Same", Labels["a"])
	AssertEqual("same #2", Labels["b"], "a native menu matches labels without case")
	AssertEqual("Same #3", Labels["c"])
	AssertEqual("Same #2 #2", Labels["d"], "a description that reads like a suffix stays distinct")
}
Test("menu counts: repeated section descriptions get distinct labels", _TMCB_RepeatedDescriptions)
