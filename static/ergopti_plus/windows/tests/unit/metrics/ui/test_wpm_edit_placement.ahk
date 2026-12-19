; tests/unit/metrics/ui/test_wpm_edit_placement.ahk

; ==============================================================================
; MODULE: WPM Widget Placement Tests
; DESCRIPTION:
; The widget's default place lines it up with a bottom taskbar, top on top and
; bottom on bottom (maintainer, 2026-12-19): it used to sit a margin above the
; work area, shorter than the taskbar. The Metrics menu's edit row keeps it on
; screen over a simulated speed, and its size stays inside the canon's bounds.
; ==============================================================================

#Requires AutoHotkey v2.0

_WPMEP_FillsABottomTaskbar() {
	AssertTrue(WPMWidget_LoadSharedConst(), "every canon key must load")
	Placed := WPMWidget_DefaultPlacement(1080, 1920, 1032)
	AssertEqual(1032, Placed.y, "the pill's top must sit on the taskbar's top")
	AssertEqual(1080, Round(Placed.y + WPMWidgetConst.H * Placed.scale),
		"the pill's bottom must sit on the taskbar's bottom")
	AssertEqual(Round(1920 - WPMWidgetConst.EDGE_MARGIN - WPMWidgetConst.W * Placed.scale), Placed.x,
		"the pill keeps the canon margin from the work area's right edge")
}
Test("WPM placement: the default pill is as tall as a bottom taskbar (wpm-edit-placement)",
	_WPMEP_FillsABottomTaskbar)

; A taskbar that hides itself or stands on a side reserves no bottom band.
_WPMEP_NoBandKeepsTheCanonCorner() {
	AssertTrue(WPMWidget_LoadSharedConst())
	Placed := WPMWidget_DefaultPlacement(1080, 1860, 1080)
	AssertEqual(1.0, Placed.scale, "without a bottom taskbar the pill keeps its canon size")
	AssertEqual(1080 - WPMWidgetConst.H - WPMWidgetConst.EDGE_MARGIN, Placed.y)
	AssertEqual(1860 - WPMWidgetConst.EDGE_MARGIN - WPMWidgetConst.W, Placed.x)
}
Test("WPM placement: no bottom taskbar keeps the canon corner (wpm-edit-placement)",
	_WPMEP_NoBandKeepsTheCanonCorner)

_WPMEP_SizeStaysInsideTheCanon() {
	AssertTrue(WPMWidget_LoadSharedConst())
	AssertEqual(WPMWidgetConst.EDIT_MIN_SCALE, WPMWidget_ClampScale(0.01))
	AssertEqual(WPMWidgetConst.EDIT_MAX_SCALE, WPMWidget_ClampScale(99))
	AssertEqual(1.5, WPMWidget_ClampScale(1.5))
	AssertThrows(() => WPMWidget_ClampScale("big"), "a size that is not a number must fail fast")
}
Test("WPM placement: the size stays inside the canon's bounds (wpm-edit-placement)",
	_WPMEP_SizeStaysInsideTheCanon)

_WPMEP_SimulatedSpeedDrifts() {
	AssertTrue(WPMWidget_LoadSharedConst())
	Low := 1000000, High := 0
	Loop 90 {
		Wpm := WPMWidget_SimulatedWpm(A_Index / 10)
		Low := Min(Low, Wpm), High := Max(High, Wpm)
	}
	AssertTrue(High > Low, "the simulated speed must move while the widget is placed")
	AssertTrue(Low >= WPMWidgetConst.SIM_CENTER_WPM - WPMWidgetConst.SIM_SWING_WPM)
	AssertTrue(High <= WPMWidgetConst.SIM_CENTER_WPM + WPMWidgetConst.SIM_SWING_WPM)
}
Test("WPM placement: the simulated speed drifts inside its swing (wpm-edit-placement)",
	_WPMEP_SimulatedSpeedDrifts)

; The headless runner omits the UI-only display module, so the edit's hold on
; the surface is read from the production source.
_WPMEP_EditKeepsTheWidgetShown() {
	AssertTrue(InStr(_DriverFuncBody("WPMWidget_MouseWatch"), "WPMWidget.editing") > 0,
		"a mouse move must not hide the widget while it is placed")
	AssertTrue(InStr(_DriverFuncBody("WPMWidget_Tick"), "WPMWidget_SimulatedWpm(") > 0,
		"the widget must show a simulated speed while it is placed")
	AssertTrue(InStr(_DriverFuncBody("BuildMetricsMenu"), "MenuCommand.EDIT_WPM_WIDGET") > 0,
		"the Metrics menu's edit row must be wired")
}
Test("WPM placement: the edit keeps the widget shown (wpm-edit-placement)",
	_WPMEP_EditKeepsTheWidgetShown)

_WPMEP_EditRefusedWhileHidden() {
	WasVisible := WPMWidget.visible, WasEditing := WPMWidget.editing
	WPMWidget.visible := false, WPMWidget.editing := false
	try {
		AssertFalse(WPMWidget_SetEditing(true), "the widget cannot be placed while it is off")
		AssertFalse(WPMWidget.editing)
	} finally {
		WPMWidget.visible := WasVisible, WPMWidget.editing := WasEditing
	}
}
Test("WPM placement: the edit is refused while the widget is off (wpm-edit-placement)",
	_WPMEP_EditRefusedWhileHidden)
