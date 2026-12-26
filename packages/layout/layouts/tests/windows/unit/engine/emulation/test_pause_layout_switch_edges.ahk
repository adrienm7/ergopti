; tests/unit/layouts/engine/emulation/test_pause_layout_switch_edges.ahk

; ==============================================================================
; MODULE: Pause Layout Switch Edge Tests
; DESCRIPTION:
; A user with a single installed layout must still be able to pick it, and
; settings which are not loaded are reported as such.
; ==============================================================================

#Requires AutoHotkey v2.0





_PLSE_OneLayout() => _PLSB_With(Map("pause_switch_enabled", true, "on_pause", "", "on_resume", ""), _PLSE_OneLayoutBody)
_PLSE_OneLayoutBody() {
	Writes := []
	Rows := PauseLayoutSwitch_MenuRows(() => [Map("id", "0000040C", "label", "French", "hkl", 1)],
		(Path, Value) => Writes.Push(Path . "=" . Value))
	Picker := Rows[2]["items"]
	AssertEqual(3, Picker.Length, "no change, a separator and the one layout")
	AssertEqual("French", Picker[3]["label"])
	Picker[3]["action"].Call()
	AssertEqual("layout.on_pause=0000040C", Writes[1])
}
Test("pause layout switch edges: the only installed layout is offered", _PLSE_OneLayout)

_PLSE_Unloaded() {
	for Unloaded in [0, Map(), Map("layout", "outdated")] {
		Refusal := ""
		try PauseLayoutSwitch_Settings(Unloaded)
		catch Error as Failure
			Refusal := Failure.Message
		AssertContains(Refusal, "layout settings are not loaded", "input #" . A_Index)
	}
}
Test("pause layout switch edges: unloaded settings are refused by name", _PLSE_Unloaded)
