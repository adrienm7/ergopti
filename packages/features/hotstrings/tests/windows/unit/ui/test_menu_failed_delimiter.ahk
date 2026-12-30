; tests/unit/hotstrings/ui/test_menu_failed_delimiter.ahk

; ==============================================================================
; MODULE: A Delimiter Whose Answer Failed
; DESCRIPTION:
; The « new delimiter » dialog reads the character, then the box to swallow it. An
; answer that fails between the two adds nothing once the user closes the dialog.
; ==============================================================================

#Requires AutoHotkey v2.0

_MFD_BoxGone() {
	Calls := [], Failed := ""
	Gone(*) {
		throw Error("The control is destroyed.")
	}
	Answer(Window, Edit, Check, Button) {
		Edit.Value := "¤", Check.DefineProp("Value", { Get: Gone })
		try Button.Click.Call()
		catch as Err
			Failed := Err.Message
		Window.Closers["Escape"].Call()
	}
	Added := _HMD_Dialog(Calls, Answer)
	AssertEqual("The control is destroyed.", Failed, "the click stopped after the character")
	AssertExact(0, Added, "the dialog closed without an answer")
	AssertEqual("destroyed", Calls[Calls.Length], "and no delimiter is added")
}
Test("hotstring menu delimiters: an answer that failed halfway adds nothing (menu-failed-delimiter)", _MFD_BoxGone)
