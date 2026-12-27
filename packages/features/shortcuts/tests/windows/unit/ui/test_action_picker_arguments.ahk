; tests/unit/shortcuts/ui/test_action_picker_arguments.ahk

; ==============================================================================
; MODULE: Action Picker Argument Tests
; DESCRIPTION:
; Which function a refused request names, what a picker without a binding
; shows, and the slot list's margins when the system text is bigger.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPA_Origin(Slot, Items := 0) {
	try ShowActionPicker("t", "none", (Id) => 1, false, "", Slot, Items)
	catch Error as Failure
		return Failure.What
	return "not refused"
}

_TAPA_RefusalsNameThePicker(F) {
	After := (Id) => 0
	for Label, Origin in Map(
		"an incomplete slot", _TAPA_Origin(Map()),
		"a slot that is no Map", _TAPA_Origin(1),
		"items that are no Array", _TAPA_Origin(0, 1),
		"a slot with other items", _TAPA_Origin(Map("items", [], "after_close", After), []))
		AssertEqual("ShowActionPicker", Origin, Label)
}
Test("action picker arguments: a refusal names the picker (action-picker-ui-arguments)",
	(*) => TAPW_With(TAPW_Host(), _TAPA_RefusalsNameThePicker))

_TAPA_NoBinding(F) {
	global _ActPickWeb_InitJs, GestureActionParameters
	Saved := GestureActionParameters
	GestureActionParameters := Saved.Clone()
	GestureActionParameters["mutated__send_text"] := "another binding's text"
	try {
		AssertTrue(ShowActionPicker("t", "none", (Id) => 1, false, , 0,
			[{Type: "action", Id: "send_text", Label: "Text"}]))
		Data := TAPW_InitData(_ActPickWeb_InitJs)
		AssertEqual("", Data["items"][1]["parameterValue"], "a picker for no binding shows no stored value")
	} finally GestureActionParameters := Saved
}
Test("action picker arguments: without a binding no stored value is shown (action-picker-ui-arguments)",
	(*) => TAPW_With(TAPW_Host(), _TAPA_NoBinding))

; The default margins follow the font, so only a bigger system text tells the
; list's own margins from them.
_TAPA_BiggerText(F) {
	global A11Y_TEXT_SCALE_KEY, A11Y_TEXT_SCALE_VALUE, KeyboardShortcutAssignments
	SavedKey := A11Y_TEXT_SCALE_KEY
	Root := "HKCU\Software\tapa-test-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
	Had := IsSet(KeyboardShortcutAssignments)
	Saved := Had ? KeyboardShortcutAssignments : 0
	try {
		A11Y_TEXT_SCALE_KEY := Root
		RegWrite(225, "REG_DWORD", Root, A11Y_TEXT_SCALE_VALUE)
		KeyboardShortcutAssignments := Map()
		ShowKeyboardSlotPicker("primary_shift_")
		Window := _TAPK_SlotWindow()
		AssertTrue(IsObject(Window))
		AssertEqual(12, Window.MarginX)
		AssertEqual(12, Window.MarginY)
		Prompt := _TAPK_Controls(Window)[1]
		Prompt.GetPos(&X, &Y)
		AssertEqual("12,12", X . "," . Y)
	} finally {
		if IsObject(Left := _TAPK_SlotWindow())
			Left.Destroy()
		KeyboardShortcutAssignments := Had ? Saved : unset
		A11Y_TEXT_SCALE_KEY := SavedKey
		try RegDeleteKey(Root)
	}
}
Test("action picker arguments: the slot list keeps its margins with bigger text (action-picker-ui-arguments)",
	(*) => TAPW_With(TAPW_Scope(), _TAPA_BiggerText))
