; core/ui/adapters/choice_question.ahk

; ==============================================================================
; MODULE: Choice Question (Windows)
; DESCRIPTION:
; A question with labelled buttons that does not wait for its answer: the
; caller goes on and is told the clicked label once. The field report asks
; with two buttons whether to stop a running report and what to do with an
; interrupted one (diagnostics/ui/field_check/field_report.ahk); the Gestures
; « Infos… » dialog offers its two setup actions beside OK
; (gestures/ui/menu/gestures.ahk), which a message box cannot label.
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
	_ChoiceQuestion_Show(Title, Text, [First, Second], Done, OwnerGui, "w210", 440)
}

/**
 * Shows a question with two or more buttons, each as wide as its label, and
 * returns at once: a translated label longer than a fixed width is not cut.
 * @param {String} Title Brandless caption.
 * @param {String} Text The question.
 * @param {Array} Labels The button labels, left to right; the first is the default.
 * @param {Func} Done (Label) once, with the clicked label or "".
 * @param {Gui|Integer} OwnerGui The window the question stays above, or 0.
 * @returns {Gui} The open question.
 */
ChoiceQuestion_AskAmong(Title, Text, Labels, Done, OwnerGui := 0) {
	return _ChoiceQuestion_Show(Title, Text, Labels, Done, OwnerGui, "", 560)
}

; Builds and shows the question: the buttons on one row, the first the default.
_ChoiceQuestion_Show(Title, Text, Labels, Done, OwnerGui, ButtonOptions, TextWidth) {
	if !(Labels is Array) || Labels.Length < 2
		throw ValueError("A choice question needs at least two button labels.", -1)
	State := {Answered: false}
	Options := "-MinimizeBox"
	if (OwnerGui is Gui) {
		; A destroyed owner has no handle: the question then stands alone.
		try Options .= " +Owner" . OwnerGui.Hwnd
	}
	Window := Gui(Options, WindowTitle(Title))
	Gui_SetFont(Window, "s10")
	Window.AddText("w" . TextWidth, Text)
	Answer := _ChoiceQuestion_Answer.Bind(State, Window, Done)
	for Index, Label in Labels {
		Button := Window.AddButton(Trim((Index = 1 ? "Default " : "x+20 ") . ButtonOptions), Label)
		Button.OnEvent("Click", Answer.Bind(Label))
	}
	Window.OnEvent("Close", Answer.Bind(""))
	Window.OnEvent("Escape", Answer.Bind(""))
	Window.Show()
	WMPresentWindow(Window)
	return Window
}

; One answer: the first one closes the question and is told.
_ChoiceQuestion_Answer(State, Window, Done, Label, *) {
	if State.Answered
		return
	State.Answered := true
	Window.Destroy()
	Done.Call(Label)
}
