; metrics/ui/wpm/edit.ahk

; ==============================================================================
; MODULE: WPM Widget — Placing And Sizing By Hand
; DESCRIPTION:
; The Metrics menu's « edit position and size » row (maintainer, 2026-12-19):
; while it is ticked the widget stays on screen over a simulated speed,
; draggable as always, with a bar above it holding a done button and the two
; size steps. The default place is the work area's bottom-right corner, above
; a bottom taskbar and clear of a side one.
;
; FEATURES & RATIONALE:
; 1. Same rules as macOS and Linux. The default placement, the size bounds and
;    the simulated speed follow _shared/metrics/engine/wpm_widget_model.lua
;    (default_placement, clamp_scale, simulated_wpm) over the same canon
;    ([edit] in _shared/metrics/data/wpm_widget/constants.toml); this file is
;    their AutoHotkey port.
; 2. Size steps instead of a grip. The pill is native controls and the graph a
;    layered window whose bitmap Windows does not stretch, so each size is a
;    rebuilt surface: the bar's − and + change it by [edit].scale_step, where a
;    grip dragged on macOS and Linux would rebuild on every pointer move.
; 3. The edit is runtime state, never stored. It ends with the widget, and the
;    place and size it leaves are kept in the Storage port beside the pair.
; ==============================================================================

#Requires AutoHotkey v2.0+





; =======================================
; =======================================
; ======= 1/ Placement and sizing =======
; =======================================
; =======================================

; A size factor inside the canon's [edit] bounds.
; @param Scale {Number}
; @returns {Float}
WPMWidget_ClampScale(Scale) {
	if !IsNumber(Scale)
		throw TypeError("A WPM widget size must be a number, got " . Type(Scale) . ".")
	return Max(WPMWidgetConst.EDIT_MIN_SCALE, Min(WPMWidgetConst.EDIT_MAX_SCALE, Float(Scale)))
}

; The pill's default place and size on a monitor: its canon size,
; [compact].edge_margin inside the bottom-right corner of the work area (the
; monitor minus the taskbar). A taskbar spans the monitor's width and holds the
; notification area and the clock at its right end, so there is no empty strip
; beside it to fill as on a macOS Dock (wpm_widget_model.dock_placement): a
; pill sized to the taskbar's band at the right edge covered the clock
; (2026-12-20). The work area excludes the taskbar on whichever side it sits;
; one that hides itself reserves nothing, and revealing it takes a pointer move,
; which hides the widget first ([typing_burst]).
; Mirrors wpm_widget_model.default_placement.
; @param WorkRight {Number} The work area's right edge.
; @param WorkBottom {Number} The work area's bottom edge.
; @returns {Object} { x, y, scale } The pill's top-left and size factor.
WPMWidget_DefaultPlacement(WorkRight, WorkBottom) {
	Scale := WPMWidget_ClampScale(1)
	return { x: Round(WorkRight - WPMWidgetConst.EDGE_MARGIN - WPMWidgetConst.W * Scale),
		y: Round(WorkBottom - WPMWidgetConst.EDGE_MARGIN - WPMWidgetConst.H * Scale), scale: Scale }
}

; The default placement on the primary monitor.
; @returns {Object} { x, y, scale }
_WPMWidget_PrimaryDefaultPlacement() {
	MonitorGetWorkArea(, , , &WorkRight, &WorkBottom)
	return WPMWidget_DefaultPlacement(WorkRight, WorkBottom)
}

; The size the widget is drawn at: the user's, or the default's.
; @returns {Float}
WPMWidget_EffectiveScale() {
	if WPMWidget.user_scale > 0
		return WPMWidget_ClampScale(WPMWidget.user_scale)
	return _WPMWidget_PrimaryDefaultPlacement().scale
}

; A canon length at the widget's current size, in whole pixels.
; @param Length {Number}
; @returns {Integer}
WPMWidget_Px(Length) => Round(Length * WPMWidget.scale)

; A believable typing speed while the widget is placed: a slow swell with two
; quicker ripples, inside the canon's centre ± swing. Mirrors
; wpm_widget_model.simulated_wpm.
; @param Seconds {Number} Any origin.
; @returns {Integer}
WPMWidget_SimulatedWpm(Seconds) {
	Phase := 2 * 3.141592653589793 * Seconds / WPMWidgetConst.SIM_PERIOD_S
	Wave := 0.6 * Sin(Phase) + 0.3 * Sin(Phase * 2.7 + 1) + 0.1 * Sin(Phase * 7.3 + 2)
	return Max(0, Floor(WPMWidgetConst.SIM_CENTER_WPM + WPMWidgetConst.SIM_SWING_WPM * Wave + 0.5))
}





; ===============================
; ===============================
; ======= 2/ Edit session =======
; ===============================
; ===============================

; Starts or ends placing the widget by hand.
; @param On {Boolean}
; @returns {Boolean} True when the widget is in the asked state.
WPMWidget_SetEditing(On) {
	On := !!On
	if On && !WPMWidget.visible {
		LoggerError("WPMWidget", "Widget edit refused: the widget is not shown.")
		return false
	}
	if WPMWidget.editing == On
		return true
	WPMWidget.editing := On
	if On {
		; The display tick reveals the surface and builds the bar beside it.
		LoggerStart("WPMWidget", "Widget edit started…")
	} else {
		_WPMWidget_DestroyEditBar()
		LoggerSuccess("WPMWidget", "Widget edit ended.")
	}
	return true
}

; The bar's done button: ends the edit and unticks the menu row.
_WPMWidget_EditDone(*) {
	if WPMWidget_SetEditing(false)
		_MET_RebuildWidgetMenu()
}

; Ends an edit without logging a refusal: the widget is being taken down.
_WPMWidget_EndEdit() {
	if !WPMWidget.editing
		return
	WPMWidget_SetEditing(false)
}

; Steps the widget's size up (+1) or down (-1), keeping the surface's top-left,
; and stores the new size and place.
; @param Direction {Integer} +1 or -1.
; @returns {Boolean} True when the new size was applied.
WPMWidget_EditStep(Direction, *) {
	if !WPMWidget.editing
		return false
	Graph := WPMWidget.show_graph
	gui_ref := Graph ? WPMWidget._graph_gui : WPMWidget._gui
	if !gui_ref
		return false
	gui_ref.GetPos(&SurfaceX, &SurfaceY)
	NewScale := WPMWidget_ClampScale(WPMWidget.scale + Direction * WPMWidgetConst.EDIT_SCALE_STEP)
	if NewScale == WPMWidget.scale
		return false
	; The graph shares the pill's bottom-right: its anchor follows the new size.
	AnchorX := Graph ? Round(SurfaceX + (WPMWidgetConst.GRAPH_W - WPMWidgetConst.W) * NewScale) : SurfaceX
	AnchorY := Graph ? Round(SurfaceY + (WPMWidgetConst.GRAPH_H - WPMWidgetConst.H) * NewScale) : SurfaceY
	if !_WPMWidget_StorePosition(AnchorX, AnchorY, , , &Placed)
		return false
	if !_WPMWidget_StoreScale(NewScale) {
		; The place was computed for the size that was refused.
		_WPMWidget_StorePosition(Placed.previousX, Placed.previousY, , , , Placed)
		return false
	}
	WPMWidget.user_scale := NewScale
	_WPMWidget_Resize(NewScale)
	return true
}

; Stores the user's size, or deletes it for the default (0).
; @returns {Boolean}
_WPMWidget_StoreScale(Scale) {
	Stored := false
	try Stored := Scale > 0
		? (ST_Set(WPMWidgetConst.STORE_SCALE, Scale) == true)
		: (ST_Delete(WPMWidgetConst.STORE_SCALE) == true)
	if !Stored
		return ConfigReportPersistenceFailure("widget size", 0, "the size store refused the write")
	return true
}

; Rebuilds the shown surface at a new size: native controls and the layered
; window's bitmap do not stretch.
_WPMWidget_Resize(Scale) {
	Graph := WPMWidget.show_graph
	gui_ref := Graph ? WPMWidget._graph_gui : WPMWidget._gui
	WPMWidget.scale := Scale
	if gui_ref
		_WPMWidget_DiscardSurface(gui_ref, Graph)
	_WPMWidget_DestroyEditBar()
	if WPMWidget.visible
		_WPMWidget_RebuildSurface()
	; The display tick reveals the rebuilt surface and its bar.
	LoggerInfo("WPMWidget", "Widget size set to {1}.", Round(Scale, 2))
}





; ===========================
; ===========================
; ======= 3/ Edit bar =======
; ===========================
; ===========================

; Places the bar above the shown surface, right-aligned with it, building it on
; first use. Called by the tick while the edit lasts.
; @param gui_ref {Gui} The shown surface.
_WPMWidget_ShowEditBar(gui_ref) {
	gui_ref.GetPos(&SurfaceX, &SurfaceY, &SurfaceW)
	BarW := Max(SurfaceW, WPMWidgetConst.EDIT_BAR_MIN_W)
	BarH := WPMWidgetConst.EDIT_BAR_H
	if !WPMWidget._edit_gui
		_WPMWidget_BuildEditBar(BarW, BarH)
	WPMWidget._edit_gui.Show("NoActivate x" . (SurfaceX + SurfaceW - BarW) . " y" . (SurfaceY - BarH)
		. " w" . BarW . " h" . BarH)
}

; The bar: − and + steps, then the done button over the rest of its width.
_WPMWidget_BuildEditBar(BarW, BarH) {
	g := _WPMWidget_NewOverlayGui(Identifiers.ProductNames.ByName["app"] . " WPM Edit", false)
	try {
		g.BackColor := WPMWidgetConst.EDIT_BAR_BG
		g.MarginX := 0
		g.MarginY := 0
		g.SetFont("s" . WPMWidgetConst.EDIT_BAR_FONT . " w600 c" . WPMWidgetConst.EDIT_TEXT, "Segoe UI")
		Step := BarH
		Minus := g.AddText("x0 y0 w" . Step . " h" . BarH . " Center +0x200", "−")
		Plus := g.AddText("x" . Step . " y0 w" . Step . " h" . BarH . " Center +0x200", "+")
		Done := g.AddText("x" . (2 * Step) . " y0 w" . (BarW - 2 * Step) . " h" . BarH
			. " Center +0x200 Background" . WPMWidgetConst.EDIT_BUTTON_BG, t("menu.metrics.wpm_widget_edit_done"))
		Minus.OnEvent("Click", WPMWidget_EditStep.Bind(-1))
		Plus.OnEvent("Click", WPMWidget_EditStep.Bind(1))
		Done.OnEvent("Click", _WPMWidget_EditDone)
	} catch Any as Err {
		try g.Destroy()
		throw Err
	}
	WPMWidget._edit_gui := g
}

_WPMWidget_DestroyEditBar() {
	Bar := WPMWidget._edit_gui
	WPMWidget._edit_gui := false
	if Bar
		try Bar.Destroy()
}
