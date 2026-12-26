; tests/unit/ai/menu/test_off_variant_native_states.ahk

; ================================================================================
; MODULE: AI-Off Snapshot States And Reasons (Windows)
; DESCRIPTION:
; What a recorded row keeps of the state Windows gives a separator, and what the
; log says when a start cannot use the recorded menus.
;
; ROOT CAUSE ENCODED:
; Windows calls a separator greyed as well, so the menu read back never equaled
; the one drawn; and a start that ignored the snapshot did not say why.
; ================================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ States And Reasons =======
; =====================================
; =====================================

; The record of a menu whose rows the system gives this state.
_LAON_Recorded(Target, State) {
	return _LAOV_With([[MenuPopulation_OnInitPopup, (*) => 0], [TrayMenuHandleItemState, (*) => State]],
		_AiOffVariant_Dump.Bind("llm", Target.Handle, 0))
}

_LAON_Separators() {
	Target := Menu()
	Target.Add("On", (*) => 0)
	; State given by the system, state recorded
	for Row in [[0x803, 0x800], [0x800, 0x800], [0x003, 0x003], [0x00B, 0x00B], [0x10800, 0x800], [0x10008, 0x008]] {
		AssertEqual("menu|llm|0|" . Row[2] . "|On`n", _LAON_Recorded(Target, Row[1]), "state " . Row[1])
	}
}
Test("AI-off menus: a separator is recorded as nothing but a separator", _LAON_Separators)

_LAON_SubmenuState() {
	Target := Menu(), Child := Menu()
	Child.Add("Deep", (*) => 0), Target.Add("More", Child)
	; The high byte of a submenu counts its rows: eight of them are no separator
	Text := _LAOV_With([[MenuPopulation_OnInitPopup, (*) => 0], [TrayMenuHandleItemState, (Handle, *) => Handle == Target.Handle ? 0x810 : 0]],
		_AiOffVariant_Dump.Bind("llm", Target.Handle, 0))
	AssertEqual("menu|llm|0|16|More`nmenu|llm|1|0|Deep`n", Text)
}
Test("AI-off menus: a submenu of eight rows is no separator", _LAON_SubmenuState)

_LAON_Reasons() {
	_LAOV_InFolder((Root) => _LAOV_With([[AiOffVariant_SnapshotKey, () => "now"]], Body.Bind(Root)))
	Body(Root) {
		Read := () => AssertEqual(false, AiOffVariant_ReadSnapshot())
		AssertEqual(1, _LPP_LinesWith(_LACN_Logged(Read), "INFO", "No AI-off menu snapshot is recorded."), "no file")
		_LAOM_Read(Root, "key|before`nn_predictions|2`nmenu|llm|0|0|On`n")
		AssertEqual(1, _LPP_LinesWith(_LACN_Logged(Read), "INFO",
			"The AI-off menu snapshot was recorded for « before », this start is « now »."), "another start's file")
		_LAOM_Read(Root, "key|now`nn_predictions|2`nmenu|llm|0|0|On`n")
		AssertEqual(0, _LPP_LinesWith(_LACN_Logged(AiOffVariant_ReadSnapshot), "INFO", "AI-off menu snapshot"), "a file that serves")
	}
}
Test("AI-off menus: the log says why the recorded menus are not used", _LAON_Reasons)
