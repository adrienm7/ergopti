; tests/unit/core/ui/tooltip/edges/test_places_windows_does_not_tell.ahk

; ==============================================================================
; MODULE: Places Windows Does Not Tell Tests
; DESCRIPTION:
; Where the tooltip goes when Windows raises instead of telling where the caret
; or the window is, or says yes and tells nothing: the next stage of the cascade
; answers, and no place is made up from what the failed call left behind.
; ==============================================================================

#Requires AutoHotkey v2.0

; Asks where to show a tooltip over window 4321, whose caret and frame are read by two calls that fail.
; @param Caret {Func} (Function, &X, &Y) => what stands for CaretGetPos.
; @param Frame {Func} (Function, &X, &Y, &W, &H, Title) => what stands for WinGetPos.
_TPWT_Place(Caret, Frame) {
	global _TooltipPositionCache := false
	Modes := A_CoordModeCaret . A_CoordModeMouse
	try return _TTK_WithHooks(Map(CaretGetPos, { Direct: Caret }, WinExist, (*) => 4321, WinGetPos, { Direct: Frame },
		MouseGetPos, { Direct: _TUBC_MouseAt }, WinGetProcessName, (*) => "ttk-desk.exe", WIGetFocusedControlToken, () => 8,
		_TooltipReadPositionReceipt, (*) => _TPRB_Receipt(), _TooltipCaretHeightPx, () => 21, _TooltipDpiScale, () => 1,
		_TooltipCurrentUiaContext, () => 0), () => (P := _TooltipResolvePosition(true), _TTK_Join([P.Type, P.X, P.Y, P.H])))
	finally CoordMode("Caret", SubStr(Modes, 1, 6)), CoordMode("Mouse", SubStr(Modes, 7))
}

; Leaves a point behind, then raises.
_TPWT_CaretRaises(This, &X, &Y) {
	X := 5, Y := 6
	throw OSError(5)
}

_TPWT_CaretRaisesAtOnce(This, &X, &Y) {
	throw OSError(5)
}

_TPWT_FrameIsKnown(This, &X, &Y, &W, &H, Title) {
	X := 100, Y := 200, W := 300, H := 400
}

_TPWT_FrameRaises(This, &X, &Y, &W, &H, Title) {
	throw TargetError("no such window")
}

_TPWT_FrameSaysNothing(This, &X, &Y, &W, &H, Title) {
}

_TPWT_AFailedReadIsNoPlace() {
	for Caret in [_TPWT_CaretRaises, _TPWT_CaretRaisesAtOnce] {
		AssertEqual("window,250,600,0", _TPWT_Place(Caret, _TPWT_FrameIsKnown), "a caret that cannot be read is no caret")
		for Frame in [_TPWT_FrameRaises, _TPWT_FrameSaysNothing]
			AssertEqual("caret,71,72,0", _TPWT_Place(Caret, Frame), "nor is there a window to sit under: the mouse is left")
	}
}
Test("tooltip places: a caret or a window that cannot be read gives its turn to the next one",
	_TUBC_With(_TPWT_AFailedReadIsNoPlace, Map("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200, "TOOLTIP_POSITION_CACHE_MS", 60000,
		"_TOOLTIP_WINDOW_BOTTOM_INSET_PX", 0)))

_TPWT_AMonitorThatTellsNothing() {
	Area := (Ok) => _TTK_WithHooks(Map(DllCall, (*) => Ok), () => _TooltipNativeMonitorWorkArea(1))
	AssertEqual(0, Area(0), "a refused call gives no work area")
	Told := Area(1)
	AssertEqual("0,0,0,0", _TTK_Join([Told["left"], Told["top"], Told["right"], Told["bottom"]]),
		"a call that says yes and writes nothing makes up no monitor")
}
Test("tooltip places: a monitor that tells nothing has no invented work area", _TPWT_AMonitorThatTellsNothing)
