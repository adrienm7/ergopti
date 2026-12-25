; tests/unit/core/ui/windows/test_tooltip_renderer_port.ahk

; ==============================================================================
; MODULE: Tooltip Renderer Port Tests
; DESCRIPTION:
; The tooltip port: what a payload queues, what it reports as visible, and the
; window primitives the tooltip places, redraws and measures its window with.
; No row is rendered: each request is withdrawn before its debounce ends.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\timers_due.ahk

; Runs Body with the port's visibility restored and no request left behind.
_TTRP_Port(Body) {
	global _TOOLTIP_R_VISIBLE
	Saved := _TOOLTIP_R_VISIBLE
	PreviousCritical := Critical("On")
	try Body()
	finally {
		TooltipHide("TooltipPortTest", true)
		_TOOLTIP_R_VISIBLE := Saved
		Critical(PreviousCritical)
	}
}

_TTRP_ShowQueuesThePayload() {
	global _TooltipPendingRequest
	TooltipRHide()
	AssertFalse(TooltipRIsVisible())
	TooltipRShow("not a payload")
	AssertFalse(TooltipRIsVisible(), "a malformed payload shows nothing")
	Items := [{ Text: "one" }]
	TooltipRShow(Map("items", Items, "duration_sec", 7))
	AssertTrue(TooltipRIsVisible())
	AssertTrue(_TooltipPendingRequest.Items == Items, "the rows are handed over as they are")
	AssertEqual(7, _TooltipPendingRequest.DurationSec)
	TooltipRShow(Map())
	AssertEqual(0, _TooltipPendingRequest.Items.Length, "no rows by default")
	AssertEqual(0, _TooltipPendingRequest.DurationSec, "and no delay")
	TooltipRHide()
	AssertFalse(TooltipRIsVisible())
	AssertFalse(IsObject(_TooltipPendingRequest), "hiding withdraws the queued rows")
}
Test("tooltip port: a payload is queued and withdrawn (tooltip-renderer-port)", (*) => _TTRP_Port(_TTRP_ShowQueuesThePayload))

_TTRP_UpdateRedrawsOneElement() {
	global _TooltipPendingRequest
	TooltipRHide()
	TooltipRUpdateElement("not an element")
	AssertFalse(TooltipRIsVisible())
	Element := Map("id", "row", "text", "two")
	TooltipRUpdateElement(Element)
	AssertTrue(TooltipRIsVisible())
	AssertEqual(1, _TooltipPendingRequest.Items.Length)
	AssertTrue(_TooltipPendingRequest.Items[1] == Element, "the replaced element is the whole tooltip")
	AssertEqual(0, _TooltipPendingRequest.DurationSec, "it stays until hidden")
}
Test("tooltip port: an updated element is rendered again alone (tooltip-renderer-port)",
	(*) => _TTRP_Port(_TTRP_UpdateRedrawsOneElement))

_TTRP_RefinementTimer() {
	Calls := []
	Callback := () => Calls.Push(1)
	TooltipRScheduleRefinement(Callback, 20)
	TestTimersDue(80)
	AssertEqual(1, Calls.Length, "one refinement, once")
	TooltipRScheduleRefinement(Callback, 20)
	TooltipRScheduleRefinement(Callback, 0)
	TestTimersDue(80)
	AssertEqual(1, Calls.Length, "a zero delay withdraws the refinement")
}
Test("tooltip port: a refinement runs once or is withdrawn (tooltip-renderer-port)", _TTRP_RefinementTimer)

; Runs Body on a borderless window placed off the screen.
_TTRP_Window(Body) {
	Window := Gui("-Caption +ToolWindow -DPIScale")
	Window.Show("NoActivate x-4000 y-4100 w120 h80")
	try Body(Window)
	finally Window.Destroy()
}

_TTRP_Placement(Window) {
	Hwnd := Window.Hwnd
	AssertEqual("-4000,-4100,120,80", TooltipRWindowOrigin(Hwnd))
	AssertTrue(TooltipRWindowIsVisible(Hwnd))
	; SWP_NOZORDER | SWP_NOACTIVATE: moved and resized.
	AssertTrue(TooltipRWindowPlace(Hwnd, -4010, -4120, 90, 70, 0x14))
	AssertEqual("-4010,-4120,90,70", TooltipRWindowOrigin(Hwnd))
	; SWP_NOSIZE too: the size given is ignored.
	AssertTrue(TooltipRWindowPlace(Hwnd, -4020, -4130, 5, 6, 0x15))
	AssertEqual("-4020,-4130,90,70", TooltipRWindowOrigin(Hwnd))
	AssertEqual(0, WinGetExStyle(Hwnd) & 0x8, "placing keeps the window's band")
	Window.Hide()
	AssertFalse(TooltipRWindowIsVisible(Hwnd), "a hidden window is not visible")
	AssertTrue(TooltipRWindowMoveOnTop(Hwnd, -4030, -4140))
	AssertEqual("-4030,-4140,90,70", TooltipRWindowOrigin(Hwnd), "moved without a resize")
	AssertTrue(TooltipRWindowIsVisible(Hwnd), "and shown")
	AssertEqual(0x8, WinGetExStyle(Hwnd) & 0x8, "above every other window")
	AssertFalse(WinActive(Hwnd), "without the keyboard")
	Window.Destroy()
	AssertEqual("", TooltipRWindowOrigin(Hwnd), "a window that is gone has no place")
	AssertFalse(TooltipRWindowIsVisible(Hwnd))
	AssertFalse(TooltipRWindowPlace(Hwnd, 0, 0, 1, 1, 0x14), "nor can it be placed")
	AssertFalse(TooltipRWindowMoveOnTop(Hwnd, 0, 0))
}
Test("tooltip port: a window is measured, placed and raised without focus (tooltip-renderer-port)",
	(*) => _TTRP_Window(_TTRP_Placement))

_TTRP_Redraw(Window) {
	Paints := 0, Switches := []
	OnPaint(*) {
		Paints += 1
	}
	OnSwitch(wParam, *) {
		Switches.Push(wParam)
	}
	OnMessage(0x0F, OnPaint), OnMessage(0x0B, OnSwitch)
	try {
		TooltipRWindowRedrawNow(Window.Hwnd)
		AssertTrue(Paints > 0, "the window is painted before the call returns")
		TooltipRWindowSetRedraw(Window.Hwnd, false)
		TooltipRWindowSetRedraw(Window.Hwnd, true)
		AssertEqual("0,1", ArrayJoin(Switches, ","), "painting stops, then resumes")
	} finally {
		OnMessage(0x0F, OnPaint, 0), OnMessage(0x0B, OnSwitch, 0)
	}
}
Test("tooltip port: a redraw is immediate and can be held (tooltip-renderer-port)", (*) => _TTRP_Window(_TTRP_Redraw))

_TTRP_PhysicalRead() {
	Awareness := () => DllCall("User32\GetAwarenessFromDpiAwarenessContext",
		"Ptr", DllCall("User32\GetThreadDpiAwarenessContext", "Ptr"), "Int")
	Before := Awareness()
	AssertEqual(2, TooltipRReadPhysical(Awareness), "the read is aware of each monitor's scale")
	AssertEqual(Before, Awareness(), "for its duration only")
	Fail() {
		throw Error("read broke")
	}
	AssertThrows(() => TooltipRReadPhysical(Fail), "a failed read is told")
	AssertEqual(Before, Awareness(), "and gives the awareness back")
}
Test("tooltip port: a physical read is per-monitor aware for its duration (tooltip-renderer-port)", _TTRP_PhysicalRead)
