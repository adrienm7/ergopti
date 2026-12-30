; tests/unit/core/ui/tooltip/test_position_receipt_fields.ahk

; ==============================================================================
; MODULE: Tooltip Position Receipt Field Tests
; DESCRIPTION:
; A cached position is reused only in the exact environment it was read in. Each
; test removes or changes one field, or lets one native read fail, and expects
; a fresh probe instead of a tooltip at a stale place.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPRB_Receipt(Changes := Map()) {
	Receipt := Map("monitor", 1, "work_left", 2, "work_top", 3, "work_right", 4, "work_bottom", 5, "dpi", 6)
	for Key, Value in Changes
		Receipt[Key] := Value
	return Receipt
}

_TPRB_EveryFieldCounts() {
	AssertTrue(_TooltipPositionReceiptsEqual(_TPRB_Receipt(), _TPRB_Receipt()) == true)
	for Key in ["monitor", "work_left", "work_top", "work_right", "work_bottom", "dpi"] {
		AssertTrue(_TooltipPositionReceiptsEqual(_TPRB_Receipt(), _TPRB_Receipt(Map(Key, 99))) == false, Key . " changed")
		Partial := _TPRB_Receipt()
		Partial.Delete(Key)
		AssertTrue(_TooltipPositionReceiptsEqual(Partial, _TPRB_Receipt()) == false, Key . " missing from the first")
		AssertTrue(_TooltipPositionReceiptsEqual(_TPRB_Receipt(), Partial) == false, Key . " missing from the second")
	}
	AssertTrue(_TooltipPositionReceiptsEqual(0, _TPRB_Receipt()) == false)
	AssertTrue(_TooltipPositionReceiptsEqual(_TPRB_Receipt(), 0) == false)
}
Test("tooltip position receipt: every field of the environment counts", _TPRB_EveryFieldCounts)

_TPRB_Read(Changes := Map()) {
	Ports := Map("monitor", (Hwnd) => Hwnd == 70 ? 71 : 0,
		"work", (Monitor) => Monitor == 71 ? Map("left", 1, "top", 2, "right", 3, "bottom", 4) : 0,
		"dpi", (Hwnd) => Hwnd == 70 ? 1 : 0)
	for Key, Value in Changes
		Ports[Key] := Value
	return _TooltipReadPositionReceipt(70, Ports["monitor"], Ports["work"], Ports["dpi"])
}

_TPRB_Answer(Value, *) {
	return Value
}

_TPRB_Throw(*) {
	throw Error("injected native failure")
}

_TPRB_AnIncompleteReadIsNoReceipt() {
	AssertTrue(_TooltipPositionReceiptsEqual(_TPRB_Read(), Map("monitor", 71, "work_left", 1, "work_top", 2,
		"work_right", 3, "work_bottom", 4, "dpi", 1)), "one dot per inch is still a DPI")
	for Port in ["monitor", "work", "dpi"] {
		AssertEqual(0, _TPRB_Read(Map(Port, (*) => 0)), Port . " unknown")
		AssertEqual(0, _TPRB_Read(Map(Port, _TPRB_Throw)), Port . " refused")
	}
	for Missing in ["left", "top", "right", "bottom"] {
		Area := Map("left", 1, "top", 2, "right", 3, "bottom", 4)
		Area.Delete(Missing)
		AssertEqual(0, _TPRB_Read(Map("work", (*) => Area)), "a work area without its " . Missing)
	}
	for Dpi in [-1, "96", 96.0]
		AssertEqual(0, _TPRB_Read(Map("dpi", _TPRB_Answer.Bind(Dpi))), "« " . Dpi . " » is no DPI")
	Asked := []
	AssertEqual(0, _TooltipReadPositionReceipt(0, (Hwnd) => (Asked.Push(Hwnd), 71)))
	AssertEqual(0, Asked.Length, "no window, no question")
}
Test("tooltip position receipt: an incomplete native read is no receipt", _TPRB_AnIncompleteReadIsNoReceipt)

_TPRB_RealWindowIsRead() {
	Hwnd := A_ScriptHwnd
	Receipt := _TooltipReadPositionReceipt(Hwnd)
	Assert(Receipt is Map, "a real window has a receipt")
	MonitorGetWorkArea(MonitorGetPrimary(), &L, &Top, &R, &B)
	Primary := DllCall("User32\MonitorFromWindow", "Ptr", 0, "UInt", 1, "Ptr")
	Area := _TooltipNativeMonitorWorkArea(Primary)
	AssertEqual(_TTK_Join([L, Top, R, B]), _TTK_Join([Area["left"], Area["top"], Area["right"], Area["bottom"]]))
	AssertEqual(0, _TooltipNativeMonitorWorkArea(0), "no monitor, no area")
	AssertEqual(DllCall("User32\GetDpiForWindow", "Ptr", Hwnd, "UInt"), Receipt["dpi"])
	AssertEqual(DllCall("User32\MonitorFromWindow", "Ptr", Hwnd, "UInt", 2, "Ptr"), Receipt["monitor"])
	Assert(_TooltipNativeMonitorFromWindow(0) != 0, "a window on no monitor belongs to the nearest one")
}
Test("tooltip position receipt: a real window reads its monitor, work area and DPI", _TPRB_RealWindowIsRead)

_TPRB_ReuseNeedsAKnownControl() {
	Cache := () => Map("hwnd", 7, "control", 8, "tick", 1000, "environment", _TPRB_Receipt())
	Reuse := (Entry, Control := 8) => _TooltipPositionCacheCanReuse(Entry, 7, _TPRB_Receipt(), 1100, 100, Control)
	AssertTrue(Reuse(Cache()) == true)
	AssertTrue(Reuse(0) == false)
	for Key in ["hwnd", "tick", "environment", "control"] {
		Entry := Cache()
		Entry.Delete(Key)
		AssertTrue(!Reuse(Entry), "an entry without its " . Key)
	}
	Entry := Cache()
	Entry["control"] := 0
	AssertTrue(!Reuse(Entry, 0), "two unknown controls are not the same control")
	Entry.Delete("control")
	AssertTrue(!Reuse(Entry, 0))
	AssertTrue(!Reuse(Entry, 1))
}
Test("tooltip position receipt: a position is reused for a known control only", _TPRB_ReuseNeedsAKnownControl)

; GetMonitorInfo's work area: a MONITORINFO of 40 bytes, the rectangle at 20.
_TPRB_WorkAreaIsReadFromItsFields() {
	Answer := 1
	Read := (Function, KindA, Monitor, KindB, Info, *) => (
		AssertEqual("9 40", Monitor . " " . NumGet(Info, 0, "UInt")),
		NumPut("Int", 1, "Int", 2, "Int", 3, "Int", 4, "Int", -50, "Int", 60, "Int", 700, "Int", 800, Info, 4), Answer)
	_TTK_WithHooks(Map(DllCall, Read), Body)
	Body() {
		Area := _TooltipNativeMonitorWorkArea(9)
		AssertEqual("-50,60,700,800", _TTK_Join([Area["left"], Area["top"], Area["right"], Area["bottom"]]))
		Answer := 0
		AssertEqual(0, _TooltipNativeMonitorWorkArea(9))
	}
	_TTK_WithHooks(Map(DllCall, _TPRB_Throw), () => AssertEqual("0,0", _TooltipNativeMonitorFromWindow(5) . ","
		. _TooltipNativeWindowDpi(5), "a call Windows does not have is an unknown"))
}
Test("tooltip position receipt: the work area is read, not the whole monitor", _TPRB_WorkAreaIsReadFromItsFields)

; A fed position whose window can no longer be placed ages like a sample: two
; unreadable places are not an unmoved window.
_TPRB_UnplacedWindowAges() {
	Names := ["handle", "worker_hwnd", "worker_generation", "worker_process_handle", "follow_fn",
		"follow_generation", "open_process_fn", "start_deadline_fn"]
	Saved := Map()
	for Name in Names
		Saved[Name] := UIASWState.%Name%
	try {
		UIASWState.handle := {}, UIASWState.worker_hwnd := 4242, UIASWState.worker_generation := 7
		UIASWState.follow_fn := (Push) => true, UIASWState.follow_generation := 3
		Assert(UIASW_CaretFeed() != "", "a feed is live")
		AssertEqual("", TooltipRWindowOrigin(0x7FFFFFF1))
		AssertEqual(600, _TooltipPositionLifetime(Map("feed", UIASW_CaretFeed(), "origin", ""), 0x7FFFFFF1, 600))
		AssertEqual(600, _TooltipPositionLifetime(Map(), 0x7FFFFFF1, 600), "an entry without a feed is a sample")
	} finally {
		for Name in Names
			UIASWState.%Name% := Saved[Name]
	}
}
Test("tooltip position receipt: a fed position of an unreadable window ages", _TPRB_UnplacedWindowAges)
