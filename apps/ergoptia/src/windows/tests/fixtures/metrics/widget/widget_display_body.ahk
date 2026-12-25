; tests/fixtures/metrics/widget/widget_display_body.ahk

; ==============================================================================
; MODULE: Widget Display Child
; DESCRIPTION:
; The samples of the live speed, its colours, and the widget's show and hide.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include widget_display_doubles.ahk





; ==========================
; ==========================
; ======= 1/ Samples =======
; ==========================
; ==========================

; The sample at Slot: "tick hotstring ai autocorrection".
Sample(Slot) {
	Entry := WPMWidget._ring[Slot]
	return Entry["t"] . " " . Entry["hs"] . " " . Entry["ai"] . " " . Entry["ac"]
}

; The clocks of the last sources: "hotstring ai autocorrection".
SourceTicks() {
	return WPMWidget._last_hs_tick . " " . WPMWidget._last_ai_tick . " " . WPMWidget._last_ac_tick
}

Case_Push() {
	WPMWidget._lone_modifier := 9
	WPMWidget_Push(, , , , , 10)
	Same("1 1 10 0 0 0", WPMWidget._ring.Length . " " . WPMWidget._ring_head . " " . Sample(1))
	Same("10 10 0 0 0 0", WPMWidget._last_tick . " " . WPMWidget._last_input_ms . " " . WPMWidget._lone_modifier . " " . SourceTicks())
	Same("", Logs(), "a typed key logs nothing")
	WPMWidget_Push(true, false, false, "magic", "section", 20)
	Same("20 1 0 0 20 0 0 magic section", Sample(2) . " " . SourceTicks() . " " . WPMWidget._last_hs_category . " "
		. WPMWidget._last_hs_section)
	Same("1 0 0", WPMWidget._last_hs . " " . WPMWidget._last_ai . " " . WPMWidget._last_ac)
	Same("debug WPMWidget Push hs: category='<magic>' section='section' stored='<magic>'", Logs())
	WPMWidget_Push(false, true, false, , , 30)
	Same("3 0 30 0 1 0 20 30 0", WPMWidget._ring.Length . " " . WPMWidget._ring_head . " " . Sample(3) . " " . SourceTicks())
	WPMWidget_Push(false, false, true, , , 40)
	Same("3 1 40 0 0 1 20 30 40", WPMWidget._ring.Length . " " . WPMWidget._ring_head . " " . Sample(1) . " " . SourceTicks(),
		"a full ring gives up its oldest sample")
	Same("0 0 1", WPMWidget._last_hs . " " . WPMWidget._last_ai . " " . WPMWidget._last_ac)
	Child.answers["debug"] := false
	KeepsCritical(() => WPMWidget_Push(true, , , , , 50))
	Same("magickey  50", WPMWidget._last_hs_category . " " . WPMWidget._last_hs_section . " " . WPMWidget._last_hs_tick)
	Same("", Logs())
	WPMWidget_Push(true, , , "rolls", "x", 60)
	Same("60 0 0 0 50", Sample(1) . " " . WPMWidget._last_hs_tick, "a roll is typing")
	Before := A_TickCount
	WPMWidget_Push()
	Same(true, WPMWidget._last_tick >= Before && WPMWidget._last_tick <= A_TickCount)
}

Case_PushRefused() {
	Suspended(() => WPMWidget_Push(, , , , , 10))
	WPMWidget.visible := false
	WPMWidget_Push(, , , , , 10)
	Same(0, WPMWidget._ring.Length)
	Same(false, _WPMWidget_Collecting() ? true : false)
	WPMTrayReadout.running := true
	Same(true, _WPMWidget_Collecting() ? true : false)
	WPMWidget_Push(, , , , , 10)
	Same(1, WPMWidget._ring.Length, "the tray readout alone needs the samples")
	Same("1 0", _WPMWidget_NeutralCategory("rolls") . " " . _WPMWidget_NeutralCategory("magickey"))
}

Case_Retract() {
	WPMWidget_Push(, , , , , 10)
	KeepsCritical(() => WPMWidget_Retract(2, 99))
	Same("retract 1 1 3 2 99, retract 1 1 3 2 99", Calls())
	for Count in [0, -1, "2", ""]
		WPMWidget_Retract(Count, 99)
	Suspended(() => WPMWidget_Retract(2, 99))
	Same("", Calls())
	Before := A_TickCount
	WPMWidget_Retract(1)
	Now := Integer(StrSplit(Calls(), " ")[6])
	Same(true, Now >= Before && Now <= A_TickCount)
}

Case_Sources() {
	for Row in [[1000, 901, true], [1000, 900, false], [50, 50, true], [50, 51, false], [50, 0, false], [50, 1, true], [50, -1, false],
		[50, "40", false], [50, "", false]]
		Same(Row[3], _WPMWidget_SourceHeld(Row[1], Row[2]) ? true : false, "source " . A_Index)
	WPMWidgetConst.COLOR_HOLD_MS := 60000
	for Name in ["hs", "ai", "ac"] {
		WPMWidget._last_%Name%_tick := A_TickCount
		Sources := 0
		KeepsCritical(() => Sources := WPMWidget_ActiveSources())
		for Other in ["hs", "ai", "ac"]
			Same(Other == Name, Sources["has_" . Other] ? true : false, Name . " " . Other)
		WPMWidget._last_%Name%_tick := 0
	}
}

; The speed of samples at these ticks, read at Now: "speed hotstring ai autocorrection".
Speed(Ticks, Now, Flag := "") {
	WPMWidget._ring := []
	for Tick in Ticks
		WPMWidget._ring.Push(Map("t", Tick, "hs", Flag == "hs", "ai", Flag == "ai", "ac", Flag == "ac"))
	Result := 0
	KeepsCritical(() => Result := WPMWidget_Calc(Now))
	return Result["wpm"] . " " . Result["has_hs"] . " " . Result["has_ai"] . " " . Result["has_ac"]
}

Case_Calc() {
	Same("0 0 0 0", Speed([], 5000))
	Same("0 0 0 0", Speed([5000], 5000), "one key is no speed")
	; Four keys over two seconds, read at the last one: 0.8 word in 2 s
	Same("24 0 0 0", Speed([3000, 3500, 4000, 5000], 5000))
	Same("12 0 0 0", Speed([5000, 4000, 3500, 3000], 7000), "it falls while nothing is typed")
	Same("48 0 0 0", Speed([4900, 4950, 4960, 5000], 5000), "a second at least")
	Same("48 0 0 0", Speed([4000, 4950, 4960, 5000], 5000))
	Same("2 0 0 0", Speed([1000, 14000], 16000), "a sample of the whole window counts")
	Same("0 0 0 0", Speed([999, 14000], 16000), "one older does not")
	Same("6 0 0 0", Speed([1000, 2000], 5000), "three seconds after the last key")
	Same("0 0 0 0", Speed([1000, 2000], 5001), "then nothing")
	Same("0 0 0 0", Speed([5000, 5001], 5000), "a key of the future waits")
	Same("0 0 0 0", Speed([100, -1], 200))
	Same("24 0 0 0", Speed([0, 100], 200), "the first tick of the computer is one")
	Same("0 0 0 0", Speed([5000, "4900", 4900.0], 5000))
	for Flag, Text in Map("hs", "1 0 0", "ai", "0 1 0", "ac", "0 0 1")
		Same("0 " . Text . "|24 " . Text, Speed([5000], 5000, Flag) . "|" . Speed([5000, 4500], 5000, Flag))
	Same("0 0 0 0", Speed([1], 20000, "hs"), "an old source is over")
	WPMWidget._ring := [Map("t", 5000, "hs", 0, "ai", 0, "ac", 0), Map("t", 5000, "hs", 1, "ai", 0, "ac", 0, "retracted", true)]
	Same("0 0", WPMWidget_Calc(5000)["wpm"] . " " . WPMWidget_Calc(5000)["has_hs"], "what was taken back is not read")
	WPMWidget._ring := [Map("t", A_TickCount, "hs", 0, "ai", 0, "ac", 0), Map("t", A_TickCount, "hs", 0, "ai", 0, "ac", 0)]
	Same(24, WPMWidget_Calc()["wpm"])
}





; ==========================
; ==========================
; ======= 2/ Colours =======
; ==========================
; ==========================

Case_CategoryColour() {
	Files := Map("a", "#AA0001", "b", "AA0002", "c", "red", "d", "", "magickey", "#BB0001", "rolls", "blue", "personal", "")
	Child.answers["toml"] := (Name) => Files[Name]
	Same("AA0001", WPMWidget_CategoryBgColor("a", "F", "magickeyJ"))
	Same("toml a", Calls())
	Same("debug WPMWidget CategoryBgColor '<a>' → 'AA0001'", Logs())
	Same("AA0002", WPMWidget_CategoryBgColor("b", "F"))
	Logs()
	Same("F", WPMWidget_CategoryBgColor("c", "F"))
	Same("debug WPMWidget CategoryBgColor '<c>' → 'red', debug WPMWidget CategoryBgColor '<c>' → fallback 'F'", Logs())
	Calls()
	Same("BB0001", WPMWidget_CategoryBgColor("d", "F", "MagicKeyJ"))
	Same("toml d, toml magickey", Calls())
	Same("debug WPMWidget CategoryBgColor '<d>' via section 'magickey' → 'BB0001'", Logs())
	Same("F", WPMWidget_CategoryBgColor("d", "F", "rollsX"), "a colour that is none falls back")
	Same("F", WPMWidget_CategoryBgColor("d", "F", "personalX"))
	Calls()
	Same("F", WPMWidget_CategoryBgColor("d", "F", "other"))
	Same("toml d", Calls())
	Logs()
	Files.Delete("a")
	Same("F", WPMWidget_CategoryBgColor("a", "F"))
	Same(1, InStr(Child.logs[1], "error WPMWidget CategoryBgColor failed for '<a>': "))
	for Section, Name in Map("magickey", "magickey", "ROLLSqu", "rolls", "roll", "", "distancesreductionQU", "distancesreduction", "xmagickey", "", "", "")
		Same(Name, _WPMWidget_SectionBaseCategory(Section), Section)
}

Case_Resolve() {
	Child.answers["toml"] := (Name) => Name == "autocorrection" ? "CC0001" : Name == "magickey" ? "CC0002" : ""
	Same("idle", WPMWidget_ResolveBgColor(true, 1, 1, 1, true))
	Same("ai", WPMWidget_ResolveBgColor(false, 1, 1, 1, true))
	Same("", Calls() . Logs())
	Same("CC0002", WPMWidget_ResolveBgColor(false, 1, 0, 1, true))
	Same("debug WPMWidget ResolveBgColor: has_hs cat='magickey'", StrSplit(Logs(), ", ")[1])
	Same("CC0001", WPMWidget_ResolveBgColor(false, 0, 0, 1, true))
	Logs()
	Same("manual", WPMWidget_ResolveBgColor(false, 0, 0, 0, true))
	Same("manual", WPMWidget_ResolveBgColor(false, 1, 1, 1, false))
	Same("debug WPMWidget ResolveBgColor: no color — use_colors=1 has_hs=0 has_ai=0 has_ac=0, "
		. "debug WPMWidget ResolveBgColor: no color — use_colors=0 has_hs=1 has_ai=1 has_ac=1", Logs())
	WPMWidget._last_hs_category := "none", WPMWidget._last_hs_section := "magickeyJ"
	Same("CC0002", WPMWidget_ResolveBgColor(false, 1, 0, 0, true), "the section names the group")
	WPMWidget._last_hs_section := ""
	Same("accent", WPMWidget_ResolveBgColor(false, 1, 0, 0, true))
	Child.answers["toml"] := ""
	Same("accent", WPMWidget_ResolveBgColor(false, 0, 0, 1, true))
	Same("ai manual", WPMWidget_ResolveGraphColor(0, 1, 0, true) . " " . WPMWidget_ResolveGraphColor(0, 0, 0, true))
}





; ================================
; ================================
; ======= 3/ Show and hide =======
; ================================
; ================================

Case_Place() {
	WPMWidget_DefaultPos(&X, &Y)
	Same("140 234", X . " " . Y, "a chosen size keeps the corner of the default")
	WPMWidget.scale := 2.0
	WPMWidget_ShowPos(&X, &Y)
	Same("300 400", X . " " . Y)
	WPMWidget.show_graph := true
	WPMWidget_ShowPos(&X, &Y)
	Same("28 392", X . " " . Y, "the graph grows to the left of the pill")
	Pill := Surface("pill")
	_WPMWidget_ApplySurfaceGeometry(false)
	Same("", Calls())
	_WPMWidget_ApplySurfaceGeometry(Pill)
	WPMWidget.show_graph := false
	_WPMWidget_ApplySurfaceGeometry(Pill)
	Same("pill.Show Hide x28 y392 w432 h144, pill.Show Hide x300 y400 w160 h136", Calls())
	WPMWidget.pos_x := -1, WPMWidget.pos_y := -1, WPMWidget.scale := 1.0
	_WPMWidget_ApplySurfaceGeometry(Pill)
	Same("pill.Show Hide x140 y234 w80 h68 140 234", Calls() . " " . WPMWidget.pos_x . " " . WPMWidget.pos_y)
	Same("", _WPMWidget_WarmDrawTransparent(1, 2, 3))
}

Case_Prewarm() {
	WPMWidget_PrewarmGraph()
	WPMWidget.show_graph := true, WPMWidget.visible := false
	WPMWidget_PrewarmGraph()
	WPMWidget.visible := true
	Suspended(WPMWidget_PrewarmGraph)
	Same("", Calls())
	Child.answers["scale"] := 2.0
	WPMWidget_PrewarmGraph()
	Same("build graph, graph.Show Hide x28 y392 w432 h144, gdip, upload 22 _WPMWidget_WarmDrawTransparent, gr-hide 22", Calls())
	Same("done WPMWidget Graph window pre-warmed (transparent surface), off the typing path.", Logs())
	Child.answers["scale"] := 3.0, Child.answers["upload"] := false
	WPMWidget_PrewarmGraph()
	Same("graph.Show Hide x28 y392 w432 h144, gdip, upload 22 _WPMWidget_WarmDrawTransparent, gr-hide 22", Calls())
	Same("error WPMWidget Graph pre-warm failed: the native bitmap upload was refused", Logs())
	WPMWidget._graph_gui := false, Child.answers["graph"] := false
	WPMWidget_PrewarmGraph()
	Same("build graph ", Calls() . " " . Logs())
}

Case_Keys() {
	Child.answers["role"] := "ends", Child.answers["altgr"] := 0x138
	WPMWidget_ObserveKey(0x1E, true, 7)
	Same("role burst 30, altgr, key ends 30 1 7", Calls())
	WPMWidget_ObserveKey(0x138, false, 7)
	Same("role burst 312, altgr, key level 312 0 7", Calls(), "the layout's own AltGr is a level key")
	Child.answers["altgr"] := (*) => Refuse()
	WPMWidget_ObserveKey(0x138, false, 7)
	Same("role burst 312, altgr, key ends 312 0 7", Calls())
	WPMWidget.visible := false
	WPMWidget_ObserveKey(0x1E, true, 7)
	Same("", Calls())
	WPMWidget_ObserveKeyUp(0x1D, 8)
	Same("key-up 29 8", Calls())
	Before := A_TickCount
	WPMWidget_ObserveKeyUp(0x1D)
	Same(true, Integer(StrSplit(Calls(), " ")[3]) >= Before)
}

Case_ResetRolling() {
	Names := ["_last_input_ms", "_last_break_ms", "_lone_modifier", "_last_foreground", "_last_hs_tick", "_last_ai_tick", "_last_ac_tick",
		"_last_wpm", "_ring_head"]
	for Name in Names
		WPMWidget.%Name% := 9
	WPMWidget._ring := [1], WPMWidget._graph_hist := [1]
	KeepsCritical(_WPMWidget_ResetRolling)
	for Name in Names
		Same(0, WPMWidget.%Name%, Name)
	Same("0 0", WPMWidget._ring.Length . " " . WPMWidget._graph_hist.Length)
}

Case_Show() {
	WPMWidget.visible := false, WPMWidget._last_wpm := 9
	Timers := "timer WPMWidget_Tick 200, timer WPMWidget_MouseWatch 50"
	Same(false, WPMWidget_Show(4))
	Same("0 5 ", WPMWidget.visible . " " . WPMWidget._visibility_revision . " " . Calls() . Logs(), "an older request shows nothing")
	KeepsCritical(() => WPMWidget_Show(WPMWidget._visibility_revision))
	Same("build pill, pill.Show Hide x300 y400 w80 h68, " . Timers . ", pill.Show Hide x300 y400 w80 h68, " . Timers, Calls())
	Same("1 7 0 3 4", WPMWidget.visible . " " . WPMWidget._visibility_revision . " " . WPMWidget._last_wpm . " "
		. WPMWidget._last_mouse_x . " " . WPMWidget._last_mouse_y)
	Shown := "start WPMWidget Showing widget (graph=0, pos_x=300, pos_y=400)…, success WPMWidget Widget shown at (300, 400) mode=compact."
	Same(Shown . ", " . Shown, Logs())
	; Another size rebuilds what was built at the former one
	WPMWidget._graph_gui := Surface("old graph"), Child.answers["scale"] := 2.0, WPMWidget.show_graph := true
	WPMWidget_Show()
	Same("pill.Destroy, old graph.Destroy, build graph, graph.Show Hide x28 y392 w432 h144, " . Timers, Calls())
	Same("2 0 0", Integer(WPMWidget.scale) . " " . WPMWidget._gui . " " . WPMWidget._lbl_wpm)
	Same("mode=graph.", SubStr(Logs(), -11))
}

Case_ShowSuperseded() {
	WPMWidget.visible := false
	Late := Surface("late")
	Child.answers["build pill"] := (*) => WPMWidget._visibility_revision += 1
	Same(false, WPMWidget_Show())
	Same("0 build pill", WPMWidget.visible . " " . Calls(), "a hide during the build wins")
	WPMWidget._gui := Late
	for Undo in [(*) => WPMWidget._visibility_revision += 1, (*) => WPMWidget.visible := false] {
		Child.answers["late.Show"] := Undo
		Same(false, WPMWidget_Show())
		Same("late.Show Hide x300 y400 w80 h68", Calls(), "and one during the placing arms no timer")
	}
}

Case_Hide() {
	WPMWidget._gui := Surface("pill"), WPMWidget._graph_gui := Surface("graph")
	Off := "timer WPMWidget_Tick 0, timer WPMWidget_MouseWatch 0, "
	Same(6, WPMWidget_StandDown())
	Same(Off . "pill.Hide, graph.Hide, end-edit", Calls())
	Same("1 done WPMWidget Widget stood down while metrics are off.", WPMWidget.visible . " " . Logs())
	WPMWidget_BootShow()
	Same(true, InStr(Calls(), "timer WPMWidget_Tick 200") > 0)
	Logs()
	KeepsCritical(WPMWidget_Hide)
	Same("0 9 done WPMWidget Widget hidden., done WPMWidget Widget hidden.", WPMWidget.visible . " " . WPMWidget._visibility_revision
		. " " . Logs())
	Calls()
	WPMWidget_BootShow()
	Same("debug WPMWidget Boot Show skipped: the widget was disabled before it ran.", Logs())
	Same("", Calls())
	; A show that lands while the pill hides keeps the graph
	Child.answers["pill.Hide"] := (*) => WPMWidget._visibility_revision += 1
	Same(10, WPMWidget_Hide())
	Same(Off . "pill.Hide, end-edit", Calls())
	WPMWidget._gui.Fails := "Hide", WPMWidget._graph_gui.Fails := "Hide", Child.answers["end-edit"] := Refuse
	WPMWidget_Hide()
	Same("done WPMWidget Widget hidden.", SubStr(Logs(), -29), "a window that went is no failure")
	WPMWidget._gui := false, WPMWidget._graph_gui := false
	Calls()
	WPMWidget_Hide()
	Same(Off . "end-edit", Calls())
}

Child_RunCases(Reset, Case_Push, Case_PushRefused, Case_Retract, Case_Sources, Case_Calc, Case_CategoryColour, Case_Resolve, Case_Place,
	Case_Prewarm, Case_Keys, Case_ResetRolling, Case_Show, Case_ShowSuperseded, Case_Hide)
