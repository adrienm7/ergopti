; tests/unit/metrics/ui/test_wpm_edit_placement.ahk

; ==============================================================================
; MODULE: WPM Widget Placement Tests
; DESCRIPTION:
; The widget's default place is the work area's bottom-right corner, never on
; the taskbar: sized to a bottom taskbar's band at the screen's right edge it
; covered the notification area and the clock (2026-12-20, the macOS Dock
; overlap's sibling). The Metrics menu's edit row keeps it on screen over a
; simulated speed, and its size stays inside the canon's bounds.
; ==============================================================================

#Requires AutoHotkey v2.0

_WPMEP_StaysOffABottomTaskbar() {
	AssertTrue(WPMWidget_LoadSharedConst(), "every canon key must load")
	; A 1920 x 1080 monitor with a 48 px bottom taskbar: the work area ends at 1032.
	Placed := WPMWidget_DefaultPlacement(1920, 1032)
	AssertEqual(1.0, Placed.scale, "the pill keeps its canon size")
	AssertTrue(Placed.y + WPMWidgetConst.H * Placed.scale <= 1032,
		"the pill's bottom must stay above the taskbar's top")
	AssertEqual(1032 - WPMWidgetConst.H - WPMWidgetConst.EDGE_MARGIN, Placed.y)
	AssertEqual(1920 - WPMWidgetConst.EDGE_MARGIN - WPMWidgetConst.W, Placed.x,
		"the pill keeps the canon margin from the work area's right edge")
}
Test("WPM placement: the default pill stays off a bottom taskbar (wpm-taskbar-overlap-2026-12-20)",
	_WPMEP_StaysOffABottomTaskbar)

; A taskbar that hides itself or stands on a side leaves the corner clear.
_WPMEP_SideTaskbarKeepsTheCanonCorner() {
	AssertTrue(WPMWidget_LoadSharedConst())
	Placed := WPMWidget_DefaultPlacement(1860, 1080)
	AssertEqual(1.0, Placed.scale, "without a bottom taskbar the pill keeps its canon size")
	AssertEqual(1080 - WPMWidgetConst.H - WPMWidgetConst.EDGE_MARGIN, Placed.y)
	AssertEqual(1860 - WPMWidgetConst.EDGE_MARGIN - WPMWidgetConst.W, Placed.x)
}
Test("WPM placement: a side taskbar keeps the canon corner (wpm-edit-placement)",
	_WPMEP_SideTaskbarKeepsTheCanonCorner)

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
