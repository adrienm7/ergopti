; tests/fixtures/metrics/widget/widget_edit_body.ahk

; ==============================================================================
; MODULE: Widget Edit Child
; DESCRIPTION:
; Runs edit.ahk and the stores of config.ahk: placing and sizing the widget by
; hand, with windows, screens and stores that are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/ui/wpm/config.ahk
#Include ../../../../metrics/ui/wpm/edit.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class WPMWidgetConst {
	static W := 80
	static H := 68
	static GRAPH_W := 216
	static GRAPH_H := 72
	static EDGE_MARGIN := 5
	static EDIT_MIN_SCALE := 0.5
	static EDIT_MAX_SCALE := 3.0
	static EDIT_SCALE_STEP := 0.1
	static EDIT_BAR_H := 22
	static EDIT_BAR_MIN_W := 72
	static EDIT_BAR_FONT := 11
	static EDIT_BAR_BG := "101010"
	static EDIT_BUTTON_BG := "202020"
	static EDIT_TEXT := "303030"
	static SIM_CENTER_WPM := 60
	static SIM_SWING_WPM := 25
	static SIM_PERIOD_S := 9
	static STORE_PAIR := "pair"
	static STORE_SCALE := "scale"
}

class WPMWidget {
	static visible := true
	static editing := false
	static show_graph := false
	static scale := 1.0
	static user_scale := 0
	static pos_x := 10
	static pos_y := 20
	static _gui := false
	static _graph_gui := false
	static _edit_gui := false
}

class Identifiers {
	class ProductNames {
		static ByName := Map("app", "App")
	}
}

global STORAGE_REG_BASE := "store"

t(Key) => "[" . Key . "]"
ST_Set(Key, Value) => Called("set", Key, Value is Array ? Value[1] . "," . Value[2] : Value)
ST_Get(Key, Default) => Called("get", Key, Default)
ST_Delete(Key) => Called("delete", Key)
ConfigReportPersistenceFailure(What, NotifyFn := 0, Detail := "", *) => (Called("refused", What, Detail), false)
_WPMWidget_DiscardSurface(Window, Graph) => Called("discard", Window, Graph)
_WPMWidget_RebuildSurface() => Called("rebuild")
_MET_RebuildWidgetMenu() => Called("menu")
_WPMWidget_NewOverlayGui(Title, Layered) => (Called("window", Title, Layered), Surface("bar"))
MonitorGetWorkArea(N := 0, &Left := 0, &Top := 0, &Right := 0, &Bottom := 0) => (Right := 1920, Bottom := 1032, 1)

WPMWidget_DefaultPos(&X, &Y) {
	Called("default place at " . Format("{:g}", WPMWidget.scale))
	X := 70, Y := 80
}

WPMWidget_ShowPos(&X, &Y) {
	X := WPMWidget.pos_x + 1, Y := WPMWidget.pos_y + 2
}

Reset() {
	WPMWidget.visible := true, WPMWidget.editing := false, WPMWidget.show_graph := false, WPMWidget.scale := 1.0
	WPMWidget.user_scale := 0, WPMWidget.pos_x := 10, WPMWidget.pos_y := 20
	WPMWidget._gui := false, WPMWidget._graph_gui := false, WPMWidget._edit_gui := false
	WPMWidgetConst.EDIT_MIN_SCALE := 0.5
	_WPMWidget_PositionAuthority({active: 0, published: 0})
}

; A surface at this place.
At(Name, X, Y, W := 80) {
	Child.answers[Name . ".GetPos"] := (Left, Top, Width := unset, *) => (%Left% := X, %Top% := Y, IsSet(Width) ? %Width% := W : 0)
	return Surface(Name)
}





; ========================
; ========================
; ======= 2/ Sizes =======
; ========================
; ========================

Case_Sizes() {
	for Row in [[1, "1.0"], [0.5, "0.5"], [0.49, "0.5"], [3, "3.0"], [3.1, "3.0"], ["1.5", "1.5"], [-4, "0.5"]]
		Same(Row[2], String(WPMWidget_ClampScale(Row[1])))
	Message := ""
	try WPMWidget_ClampScale("big")
	catch TypeError as Err
		Message := Err.Message
	Same("A WPM widget size must be a number, got String.", Message)
	Same("1.0", String(WPMWidget_EffectiveScale()))
	WPMWidget.user_scale := 9
	Same("3.0", String(WPMWidget_EffectiveScale()))
	WPMWidget.scale := 1.55
	Same("124 105", WPMWidget_Px(80) . " " . WPMWidget_Px(68))
	Placed := WPMWidget_DefaultPlacement(1920, 1032)
	Same("1835 959 1.0", Placed.x . " " . Placed.y . " " . Placed.scale)
	Placed := _WPMWidget_PrimaryDefaultPlacement()
	Same("1835 959 1.0", Placed.x . " " . Placed.y . " " . Placed.scale)
	WPMWidgetConst.EDIT_MIN_SCALE := 2.0
	Placed := WPMWidget_DefaultPlacement(1920, 1032)
	Same("1755 891 2.0", Placed.x . " " . Placed.y . " " . Placed.scale)
}

Case_Simulated() {
	; The same curve, computed by another implementation
	for Row in [[0, 69], [1, 73], [2, 66], [3.5, 79], [5, 50], [7, 53], [8.9, 52], [100, 77]]
		Same(Row[2], WPMWidget_SimulatedWpm(Row[1]), "second " . Row[1])
	WPMWidgetConst.SIM_CENTER_WPM := -100
	try Same(0, WPMWidget_SimulatedWpm(0), "no speed is negative")
	finally WPMWidgetConst.SIM_CENTER_WPM := 60
}





; =======================
; =======================
; ======= 3/ Edit =======
; =======================
; =======================

Case_Session() {
	WPMWidget.visible := false
	Same(false, WPMWidget_SetEditing(true))
	Same("0 error WPMWidget Widget edit refused: the widget is not shown.", WPMWidget.editing . " " . Logs())
	Same(true, WPMWidget_SetEditing(false))
	Same("", Logs() . Calls(), "nothing to end")
	WPMWidget.visible := true
	Same(true, WPMWidget_SetEditing(5))
	Same("1 start WPMWidget Widget edit started…", WPMWidget.editing . " " . Logs())
	Same(true, WPMWidget_SetEditing(true))
	Same("", Logs())
	WPMWidget._edit_gui := Surface("bar")
	Same(true, WPMWidget_SetEditing(false))
	Same("0 0 bar.Destroy success WPMWidget Widget edit ended.", WPMWidget.editing . " " . WPMWidget._edit_gui . " " . Calls() . " " . Logs())
	_WPMWidget_EndEdit()
	Same("", Logs())
	WPMWidget.editing := true
	_WPMWidget_EndEdit()
	Same("0 success WPMWidget Widget edit ended.", WPMWidget.editing . " " . Logs())
	WPMWidget.editing := true
	_WPMWidget_EditDone("control", 1)
	Same("0 menu", WPMWidget.editing . " " . Calls(), "the menu row is unchecked")
}

Case_Step() {
	WPMWidget._gui := At("pill", 300, 400), WPMWidget._graph_gui := At("graph", 500, 600)
	Same(false, WPMWidget_EditStep(1))
	Same("", Calls(), "no size changes outside an edit")
	WPMWidget.editing := true
	Same(true, WPMWidget_EditStep(1))
	Same("pill.GetPos VarRef VarRef, set pair 300,400, set scale 1.1, discard pill 0, rebuild", Calls())
	Same("1.1 1.1 300 400", Round(WPMWidget.scale, 1) . " " . Round(WPMWidget.user_scale, 1) . " " . WPMWidget.pos_x . " " . WPMWidget.pos_y)
	Same("info WPMWidget Widget size set to 1.10.", Logs())
	WPMWidget.show_graph := true, WPMWidget.scale := 1.0
	Same(true, WPMWidget_EditStep(-1))
	Same("graph.GetPos VarRef VarRef, set pair 622,604, set scale 0.9, discard graph 1, rebuild", Calls(), "the graph stores its pill's place")
	WPMWidget.scale := 2.0
	Same(true, WPMWidget_EditStep(1))
	Same("graph.GetPos VarRef VarRef, set pair 786,608, set scale 2.1, discard graph 1, rebuild", Calls(), "the larger both are, the further apart")
	WPMWidget.scale := 3.0
	Same(false, WPMWidget_EditStep(1))
	Same("graph.GetPos VarRef VarRef", Calls(), "it is as large as it can be")
	WPMWidget._graph_gui := false
	Same(false, WPMWidget_EditStep(-1))
	Same("", Calls())
}

Case_StepRefused() {
	WPMWidget._gui := At("pill", 300, 400), WPMWidget.editing := true
	Child.answers["set"] := false
	Same(false, WPMWidget_EditStep(1))
	Same("pill.GetPos VarRef VarRef, set pair 300,400, refused widget position the position store refused the write", Calls())
	Child.answers["set"] := (Key, Value) => Key == "pair"
	Same(false, WPMWidget_EditStep(1))
	Calls()
	Same("1.0 0", String(WPMWidget.scale) . " " . WPMWidget.user_scale, "the widget keeps its size")
	; The graph's place moves with its size: one refused, neither changes
	WPMWidget._graph_gui := At("graph", 500, 600), WPMWidget.show_graph := true
	WPMWidget.pos_x := 636, WPMWidget.pos_y := 604
	Same(false, WPMWidget_EditStep(1))
	Same("graph.GetPos VarRef VarRef, set pair 650,604, set scale 1.1, refused widget size the size store refused the write, "
		. "set pair 636,604", Calls())
	Same("636 604", WPMWidget.pos_x . " " . WPMWidget.pos_y)
}

Case_Store() {
	Same(true, _WPMWidget_StoreScale(2.0))
	Same(true, _WPMWidget_StoreScale(0))
	Same("set scale 2, delete scale", Calls())
	Child.answers["set"] := 5, Child.answers["delete"] := (*) => Refuse()
	Same(false, _WPMWidget_StoreScale(2.0))
	Same(false, _WPMWidget_StoreScale(0))
	Same("set scale 2, refused widget size the size store refused the write, delete scale, "
		. "refused widget size the size store refused the write", Calls())
	Child.answers["set"] := 1, Child.answers["get"] := "stored"
	Same("1 stored", _WPMWidget_StoreSet("k", "v") . " " . _WPMWidget_StoreGet("k"))
	Same("set k v, get k _", Calls())
}

Refuse(*) {
	throw Error("it broke")
}

Case_Resize() {
	_WPMWidget_Resize(2.0)
	Same("2 rebuild info WPMWidget Widget size set to 2.00.", Integer(WPMWidget.scale) . " " . Calls() . " " . Logs())
	WPMWidget._gui := Surface("pill"), WPMWidget._edit_gui := Surface("bar"), WPMWidget.visible := false
	_WPMWidget_Resize(1.234)
	Same("discard pill 0, bar.Destroy", Calls(), "a hidden widget is built when it shows")
	Same("info WPMWidget Widget size set to 1.23.", Logs())
	WPMWidget._edit_gui := Surface("bar"), WPMWidget._edit_gui.Fails := "Destroy"
	_WPMWidget_DestroyEditBar()
	Same(false, WPMWidget._edit_gui)
}





; ======================
; ======================
; ======= 4/ Bar =======
; ======================
; ======================

Case_Bar() {
	Clicks := []
	Child.answers["bar.AddText"] := (*) => Surface("control")
	Child.answers["control.OnEvent"] := (Event, Callback) => Clicks.Push(Callback)
	_WPMWidget_ShowEditBar(At("pill", 300, 400, 80))
	Same("pill.GetPos VarRef VarRef VarRef, window App WPM Edit 0, bar.BackColor := 101010, bar.MarginX := 0, bar.MarginY := 0, "
		. "bar.SetFont s11 w600 c303030 Segoe UI, bar.AddText x0 y0 w22 h22 Center +0x200 −, "
		. "bar.AddText x22 y0 w22 h22 Center +0x200 +, "
		. "bar.AddText x44 y0 w36 h22 Center +0x200 Background202020 [menu.metrics.wpm_widget_edit_done], "
		. "control.OnEvent Click , control.OnEvent Click , control.OnEvent Click _WPMWidget_EditDone, "
		. "bar.Show NoActivate x300 y378 w80 h22", Calls())
	_WPMWidget_ShowEditBar(At("pill", 300, 400, 40))
	Same("pill.GetPos VarRef VarRef VarRef, bar.Show NoActivate x268 y378 w72 h22", Calls(), "a narrow pill has a bar wide enough")
	WPMWidget.editing := true, WPMWidget._gui := At("pill", 300, 400)
	Clicks[1].Call("control", 1)
	Same(0.9, Round(WPMWidget.scale, 1))
	Clicks[2].Call("control", 1)
	Same(1.0, Round(WPMWidget.scale, 1))
	WPMWidget._edit_gui := false, Calls()
	Child.answers["bar.AddText"] := Refuse
	Message := ""
	try _WPMWidget_BuildEditBar(80, 22)
	catch as Err
		Message := Err.Message
	Same("it broke 0", Message . " " . WPMWidget._edit_gui)
	Same("bar.Destroy", SubStr(Calls(), -11))
}





; ========================
; ========================
; ======= 5/ Reset =======
; ========================
; ========================

Case_ResetPlace() {
	WPMWidget.visible := false
	Same(true, WPMWidget_ResetPosition())
	Same("default place at 1, set pair 70,80 70 80", Calls() . " " . WPMWidget.pos_x . " " . WPMWidget.pos_y)
	WPMWidget.visible := true, WPMWidget.user_scale := 2.0, WPMWidget.scale := 2.0, WPMWidget._gui := Surface("pill")
	Same(true, WPMWidget_ResetPosition())
	Same("delete scale, discard pill 0, rebuild, default place at 1, set pair 70,80, pill.Move 71 82", Calls(),
		"the default size comes before the default place")
	Same("0 1.0", WPMWidget.user_scale . " " . WPMWidget.scale)
	WPMWidget.user_scale := 2.0, Child.answers["delete"] := false
	Same(false, WPMWidget_ResetPosition())
	Same("delete scale, refused widget size the size store refused the write 2.0", Calls() . " " . WPMWidget.user_scale)
}

Case_ToggleShow() {
	WPMWidget.visible := false
	Child.answers["commit"] := (*) => WPMWidget.visible := !WPMWidget.visible
	WPMWidget_Toggle()
	WPMWidget_Toggle()
	Same("commit, show, commit, hide", Calls())
}

ConfigCommitBuilt(Path, Context, BuildFn, WriterFn := 0, NotifyFn := 0) => (Called("commit"), 1)
global ConfigurationFile := "config"
WPMWidget_Show(*) => Called("show")
WPMWidget_Hide() => Called("hide")

Child_RunCases(Reset, Case_Sizes, Case_Simulated, Case_Session, Case_Step, Case_StepRefused, Case_Store, Case_Resize, Case_Bar,
	Case_ResetPlace, Case_ToggleShow)
