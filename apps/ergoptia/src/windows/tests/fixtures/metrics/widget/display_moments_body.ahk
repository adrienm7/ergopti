; tests/fixtures/metrics/widget/display_moments_body.ahk

; ==============================================================================
; MODULE: Widget Display Moments Child
; DESCRIPTION:
; The live speed at the edges of its clock, the last moment of a source's color, and
; a surface that cannot even be built.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include widget_display_doubles.ahk

; The speed of keys typed at these ticks, read at Now.
Speed(Ticks, Now) {
	WPMWidget._ring := []
	for Tick in Ticks
		WPMWidget._ring.Push(Map("t", Tick, "hs", 0, "ai", 0, "ac", 0))
	return WPMWidget_Calc(Now)["wpm"]
}

Case_SpeedAtTheEdges() {
	Same(0, Speed([0, 0], 3001), "keys of the first tick are over after three seconds")
	Same(8, Speed([0, 0], 3000))
	Same(26, Speed([10000, 10100, 10200, 10300, 10400, 10500], 12717), "26.4998 words a minute")
}

; The color of a source seen Ago milliseconds before the tick reads it. The clock may
; move on between its two reads, which makes the source younger: then it is read again.
ColorAfter(Source, Ago) {
	Text := ""
	loop 20 {
		Reset(), Calls()
		WPMWidget.DefineProp("_last_" . Source . "_tick", {Get: (*) => A_TickCount - Ago})
		try WPMWidget_Tick()
		finally WPMWidget.DefineProp("_last_" . Source . "_tick", {Value: 0})
		RegExMatch(Calls(), "BackColor := (\w+)", &Found), Text := Found[1]
	} until Text == "manual"
	return Text
}

Case_ColorIsOverAtItsLimit() {
	for Source, Color in Map("hs", "accent", "ai", "ai", "ac", "accent") {
		Same("manual", ColorAfter(Source, 100), Source . " held for 100 ms")
		Same(Color, ColorAfter(Source, 50), Source)
	}
}

Case_LastSource() {
	for Name in ["hs", "ai", "ac"] {
		Reset()
		WPMWidgetConst.COLOR_HOLD_MS := 60000
		WPMWidget_Push(Name == "hs", Name == "ai", Name == "ac")
		Held := WPMWidget_ActiveSources(), Text := ""
		for Other in ["hs", "ai", "ac"]
			Text .= Held["has_" . Other] ? Other : ""
		Same(Name, Text, "the source of the last key alone is held")
	}
}

Case_NothingBuilt() {
	for Graph, Name in ["build pill", "build graph"] {
		WPMWidget.show_graph := Graph == 2, Child.answers[Name] := Refuse, Logs()
		Same(false, _WPMWidget_RebuildSurface())
		Same("error WPMWidget Surface reconstruction failed; a later display tick will retry: it broke.", Logs())
	}
}

Child_RunCases(Reset, Case_SpeedAtTheEdges, Case_ColorIsOverAtItsLimit, Case_LastSource, Case_NothingBuilt)
