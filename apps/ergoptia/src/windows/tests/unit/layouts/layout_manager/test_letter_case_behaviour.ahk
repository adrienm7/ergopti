; tests/unit/layouts/layout_manager/test_letter_case_behaviour.ahk

; ==============================================================================
; MODULE: Layout Letter Case Behaviour Tests (Windows)
; DESCRIPTION:
; Two texts that differ only by their capitals are two texts: a layout's name,
; an id, a state or a typed character. AutoHotkey's != ignores the case, unlike
; the comparisons of the Lua drivers, so each of these rules must use !== or !(==)
; (letter-case-2026-12-24).
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The emulation =======
; ================================
; ================================

_LLC_States() => _KTB_With(_KTB_Layout("emulate_top_row", false), _LLC_StatesBody)
_LLC_StatesBody(Sent) {
	global KLE_State
	_KTB_Load()
	AssertFalse(_KLE_BaseCriterion("SC010", false) ? true : false, "the top row is off")
	KLE_State := "None"
	AssertTrue(_KLE_BaseCriterion("SC010", false) ? true : false, "a dead key named None is pending, it is not « none »")
}
Test("layout letter case: a dead key named None is not the neutral state (letter-case-2026-12-24)", _LLC_States)

_LLC_Compositions() {
	Build(Output, Next := "") => _KLE_BuildCompositions(Map("Actions", Map(
		"one", Map("none", _KTB_When("e"), "acute", _KTB_When("x")),
		"two", Map("none", _KTB_When("e"), "acute", _KTB_When(Output, Next)))), _SEB_Held("one", "two"))
	AssertEqual("x", Build("x")["acute"]["e"]["Output"], "the same rule twice is one rule")
	AssertThrows(() => Build("X"), "two keys typing e compose x and X: the rule is ambiguous")
	Dead(Next) => _KLE_BuildCompositions(Map("Actions", Map(
		"one", Map("none", _KTB_When("e"), "acute", _KTB_When("", "double")),
		"two", Map("none", _KTB_When("e"), "acute", _KTB_When("", Next)))), _SEB_Held("one", "two"))
	AssertEqual("double", Dead("double")["acute"]["e"]["Next"])
	AssertThrows(() => Dead("Double"), "two dead keys whose names differ by a capital")
}
Test("layout letter case: a composition into x and X is ambiguous (letter-case-2026-12-24)", _LLC_Compositions)

_LLC_EmulationTable() {
	AssertTrue(SourceEmulation_Compile(_SEB_Table()) is Map)
	Table := _SEB_Table()
	Table["format"] := StrUpper(Table["format"])
	AssertThrows(() => SourceEmulation_Compile(Table), "another format name")
	Modifier(Mode) => _SEB_Table(Map("modifiers", [Map("id", "mine", "mode", Mode, "keys", [])]))
	AssertTrue(SourceEmulation_Compile(Modifier("held")) is Map)
	AssertThrows(() => SourceEmulation_Compile(Modifier("Held")), "a mode no key would ever follow")
}
Test("layout letter case: an emulation table names its format and modes exactly (letter-case-2026-12-24)", _LLC_EmulationTable)





; =====================================
; =====================================
; ======= 2/ The layout windows =======
; =====================================
; =====================================

_LLC_Composition() {
	Text := _LCH_Text(), Declaration := _LCH_Declaration()
	AssertEqual("accepted", _LCB_Refusal(() => LayoutComposer_Check(Declaration, Text)))
	_LCB_AssertRefused("The compiled layout is not named after the composition.",
		() => LayoutComposer_Check(Declaration, StrReplace(Text, "Composer Corpus", "COMPOSER CORPUS", true)), "another name")
	Id := LayoutRegistry_Composer()["id"]
	Other := StrReplace(Text, '"' . Id . '"', '"' . StrUpper(Id) . '"', true, &Replaced)
	Assert(Replaced >= 2, "the layout and its key map set are renamed together")
	_LCB_AssertRefused("The compiled layout is not a composer product.", () => LayoutComposer_Check(Declaration, Other), "another set")
	_LCB_AssertRefused("The layout source has an unknown format or version.",
		() => LayoutComposer_CheckSource(StrReplace(_LCS_Source(), '"ergopti-layout"', '"Ergopti-Layout"', true), _LCS_Keylayout()),
		"another source format")
}
Test("layout letter case: a composition keeps the exact name of its layout (letter-case-2026-12-24)", _LLC_Composition)

_LLC_StudioLayout() {
	Settings := StudioStore_SharedSettings()
	Check(Named) => StudioStore_Check(Settings, Map("id", "user_a", "text", '{"id":"' . Named . '"}'))
	AssertEqual("", Check("user_a"))
	AssertEqual("the layout names another id", Check("User_A"), "stored under an id the layout does not bear")
}
Test("layout letter case: a Studio layout is saved under the id it names (letter-case-2026-12-24)", _LLC_StudioLayout)

_LLC_StepState() {
	Report := ComposerCheck_NewReport()
	AssertThrows(() => ComposerCheck_Step(Report, "a", "FAIL"), "a state the verdict would not count")
	AssertEqual(0, Report["steps"].Length)
	AssertTrue(ComposerCheck_Passed(Report))
}
Test("layout letter case: a check step has a state its verdict reads (letter-case-2026-12-24)", _LLC_StepState)

_LLC_ExtensionFolder() {
	AssertEqual("", LayoutExtension_Problem(_CRB_Extended(_CRB_File("LICENCE", , "a"))))
	for Folder in ["A", "Pack"]
		AssertContains(LayoutExtension_Problem(_CRB_Extended(_CRB_File("LICENCE", , Folder))), "outside its registry folder",
			"the registry's paths are case-sensitive: " . Folder)
}
Test("layout letter case: an extension's file is in its own folder (letter-case-2026-12-24)", _LLC_ExtensionFolder)
