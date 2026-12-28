; tests/fixtures/metrics/widget/display_steps_body.ahk

; ==============================================================================
; MODULE: Widget Display Steps Child
; DESCRIPTION:
; What the display does when something changes in the middle of one of its steps: a
; pause, another thread that shows the widget, a surface that fails while it is edited.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include widget_display_doubles.ahk

; How each reading of a field is made while Body runs.
ReadsOf(Name, Body) {
	Before := WPMWidget.%Name%, Seen := ""
	Read(*) {
		Seen .= (Seen == "" ? "" : " ") . (A_IsCritical ? "alone" : "shared")
		return Before
	}
	WPMWidget.DefineProp(Name, {Get: Read, Set: (This, Value) => Before := Value})
	try Body.Call()
	finally WPMWidget.DefineProp(Name, {Value: Before})
	return Seen
}

; The pause comes after the first look and before the key is counted.
Case_PausedKey() {
	WPMWidgetConst.NEUTRAL := {Has: (*) => (Suspend(true), false)}
	try WPMWidget_Push(true, false, false, "magickey")
	finally Suspend(false)
	Same("0 0", WPMWidget._ring.Length . " " . WPMWidget._last_hs_tick, "a key that a pause caught is not counted")
	WPMWidgetConst.NEUTRAL := Map()
	WPMWidget_Push(true, false, false, "magickey")
	Same(1, WPMWidget._ring.Length)
}

Case_ShownAlone() {
	WPMWidget._gui := Surface("pill", 11)
	Reads := ReadsOf("_visibility_revision", () => WPMWidget_Show())
	Same("alone", SubStr(Reads, -5), "the last look at the owner and the timers are one step")
	Same(0, InStr(SubStr(Reads, InStr(Reads, "alone")), "shared"), Reads)
}

; Another thread shows the widget again while this one takes it down.
Case_ShownMeanwhile() {
	WPMWidget._gui := Surface("pill", 11), WPMWidget._graph_gui := Surface("graph", 22)
	Child.answers["timer"] := (*) => WPMWidget._visibility_revision += 1
	WPMWidget_Hide()
	Same(0, InStr(Calls(), "Hide"), "what the new owner shows stays")
	Child.answers.Delete("timer")
	WPMWidget_Hide()
	Text := Calls()
	Same(true, InStr(Text, "pill.Hide") && InStr(Text, "graph.Hide") ? true : false)
}

Case_History() {
	WPMWidget._graph_hist := [1, 2, 3]
	WPMWidget_Tick()
	Same("2 3 0", WPMWidget._graph_hist[1] . " " . WPMWidget._graph_hist[2] . " " . WPMWidget._graph_hist[3], "the oldest speed leaves first")
}

; A surface that cannot be drawn in the tick that built it is not kept for the next one.
Case_NewSurfaceBroken() {
	Child.answers["redraw"] := Refuse
	WPMWidget_Tick()
	Text := Calls()
	StrReplace(Text, "build pill", , , &Built)
	Same("2 1", Built . " " . (InStr(Text, "pill.Destroy") > 0), Text)
}

; What the display draws for one source seen at Tick, however long a colour is held.
Drawn(Field, Tick) {
	Reset()
	WPMWidgetConst.COLOR_HOLD_MS := 1 << 60
	WPMWidget.%Field% := Tick
	WPMWidget_Tick()
	return Calls()
}

Case_HeldSource() {
	for Field in ["_last_hs_tick", "_last_ai_tick", "_last_ac_tick"] {
		Plain := Drawn(Field, 0)
		Same(false, Drawn(Field, 1) == Plain, Field . " colours the display")
		Same(Plain, Drawn(Field, A_TickCount + 1000000), Field . " of a key that is not there yet does not")
		Same(0, InStr(Plain, "ai"), "no source, no colour of its own")
	}
}

; The bar of an edit follows the surface that is on the screen.
Case_EditedSurface() {
	WPMWidget.editing := true
	WPMWidget_Tick()
	Text := Calls()
	Same(true, InStr(Text, "bar pill") > 0, "a surface built in this very tick")
	WPMWidget._gui.Fails := "Show", WPMWidget._lbl_wpm.Fails := "SetFont"
	Child.answers["pill"] := Surface("second", 12)
	WPMWidget_Tick()
	Text := Calls()
	Same(true, InStr(Text, "bar second") > 0, "a surface built again after a failure: " . Text)
	Same(0, InStr(Text, "bar pill"))
}

Case_TooltipBroken() {
	Answers := Child.answers
	Child.answers := 0
	try Up := _WPMWidget_TooltipUp()
	finally Child.answers := Answers
	Same(false, Up, "a preview that cannot be asked is not shown")
}

Child_RunCases(Reset, Case_PausedKey, Case_ShownAlone, Case_ShownMeanwhile, Case_History, Case_HeldSource, Case_NewSurfaceBroken,
	Case_EditedSurface, Case_TooltipBroken)
