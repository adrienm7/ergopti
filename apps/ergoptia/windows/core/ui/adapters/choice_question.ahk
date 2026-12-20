; core/ui/adapters/choice_question.ahk

; ==============================================================================
; MODULE: Two-Choice Question (Windows)
; DESCRIPTION:
; A question with two labelled buttons that does not wait for its answer: the
; caller goes on and is told the clicked label once. The field report asks
; with it whether to stop a running report and what to do with an interrupted
; one (diagnostics/ui/field_check/field_report.ahk).
;
; FEATURES & RATIONALE:
; 1. Never kept on top (ui-focus-not-topmost): the question is focused when
;    shown; an owner window, when given, keeps it above that window only, so a
;    step that brings the field report in front cannot hide it.
; 2. One answer: the first button is the default; Escape and the close box
;    answer ""; the window closes before the caller is told.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Question ==========
; ==============================
; ==============================

/**
 * Shows a two-button question and returns at once.
 * @param {String} Title Brandless caption.
 * @param {String} Text The question.
 * @param {String} First The default button's label.
 * @param {String} Second The other button's label.
 * @param {Func} Done (Label) once, with the clicked label or "".
 * @param {Gui|Integer} OwnerGui The window the question stays above, or 0.
 */
ChoiceQuestion_Ask(Title, Text, First, Second, Done, OwnerGui := 0) {
	State := {Answered: false}
	Options := "-MinimizeBox"
	if (OwnerGui is Gui) {
		; A destroyed owner has no handle: the question then stands alone.
		try Options .= " +Owner" . OwnerGui.Hwnd
	}
	Window := Gui(Options, WindowTitle(Title))
	Gui_SetFont(Window, "s10")
	Window.AddText("w440", Text)
	FirstButton := Window.AddButton("Default w210", First)
	SecondButton := Window.AddButton("x+20 w210", Second)
	Answer := _ChoiceQuestion_Answer.Bind(State, Window, Done)
	FirstButton.OnEvent("Click", Answer.Bind(First))
	SecondButton.OnEvent("Click", Answer.Bind(Second))
	Window.OnEvent("Close", Answer.Bind(""))
	Window.OnEvent("Escape", Answer.Bind(""))
	Window.Show()
	WMPresentWindow(Window)
}

; One answer: the first one closes the question and is told.
_ChoiceQuestion_Answer(State, Window, Done, Label, *) {
	if State.Answered
		return
	State.Answered := true
	Window.Destroy()
	Done.Call(Label)
}
