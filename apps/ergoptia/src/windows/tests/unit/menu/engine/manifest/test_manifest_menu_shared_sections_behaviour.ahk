; tests/unit/menu/engine/manifest/test_manifest_menu_shared_sections_behaviour.ahk

; ==============================================================================
; MODULE: Shared Menu Section Tests
; DESCRIPTION:
; A decoration may reuse one section, a failed extension build shows its error
; marker, and a parent or a submenu row keeps what its declaration gave it.
; ==============================================================================

#Requires AutoHotkey v2.0





_MMSS_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}





; ==================================
; ==================================
; ======= 1/ Shared Sections =======
; ==================================
; ==================================

_MMSS_Decoration(Root) {
	Root["shared"] := [Map("type", "---", "platforms", ["ahk"]),
		Map("type", "section_header", "i18n", "k.head", "unavailable", "hide")]
	Include := Map("type", "include", "section", "shared")
	Root["s"] := [Include, Include.Clone()]
	AssertEqual(1, _MR_TemplateInertPresentation("s", Map()), "one section may be included twice")
}
Test("shared sections: a decoration reuses a section of lines and headers", () => _MMSS_With(_MMSS_Decoration))

_MMSS_FailedBuild(Root, Key, Make, Owned) {
	global _MMXC_Builder
	_MMXC_Builder := (Target) => _MMRD_Throw()
	Answer := ""
	Text := _MMDG_Lines(() => Answer := Make())
	AssertEqual("made", Answer)
	AssertContains(Text, "BuildExtMenu for 'mmxc-extension' threw: the reader failed.")
	AssertEqual(1, TrayMenuItemCount(Owned[1]), "a build that threw shows its error marker")
}
Test("shared sections: a failed extension build shows its marker", () => _MMXC_With(_MMSS_FailedBuild))





; =====================================
; =====================================
; ======= 2/ Kept Declarations ========
; =====================================
; =====================================

_MMSS_Parents(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title"), Root["m"] := [Item]
	Item["i18n"] := 5
	AssertEqual(0, MenuRenderer_GroupReceiver("m", "g"), "a parent caption key is text")
	Item["i18n"] := "k.title", Item["caption_count_policy"] := Map()
	AssertEqual(0, MenuRenderer_GroupReceiver("m", "g"), "a malformed count policy")
	Numbered := Map("type", "group", "id", 5, "i18n", "k.numbered", "caption_format", "numbered",
		"caption_getter", "n")
	Getters := Map("n", () => "3")
	AssertEqual(0, _MR_ReadNumberedCaption(Numbered, Getters, &Caption), "a numbered row has a text id")
	Numbered["id"] := "g", Numbered["i18n"] := 5
	AssertEqual(0, _MR_ReadNumberedCaption(Numbered, Getters, &Caption), "a numbered row has a text key")
}
Test("shared sections: a parent keeps to a text declaration", () => _MMSS_With(_MMSS_Parents))

_MMSS_Cohort(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered",
		"caption_getter", "n")
	Rows := [Item], Root["m"] := Rows
	Cohort := _MR_NumberedCommandCohort(Item, "m", Map("c", (*) => 0), Map("n", () => "4"))
	AssertEqual(1, _MR_NumberedCommandCurrent(Cohort))
	Rows[1] := Item.Clone()
	AssertEqual(0, _MR_NumberedCommandCurrent(Cohort), "the drawn row was replaced in its menu")
}
Test("shared sections: a numbered command follows its declared row", () => _MMSS_With(_MMSS_Cohort))

_MMSS_Submenu(Root) {
	Entry := MenuRowEntry("tree", false), Sub := Menu(), Sub.Add("inside", (*) => 0)
	Target := Menu()
	_MR_RenderRows(Target, [Map("label", "Built", "submenu", Sub, "entry", Entry)], "x", 1)
	AssertTrue(Sub.HasOwnProp("_ErgoptiRowEntry") && Sub._ErgoptiRowEntry == Entry,
		"a supplied submenu keeps the entry of its row")
	Text := _MMDG_Lines(() => _MR_ExplicitCaption(Map("type", "label", "id", "a", "i18n", "k.a",
		"caption_layout", "prefix", "caption_joiner", " ", "caption_getter", "n"), Map("n", () => 5), &Caption))
	AssertContains(Text, "Invalid explicit caption receipt")
	Thrown := ""
	try MenuCapability_Register("abc", "o", "probe")
	catch TypeError as Failure
		Thrown := Failure.Message
	AssertEqual("Menu capability 'abc' needs a probe function.", Thrown)
}
Test("shared sections: a submenu row keeps its entry and refusals are named", () => _MMSS_With(_MMSS_Submenu))
