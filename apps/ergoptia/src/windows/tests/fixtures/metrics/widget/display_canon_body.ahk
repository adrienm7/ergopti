; tests/fixtures/metrics/widget/display_canon_body.ahk

; ==============================================================================
; MODULE: Widget Display Canon Child
; DESCRIPTION:
; What the display holds before the shared canon is read, what it says of a color it
; does not find, and the surfaces it keeps or misses.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include widget_display_doubles.ahk

; The texts of the constants as the process starts, by name, before any case.
global TextsAtStart := Map(), SectionAtStart := WPMWidget._last_hs_section
for Name in WPMWidgetConst.OwnProps()
	if WPMWidgetConst.%Name% is String && SubStr(Name, 1, 4) != "CFG_"
		TextsAtStart[Name] := WPMWidgetConst.%Name%

; A color or a storage key that was never read must be missing, not look like one.
Case_NothingBeforeTheCanon() {
	Same(true, TextsAtStart.Has("GRAPH_BG") && TextsAtStart.Has("STORE_PAIR"))
	for Name, Text in TextsAtStart
		Same("", Text, Name)
	Same("", SectionAtStart, "no hotstring fired yet")
}

Case_ColorNotFound() {
	Child.answers["toml"] := ""
	Same("abcdef", WPMWidget_CategoryBgColor("mine", "abcdef"))
	Same("debug WPMWidget CategoryBgColor '<mine>' → fallback 'abcdef'", Logs(), "an absent color is not said to be one")
	Same("toml mine", Calls())
	Section := MenuRowOrderList("hotstring_config_categories")[1]
	Same("abcdef", WPMWidget_CategoryBgColor("mine", "abcdef", Section . "J"))
	Same("toml mine, toml " . Section, Calls())
	Same("debug WPMWidget CategoryBgColor '<mine>' → fallback 'abcdef'", Logs(), "nor is the one of its section")
}

Case_GraphKept() {
	WPMWidget.show_graph := true, WPMWidget._graph_gui := Surface("kept", 22)
	WPMWidget_Show()
	Same("kept", WPMWidget._graph_gui.Name, "the graph that is there is shown again")
	Same(0, InStr(Calls(), "build"))
}

; The surface failed while it was edited, and could not be built again.
Case_EditedWithoutSurface() {
	WPMWidget.editing := true, WPMWidget._gui := Surface("pill", 11)
	WPMWidget._gui.Fails := "Show", Child.answers["pill"] := false
	WPMWidget_Tick()
	Same(false, WPMWidget._gui)
	Same(0, InStr(Calls(), "bar"), "no bar over nothing")
}

Child_RunCases(Reset, Case_NothingBeforeTheCanon, Case_ColorNotFound, Case_GraphKept, Case_EditedWithoutSurface)
