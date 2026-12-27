; tests/unit/shortcuts/ui/test_action_picker_slot_typeface.ahk

; ==============================================================================
; MODULE: Keyboard Slot List Typeface (Windows)
; DESCRIPTION:
; The native list of a keyboard-shortcut group asks Windows for Segoe UI, the
; typeface of the driver's dialogs. The request itself is recorded: a machine
; without that font (Wine) draws its default face whatever was asked.
; ==============================================================================

#Requires AutoHotkey v2.0

_APST_Typeface() {
	Original := Gui.Prototype.GetOwnPropDesc("SetFont")
	; The descriptor holds the method: called through itself it would be handed to it.
	SetFont := Original.Call, Requests := []
	Record(Window, Options := "", Face := "") {
		Requests.Push({ Window: Window, Title: Window.Title, Face: Face })
		return Face == "" ? SetFont(Window, Options) : SetFont(Window, Options, Face)
	}
	Gui.Prototype.DefineProp("SetFont", { Call: Record })
	try ShowKeyboardSlotPicker("primary_shift_")
	finally Gui.Prototype.DefineProp("SetFont", Original)
	Title := WindowTitle(t("dialog.keyboard_shortcut.title_prefix")
		. _KeyboardSlotFamilyLabel("primary_shift_") . " + …")
	Faces := ""
	for Request in Requests {
		if Request.Title == Title {
			Faces .= Request.Face . ";"
			Request.Window.Destroy()
		}
	}
	AssertEqual("Segoe UI;", Faces, "the slot list asks for the dialog typeface once")
}
Test("action picker slot list: its text is requested in Segoe UI", _APST_Typeface)
