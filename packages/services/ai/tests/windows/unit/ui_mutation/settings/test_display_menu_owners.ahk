; tests/unit/ai/ui_mutation/settings/test_display_menu_owners.ahk

; ==============================================================================
; MODULE: AI Display Submenu Owner Tests
; DESCRIPTION:
; The display submenu hands each click to the owner it was given, and offers the
; whole declared range of indentations.
; ==============================================================================

#Requires AutoHotkey v2.0


_DMO_StreamingRowUsesItsGivenOwner() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		Given := [], Production := []
		_SET_Stubs([LLM_Menu_ToggleBool, (Self, Key) => (Production.Push(Key), true)], _Check)
		_Check() {
			Built := LLM_Menu_BuildDisplayMenu(, , (*) => (Given.Push("streaming"), true))
			try _LMT_InfoBarCallback(Built, _SET_Position(Built, "menu.llm.show_streaming")).Call()
			finally _CTC_ReleaseMenu(Built)
			AssertEqual(1, Given.Length, "a click on the streaming check reaches the owner given to the submenu")
			AssertEqual(0, Production.Length, "and not the production setting")
		}
	}
}
Test("display owners: the streaming check calls the owner given to the submenu", _DMO_StreamingRowUsesItsGivenOwner)

_DMO_IndentRangeIsTheDeclaredOne() {
	Declared := ManifestFindEntryByPath(ConfigKey.LLM_DISPLAY_PRED_INDENT)["choice_values"]
	Offered := _LLMMenuBuildIndentRange()
	AssertTrue(Offered is Array, "the indentation submenu has values to offer")
	AssertEqual(Declared[1], Offered[1], "from the lowest declared indentation")
	AssertEqual(Declared[Declared.Length], Offered[Offered.Length], "to the highest one")
}
Test("display owners: the indentation choices cover the declared range", _DMO_IndentRangeIsTheDeclaredOne)
