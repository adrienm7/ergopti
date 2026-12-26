; tests/fixtures/metrics/widget/widget_init_body.ahk

; ==============================================================================
; MODULE: Widget Module Child
; DESCRIPTION:
; Loads the widget through its one entry file, as the driver does, and asks each
; of its files for an answer that needs nothing else.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../metrics/ui/wpm/init.ahk

Case_EveryFile() {
	Same(0, WPMRing_Retract([], 0, 4, 1, 5))
	Same(false, _WPMWidget_SourceHeld(5, 0) ? true : false)
	Same(true, _WPMGdipRelease(0))
	WPMWidgetConst.COLOR_BG_MANUAL := "000000"
	Same(0x102030, WPMWidget_HexToRgbInt("102030"))
	Same(80, WPMWidget_Px(80))
	Same(true, WPMWidget_BurstEnded(1, 2) ? true : false)
	Same(true, WPMTrayReadout_HideForPause())
	Same("Func", Type(_WPMWidget_ReadTomlColor))
}

; What the driver finds before any preference or canon is read.
Case_Placeholders() {
	Same("0 0 0 0 0 0", WPMWidget.visible . " " . WPMWidget.use_colors . " " . WPMWidget.show_graph . " " . WPMWidget.editing . " "
		. WPMTrayReadout.running . " " . WPMTrayReadout.use_colors)
	Same("-1 -1 1.0 0 magickey", WPMWidget.pos_x . " " . WPMWidget.pos_y . " " . WPMWidget.scale . " " . WPMWidget.user_scale . " "
		. WPMWidget._last_hs_category)
	for Name in ["_gui", "_graph_gui", "_edit_gui", "_lbl_wpm", "_lbl_unit", "_lbl_strip", "_gdip_started", "_gdip_initializing",
		"_gdip_cleanup_debt", "_gdip_frame_rendering", "_gdip_frame_cleanup_debt", "_graph_upload_refused", "_visibility_revision",
		"_ring_head", "_last_wpm", "_last_hs_tick", "_last_ai_tick", "_last_ac_tick", "_last_input_ms", "_last_break_ms", "_lone_modifier",
		"_last_foreground", "_dragging"]
		Same(0, WPMWidget.%Name%, Name)
	Same("0 0", WPMWidget._ring.Length . " " . WPMWidget._graph_hist.Length)
	for Name in ["W", "H", "TICK_MS", "MENUBAR_TICK_MS", "GRAPH_HISTORY", "BURST"]
		Same(0, WPMWidgetConst.%Name%, Name)
	Same("50 2500 900 2000", WPMWidgetConst.MOUSE_WATCH_MS . " " . WPMWidgetConst.BOOT_SHOW_DELAY_MS . " " . WPMWidgetConst.PREWARM_DELAY_MS
		. " " . WPMWidgetConst.RING_CAP)
	Same("wpm_widget_visible wpm_widget_colors wpm_widget_graph", WPMWidgetConst.CFG_VISIBLE . " " . WPMWidgetConst.CFG_COLORS . " "
		. WPMWidgetConst.CFG_GRAPH)
	for Name in ["_timer", "_worker", "_shown", "_failures", "_taskbar_message"]
		Same(0, WPMTrayReadout.%Name%, Name)
	Same("17744 ", WPMTrayReadout.ICON_ID . " " . WPMTrayReadout._last_key)
}

Child_RunCases(() => 0, Case_EveryFile, Case_Placeholders)
