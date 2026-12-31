; tests/unit/ai/ui_mutation/menu/test_off_reason.ahk

; ==============================================================================
; MODULE: Reason Of The Gray AI Rows Tests
; DESCRIPTION:
; With the AI off, every settings row of its native menu is gray and says that the
; category is off, as on macOS and Linux. With the AI on, no row says so.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ The Settings Rows, Drawn ========
; ============================================
; ============================================

; The rows of the built menu that hold the caption of a settings row.
_ORS_SettingsRows(Built) {
	Model := _LLM_Menu_ModelCaptionText()
	Heads := Map("llm_model", LLM_ModelSelectorCaption("api", Model),
		"llm_profile", LLM_Menu_GetProfileLabel("basic"))
	for Row in _MR_GetMenuDef("llm_menu")
		if _MR_Get(Row, "type") == "group" && _MR_IsForAhk(Row)
			Heads[Row["id"]] := t(Row["i18n"])
	Found := Map()
	for Row in _MCO_Rows(Built)
		for Id, Head in Heads
			if InStr(Row["label"], Head, true)
				Found[Id] := Row
	AssertEqual(7, Heads.Count, "the settings rows of the Windows AI menu")
	for Id in Heads
		AssertTrue(Found.Has(Id), Id . " is drawn")
	return Found
}

_ORS_OffSaysWhy() {
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := _LBMS_Fixture()
	HadHandle := IsSet(_LLM_Menu_Handle), SavedHandle := HadHandle ? _LLM_Menu_Handle : 0
	_LLM_Menu_Handle := Menu()
	Suffix := " — " . _MR_ReasonHead(t("menu.category_off_reason"))
	try {
		for Enabled in [true, false] {
			_LLM_Menu["enabled"] := Enabled
			Built := LLM_Menu_BuildSubmenu()
			try {
				for Id, Row in _ORS_SettingsRows(Built) {
					AssertEqual(!Enabled, Row["greyed"], Id . " is gray only while the AI is off")
					AssertEqual(!Enabled, SubStr(Row["label"], -StrLen(Suffix)) == Suffix,
						Id . " names the category that is off: " . Row["label"])
					AssertEqual(Enabled ? 0 : 1, _ORS_Count(Row["label"], Suffix), Id . " says it once")
				}
			} finally Built.Delete()
		}
	} finally {
		_LBMS_LeaveBackend()
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? SavedHandle : unset
	}
}
Test("llm menu: each settings row of an AI that is off says why it is gray", _ORS_OffSaysWhy)

_ORS_Count(Text, Needle) {
	StrReplace(Text, Needle, "", true, &Count)
	return Count
}

; A configuration that refuses writes is another cause: with the AI off, the
; profile row names the category alone, so the user learns what to do first.
_ORS_OneReasonAtATime() {
	_MNU_Run(Body)
	Body(S) {
		S.Stub(_LLM_Menu_ConfigBlockReason, () => "menu.llm.save_unavailable")
		S.Stub(_LLM_Menu_EmitRow, (*) => [Map("label", "Profile", "submenu", Menu())])
		Target := Menu()
		Row := _LLM_Menu_EmitCapturedRow(Target, "llm_profile", true, [], Target, "LLM")[1]
		AssertFalse(Row.Has("disabled_reason_key"), "off: the renderer names the category")
		Row := _LLM_Menu_EmitCapturedRow(Target, "llm_profile", false, [], Target, "LLM")[1]
		AssertEqual("menu.llm.save_unavailable", Row["disabled_reason_key"], "on: the file is the cause")
	}
}
Test("llm menu: the profile row names one cause at a time", _ORS_OneReasonAtATime)
