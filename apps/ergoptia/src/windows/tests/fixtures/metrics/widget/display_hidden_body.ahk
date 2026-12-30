; tests/fixtures/metrics/widget/display_hidden_body.ahk

; ==============================================================================
; MODULE: Widget Hidden Meanwhile Child
; DESCRIPTION:
; A tick is a thread the user can interrupt: the widget hidden in the middle of one
; stays hidden, since hiding it stopped the timers that would take it down later.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include widget_display_doubles.ahk

; Runs one tick in which Step is interrupted by what By does, and answers its calls.
Interrupted(Step, By) {
	Reset(), Calls()
	WPMWidget._gui := Surface("pill", 11), WPMWidget._graph_gui := Surface("graph", 22)
	WPMWidget.show_graph := Step == "render", WPMWidgetConst.COLOR_HOLD_MS := 60000, WPMWidget._last_hs_tick := A_TickCount
	Child.answers := Map(Step, (*) => (Child.answers.Delete(Step), By.Call(), 1))
	WPMWidget_Tick()
	return Calls()
}

; Whether the last thing asked of the window was to hide.
EndsHidden(Text, Name) => InStr(Text, Name . ".Hide", , -1) > Max(InStr(Text, Name . ".Show", , -1), InStr(Text, "reveal", , -1))

Case_HiddenWhilePainted() {
	for By in [WPMWidget_Hide, WPMWidget_StandDown]
		for Step, Name in Map("toml", "pill", "render", "graph") {
			Text := Interrupted(Step, By)
			Same(true, InStr(Text, Name . ".Hide") > 0 && EndsHidden(Text, Name), By.Name . " during " . Step . ": " . Text)
		}
	Text := Interrupted("alpha", () => 0)
	Same(0, InStr(Text, "Hide"), "nobody hid it: it stays")
}

; Asked before anything is painted, there is nothing to take back. Metrics switched off
; keep the user's choice: the widget is still wanted then, and must not flash.
Case_HiddenBeforePainting() {
	for By in [WPMWidget_Hide, WPMWidget_StandDown, () => Suspend(true)] {
		try Text := Interrupted("should", By)
		finally Suspend(false)
		Same(0, InStr(Text, "pill.Show"), Text)
	}
}

; A resize that could not build the new surface leaves none: the tick that was under way
; builds one and paints it, instead of failing on the one it had read.
Case_LostBeforePainting() {
	Reset(), Calls(), Logs()
	WPMWidget._gui := Surface("pill", 11)
	Reads := 0
	Revision(*) {
		Reads += 1
		if Reads == 2
			WPMWidget._gui := false
		return 5
	}
	WPMWidget.DefineProp("_visibility_revision", {Get: Revision})
	try WPMWidget_Tick()
	finally WPMWidget.DefineProp("_visibility_revision", {Value: 5})
	Text := Calls()
	Same(true, Reads >= 2, "the surface is lost after it was read")
	Same(true, InStr(Text, "build pill") > 0 && InStr(Text, "alpha 220 pill") > InStr(Text, "build pill"), Text)
	Text := Logs()
	Same(0, InStr(Text, "error "), Text)
}

Child_RunCases(Reset, Case_HiddenWhilePainted, Case_HiddenBeforePainting, Case_LostBeforePainting)
