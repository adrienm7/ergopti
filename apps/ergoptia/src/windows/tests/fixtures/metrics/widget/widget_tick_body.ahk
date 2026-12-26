; tests/fixtures/metrics/widget/widget_tick_body.ahk

; ==============================================================================
; MODULE: Widget Tick Child
; DESCRIPTION:
; The surfaces the widget builds and discards, what each tick paints, and what a
; move of the pointer hides.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include widget_display_doubles.ahk





; ===========================
; ===========================
; ======= 1/ Surfaces =======
; ===========================
; ===========================

Case_Discard() {
	Pill := Surface("pill"), Graph := Surface("graph"), Other := Surface("other")
	WPMWidget._gui := Pill, WPMWidget._graph_gui := Graph
	WPMWidget._lbl_wpm := 1, WPMWidget._lbl_unit := 1, WPMWidget._lbl_strip := 1
	_WPMWidget_DiscardSurface(Other, false), _WPMWidget_DiscardSurface(Other, true)
	Same("other.Destroy, other.Destroy", Calls())
	Same(true, WPMWidget._gui == Pill && WPMWidget._graph_gui == Graph && WPMWidget._lbl_wpm == 1, "a newer surface keeps its place")
	KeepsCritical(() => _WPMWidget_DiscardSurface(Graph, true))
	Same("0 1", WPMWidget._graph_gui . " " . WPMWidget._lbl_wpm)
	Pill.Fails := "Destroy"
	_WPMWidget_DiscardSurface(Pill, false)
	Same("0 0 0 0", WPMWidget._gui . " " . WPMWidget._lbl_wpm . " " . WPMWidget._lbl_unit . " " . WPMWidget._lbl_strip)
	Calls()
	_WPMWidget_DiscardSurface(0, false)
	Same("", Calls())
}

Case_Rebuild() {
	WPMWidget.visible := false
	Same(false, _WPMWidget_RebuildSurface())
	WPMWidget.visible := true
	Same(false, Suspended(_WPMWidget_RebuildSurface))
	Same("", Calls())
	Same(true, _WPMWidget_RebuildSurface())
	Same(true, _WPMWidget_RebuildSurface())
	Same("build pill, pill.Show Hide x300 y400 w80 h68", Calls(), "a surface that is there stays")
	WPMWidget.show_graph := true
	Same(true, _WPMWidget_RebuildSurface())
	Same("build graph, graph.Show Hide x164 y396 w216 h72", Calls())
	; What changes during the build, or during the placing, makes the surface useless
	Undoes := [() => WPMWidget._graph_gui := false, () => WPMWidget.show_graph := false, () => WPMWidget.visible := false, () => Suspend(true)]
	for Step in ["built", "graph.Show"]
		for Undo in Undoes {
			WPMWidget._graph_gui := false, WPMWidget.show_graph := true, WPMWidget.visible := true
			Child.answers["built"] := 1, Child.answers["graph.Show"] := 1
			Child.answers[Step] := UndoWith.Bind(Undo)
			try Answer := _WPMWidget_RebuildSurface()
			finally Suspend(false)
			Case_ := Step . " " . A_Index
			Same(false, Answer, Case_)
			Taken := Calls()
			Same("graph.Destroy", SubStr(Taken, -13), Case_)
			Same(Step == "graph.Show", InStr(Taken, "graph.Show") > 0 ? true : false, Case_)
			Same(false, WPMWidget._graph_gui, Case_)
		}
	Child.answers["built"] := 1
	WPMWidget.show_graph := true, WPMWidget.visible := true
	Child.answers["graph.Show"] := Refuse
	Same(false, _WPMWidget_RebuildSurface())
	Same("0 error WPMWidget Surface reconstruction failed; a later display tick will retry: it broke.", WPMWidget._graph_gui . " " . Logs())
	Child.answers["graph.Show"] := 1, Child.answers["graph"] := false
	Same(false, _WPMWidget_RebuildSurface())
	Same("", Logs())
}

UndoWith(Undo, *) => Undo.Call()

Same_Tick(Expected, Message := "") {
	WPMWidget_Tick()
	Same(Expected, Calls(), Message)
}





; =======================
; =======================
; ======= 2/ Tick =======
; =======================
; =======================

Case_TickHidden() {
	Pill := WPMWidget._gui := Surface("pill"), WPMWidget._graph_gui := Surface("graph")
	WPMWidget.visible := false
	Same_Tick("")
	WPMWidget.visible := true
	Suspended(WPMWidget_Tick)
	WPMWidget.show_graph := true
	Suspended(WPMWidget_Tick)
	Same("pill.Hide, graph.Hide 0", Calls() . " " . WPMWidget._graph_hist.Length, "a paused driver shows nothing")
	Same(true, WPMWidget.visible, "and shows again after it")
	Child.answers["should"] := false, WPMWidget._last_input_ms := 7, WPMWidget._last_break_ms := 6
	Same_Tick("should 0 7 6 0, graph.Hide")
	WPMWidget.show_graph := false, Child.answers["tooltip"] := true, Child.answers["pointer"] := true
	Same_Tick("should 1 7 6 1, pill.Hide")
	Pill.Fails := "Hide"
	Same_Tick("should 1 7 6 1")
	WPMWidget._gui := false
	Same_Tick("should 1 7 6 1", "nothing is built for a widget that does not show")
	Same("3 0", WPMWidget._graph_hist.Length . " " . WPMWidget._last_wpm, "the curve goes on, on its last samples")
}

Case_TickFront() {
	WPMWidget._gui := Surface("pill"), Child.answers["should"] := false
	WPMWidget_Tick()
	Same("5 0", WPMWidget._last_foreground . " " . WPMWidget._last_break_ms, "the first window ends nothing")
	WPMWidget_Tick()
	Same(0, WPMWidget._last_break_ms)
	Child.answers["front"] := 6, Before := A_TickCount
	KeepsCritical(WPMWidget_Tick)
	Same(6, WPMWidget._last_foreground)
	Same(true, WPMWidget._last_break_ms >= Before && WPMWidget._last_break_ms <= A_TickCount, "another window ends the burst")
}

; Two keys typed now, from a source: 24 words a minute.
Type_(Source := "") {
	Now := A_TickCount
	WPMWidget._ring := []
	loop 2
		WPMWidget._ring.Push(Map("t", Now, "hs", 0, "ai", 0, "ac", 0))
	WPMWidgetConst.COLOR_HOLD_MS := 60000
	if Source != ""
		WPMWidget._last_%Source%_tick := Now
}

Case_TickPill() {
	Type_()
	Painted := (Colour) => "pill.Show NoActivate, pill.BackColor := " . Colour . ", alpha 220 pill, redraw pill, strip.Opt Backgrounddark"
		. Colour . ", speed.Value := 24, speed.SetFont cwhite, unit.SetFont cwhite, name pill 24"
	WPMWidget_Tick()
	Same("should 0 0 0 0, build pill, pill.Show Hide x300 y400 w80 h68, " . Painted("manual"), Calls())
	Same("24 1 24", WPMWidget._last_wpm . " " . WPMWidget._graph_hist.Length . " " . WPMWidget._graph_hist[1])
	WPMWidget._lbl_wpm := {Value: "24", SetFont: (This, Font) => Called("speed.SetFont", Font)}
	for Source, Colour in Map("", "manual", "ai", "ai", "hs", "accent", "ac", "accent") {
		Reset_Sources()
		Type_(Source)
		WPMWidget_Tick()
		Taken := StrReplace(StrReplace(Calls(), "toml magickey, "), "toml autocorrection, ")
		Same("should 0 0 0 0, " . StrReplace(Painted(Colour), "speed.Value := 24, "), Taken, "source <" . Source . ">")
	}
	WPMWidget.use_colors := false
	WPMWidget_Tick()
	Same(true, InStr(Calls(), "pill.BackColor := manual") > 0)
	WPMWidget._lbl_wpm.Value := "23"
	WPMWidget_Tick()
	Same("24", WPMWidget._lbl_wpm.Value)
	WPMWidget._lbl_wpm := false, WPMWidget._lbl_unit := false, WPMWidget._lbl_strip := false
	Calls()
	Same_Tick("should 0 0 0 0, pill.Show NoActivate, pill.BackColor := manual, alpha 220 pill, redraw pill, name pill 24")
}

Reset_Sources() {
	WPMWidget._last_hs_tick := 0, WPMWidget._last_ai_tick := 0, WPMWidget._last_ac_tick := 0
	Child.answers["toml"] := ""
}

Case_TickGraph() {
	WPMWidget.show_graph := true
	Type_("ai")
	WPMWidget_Tick()
	Same("should 0 0 0 0, build graph, graph.Show Hide x164 y396 w216 h72, render 24 [menu.metrics.wpm_unit] ai, reveal 22, "
		. "name graph 24", Calls())
	Same(24, WPMWidget._last_wpm)
	WPMWidget._last_wpm := 0, Child.answers["render"] := false
	Same_Tick("should 0 0 0 0, render 24 [menu.metrics.wpm_unit] ai", "a frame that was not drawn is not revealed")
	Same(0, WPMWidget._last_wpm)
	Child.answers["render"] := Refuse, Logs()
	Same_Tick("should 0 0 0 0, render 24 [menu.metrics.wpm_unit] ai, graph.Destroy, build graph, graph.Show Hide x164 y396 w216 h72")
	Same("error WPMWidget Graph mode tick threw — rebuilding widget: it broke.", Logs())
	; The pill has the same second chance
	WPMWidget.show_graph := false, WPMWidget._gui := Surface("broken")
	Child.answers["broken.Show"] := Refuse
	Same_Tick("should 0 0 0 0, broken.Show NoActivate, broken.Destroy, build pill, pill.Show Hide x300 y400 w80 h68")
	Same("error WPMWidget Compact mode tick threw — rebuilding widget: it broke.", Logs())
	WPMWidget._gui := false, Child.answers["pill"] := false
	Same_Tick("should 0 0 0 0, build pill")
}

Case_TickEdit() {
	WPMWidget.editing := true, WPMWidget._gui := Surface("pill"), Child.answers["should"] := false
	Before := A_TickCount
	WPMWidget_Tick()
	Seconds := Child.answers["seconds"]
	Same(true, Seconds >= Before / 1000 && Seconds <= A_TickCount / 1000)
	Same("name pill 61, bar pill 61", SubStr(Calls(), -22) . " " . WPMWidget._last_wpm, "it stays, over a simulated speed")
	WPMWidget.show_graph := true, WPMWidget._graph_gui := Surface("graph", 22)
	WPMWidget_Tick()
	Same("name graph 61, bar graph", SubStr(Calls(), -24))
	Logs()
	Child.answers["bar"] := Refuse
	WPMWidget_Tick()
	Same("error WPMWidget The edit bar could not be shown: it broke.", SubStr(Logs(), -58))
	WPMWidget.editing := false
	Child.answers["should"] := true
	Calls()
	WPMWidget_Tick()
	Same(0, InStr(Calls(), "bar"))
}





; ==========================
; ==========================
; ======= 3/ Pointer =======
; ==========================
; ==========================

Case_Tooltip() {
	Same(false, _WPMWidget_TooltipUp() ? true : false)
	for Name in ["tooltip", "suggestion"] {
		Child.answers[Name] := true
		Same(true, _WPMWidget_TooltipUp() ? true : false, Name)
		Child.answers.Delete(Name)
	}
}

Case_Mouse() {
	WPMWidget._gui := Surface("pill"), WPMWidget._graph_gui := Surface("graph"), Child.answers["pointer"] := true
	Move(Expected, Message := "", X := 0, Y := 0) {
		WPMWidget._last_mouse_x := X, WPMWidget._last_mouse_y := Y
		WPMWidget_MouseWatch()
		Same(Expected, Calls(), Message)
	}
	Move("pill.Hide")
	Same("3 4", WPMWidget._last_mouse_x . " " . WPMWidget._last_mouse_y)
	Move("", "the pointer did not move", 3, 4)
	Move("pill.Hide", "", 3, 0)
	Move("pill.Hide", "", 0, 4)
	WPMWidget.show_graph := true
	Move("graph.Hide")
	Child.answers["tooltip"] := true
	Move("", "a preview keeps it")
	Child.answers["tooltip"] := false, Child.answers["pointer"] := false
	Move("", "the driver moved the pointer itself")
	Same(3, WPMWidget._last_mouse_x)
	Child.answers["pointer"] := true, WPMWidget.editing := true
	Move("", "it is being placed")
	WPMWidget.editing := false, WPMWidget.visible := false
	Move("")
	WPMWidget.visible := true
	Suspended(() => Move(""))
	WPMWidget._graph_gui.Fails := "Hide"
	Move("")
	WPMWidget._graph_gui := false
	Move("")
}

Child_RunCases(Reset, Case_Discard, Case_Rebuild, Case_TickHidden, Case_TickFront, Case_TickPill, Case_TickGraph, Case_TickEdit,
	Case_Tooltip, Case_Mouse)
