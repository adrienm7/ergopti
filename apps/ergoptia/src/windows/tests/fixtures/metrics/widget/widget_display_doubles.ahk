; tests/fixtures/metrics/widget/widget_display_doubles.ahk

; ==============================================================================
; MODULE: Widget Display Doubles
; DESCRIPTION:
; Loads display.ahk in a process of its own: the test process records its pipeline
; through functions of the same names. Surfaces, timers, the pointer, the front
; window and the other files of the widget are recorded doubles: nothing shows.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../_generated/config_keys.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../metrics/ui/wpm/display.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class WPMTrayReadout {
	static running := false
}

t(Key) => "[" . Key . "]"
HotstringCategoryLogName(Name) => "<" . Name . ">"
LoggerIsDebugEnabled() => Child.answers.Get("debug", true)
KS_AltGrScanCode() => Called("altgr")
TooltipIsVisible() => Child.answers.Get("tooltip", false)
LLM_TooltipIsVisible() => Child.answers.Get("suggestion", false)

SetTimer(Callback, Period := 250, *) => Called("timer", Callback, Period)
WinExist(Title := "", *) => Title == "A" ? Child.answers.Get("front", 5) : 0
WinSetTransparent(Alpha, Window) => Called("alpha", Alpha, Window)
WinRedraw(Window) => Called("redraw", Window)
MouseGetPos(&X := 0, &Y := 0, *) {
	Place := Child.answers.Get("mouse", [3, 4])
	X := Place[1], Y := Place[2]
}

_WPMWidget_ReadTomlColor(Name) => Called("toml", Name)
WPMRing_Retract(Ring, Head, Cap, Count, Now) => Called("retract", Ring.Length, Head, Cap, Count, Now)
_WPMWidget_IsAutoPosition(X, Y) => X == -1 && Y == -1
WPMWidget_BurstRole(Index, Sc) => Called("role", Index, Sc)
WPMWidget_BurstObserveKey(State, Role, Sc, IsShortcut, Now) => Called("key", Role, Sc, IsShortcut, Now)
WPMWidget_BurstObserveKeyUp(State, Sc, Now) => Called("key-up", Sc, Now)
WPMWidget_PointerEndsBurst(Mouse, Keyboard) => Child.answers.Get("pointer", false)
WPMWidget_ShouldShow(Tip, Now, Input, Ended, Pointer) => Called("should", Tip, Input, Ended, Pointer)
_WPMWidget_PrimaryDefaultPlacement() => {x: 100, y: 200, scale: 1.5}
WPMWidget_EffectiveScale() => Child.answers.Get("scale", 1.0)
WPMWidget_Px(Length) => Round(Length * WPMWidget.scale)
WPMWidget_SimulatedWpm(Seconds) => (Child.answers["seconds"] := Seconds, 61)
_WPMWidget_EndEdit() => Called("end-edit")
_WPMWidget_ShowEditBar(Window) => Called("bar", Window)
_WPMWidget_DarkenHex(Hex) => "dark" . Hex
_WPMWidget_NameForReaders(Window, Value) => Called("name", Window, Value)
WPMWidget_EnsureGdip() => Called("gdip")
WPMWidget_RenderGraph(Label, Colour) => Called("render", Label, Colour)
GR_DrawBitmap(Hwnd, DrawFn) => Called("upload", Hwnd, DrawFn)
GR_Show(Hwnd) => Called("reveal", Hwnd)
GR_Hide(Hwnd) => Called("gr-hide", Hwnd)

WPMWidget_BuildCompact() {
	Called("build pill")
	WPMWidget._lbl_wpm := Surface("speed"), WPMWidget._lbl_unit := Surface("unit"), WPMWidget._lbl_strip := Surface("strip")
	return WPMWidget._gui := Child.answers.Get("pill", Surface("pill", 11))
}

WPMWidget_BuildGraph() {
	Called("build graph")
	Built := WPMWidget._graph_gui := Child.answers.Get("graph", Surface("graph", 22))
	; What another thread does once the surface is published
	Undo := Child.answers.Get("built", 0)
	if HasMethod(Undo, "Call")
		Undo.Call()
	return Built
}

Reset() {
	WPMWidgetConst.W := 80, WPMWidgetConst.H := 68, WPMWidgetConst.GRAPH_W := 216, WPMWidgetConst.GRAPH_H := 72
	WPMWidgetConst.COLOR_HOLD_MS := 100, WPMWidgetConst.WINDOW_MS := 15000, WPMWidgetConst.IDLE_RESET_MS := 3000
	WPMWidgetConst.WPM_MIN_DURATION_MS := 1000, WPMWidgetConst.GRAPH_HISTORY := 3, WPMWidgetConst.TICK_MS := 200
	WPMWidgetConst.COLOR_BG_IDLE := "idle", WPMWidgetConst.COLOR_BG_AI := "ai", WPMWidgetConst.COLOR_BG_MANUAL := "manual"
	WPMWidgetConst.COLOR_FALLBACK := "accent", WPMWidgetConst.COLOR_TXT_ACTIVE := "white", WPMWidgetConst.ALPHA_ACTIVE := 220
	WPMWidgetConst.NEUTRAL := Map("rolls", true), WPMWidgetConst.RING_CAP := 3, WPMWidgetConst.BURST := "burst"
	WPMWidget.visible := true, WPMWidget.editing := false, WPMWidget.show_graph := false, WPMWidget.use_colors := true
	WPMWidget.scale := 1.0, WPMWidget.pos_x := 300, WPMWidget.pos_y := 400, WPMWidget._visibility_revision := 5
	WPMWidget._gui := false, WPMWidget._graph_gui := false
	WPMWidget._lbl_wpm := false, WPMWidget._lbl_unit := false, WPMWidget._lbl_strip := false
	WPMWidget._last_hs_category := "magickey", WPMWidget._last_hs_section := ""
	WPMTrayReadout.running := false
	_WPMWidget_ResetRolling()
}

Refuse(*) {
	throw Error("it broke")
}
