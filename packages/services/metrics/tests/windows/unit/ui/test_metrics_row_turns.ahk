; tests/unit/metrics/ui/test_metrics_row_turns.ahk

; ==============================================================================
; MODULE: Metrics Row Turns Tests
; DESCRIPTION:
; What a click on a widget row answers and touches when it comes from a thread
; that nothing may interrupt, and when its surface is no window.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk

_KLRT_Answers(Home) {
	for Toggle in [_ToggleWpmWidget, _ToggleWpmTrayReadout, _ToggleWpmTrayReadoutColors]
		_KLRT_Answer(Toggle, Home)
}

_KLRT_Answer(Toggle, Home) {
	Asked := 0
	Change() => (Asked += 1, 1)
	Click() => AssertEqual(true, Toggle.Call(Change, Home.Rebuild) == true, Toggle.Name . " says that the change is in")
	WidgetHome_KeepsCritical(Click)
	AssertEqual(2, Asked, Toggle.Name)
}
Test("Metrics rows: a change made from a protected thread is told to its caller (metrics-row-turns)",
	WidgetHome_Run.Bind(_KLRT_Answers))

_KLRT_Colors(Home) {
	WidgetHome_KeepsCritical(() => AssertEqual(true, _ToggleWpmWidgetColors(Home.Writer, Home.Notify, Home.Rebuild) == true))
	AssertEqual("0 0", Home.Criticals[1] . " " . Home.Criticals[2], "the menu is drawn again while keys still get through")
}
Test("Metrics rows: a change of colors draws the menu outside Critical (metrics-row-turns)", WidgetHome_Run.Bind(_KLRT_Colors))

_KLRT_NoWindow(Home) {
	Order := ""
	; A surface that is no window: the number it holds names nothing Windows knows
	WPMWidget._gui := {Hwnd: 0x7FFFFFF0, Destroy: (This) => Order .= "destroy "}
	AssertEqual(true, _ToggleWpmWidgetGraph(Home.Writer, Home.Notify, () => 0, () => 0, Home.Rebuild, Home.Keep) == true)
	AssertEqual("destroy 0", Order . _METWpmRetiredSurfaces.pending.Length)
}
Test("Metrics rows: a surface that is no window is still destroyed (metrics-row-turns)", WidgetHome_Run.Bind(_KLRT_NoWindow))
