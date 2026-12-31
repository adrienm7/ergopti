; tests/unit/tray/test_notify_icon_worker_answers.ahk

; ==============================================================================
; MODULE: Notification Icon Worker Answers
; DESCRIPTION:
; What tray/adapters/notify_icon.ahk answers without painting or a shell: the
; worker's own statuses for a start, a second start and a stop, the counters and
; answers it reads back, the release of an icon handle, and the edges of the
; digit layout (exact fits, a gap of zero, sub-pixel ink, a shrunk font).
; ==============================================================================

#Requires AutoHotkey v2.0

global _NIW_ICON_ID := 0x5E1A





; =============================
; =============================
; ======= 1/ The worker =======
; =============================
; =============================

_NIW_WorkerStatusesAreTheWorkers() {
	global _NIW_ICON_ID
	AssertEqual(NOTIFY_ICON_WORKER_OK, NotifyIcon_WorkerStart(A_ScriptHwnd, _NIW_ICON_ID), "the worker starts")
	try {
		AssertEqual(NOTIFY_ICON_WORKER_ALREADY_STARTED, NotifyIcon_WorkerStart(A_ScriptHwnd, _NIW_ICON_ID),
			"a second start is told apart by the worker's own status")
		Stats := NotifyIcon_WorkerStats()
		for Field in ["published", "superseded", "failures", "lastOsError"]
			AssertTrue(Stats.HasOwnProp(Field) && Stats.%Field% is Integer, Field . " is read")
	} finally Stopped := NotifyIcon_WorkerStop(5000)
	AssertTrue(Stopped == NOTIFY_ICON_WORKER_OK || Stopped == NOTIFY_ICON_WORKER_STOP_TIMED_OUT,
		"the stop answers a worker status")
}
Test("notify icon worker: start, a second start and stop answer the worker's statuses",
	_NIW_WorkerStatusesAreTheWorkers)

; Runs Body while the worker export Name answers Answer(Args) instead of the DLL.
_NIW_WithExport(Name, Answer, Body) {
	Address := _NotifyIcon_WorkerExport(Name)
	return _MSC_Recorded(DllCall, Body, (Args) => Args[1] == Address ? Answer(Args) : 0)
}

_NIW_CountersAreReadInOrder() {
	Filled(Args) {
		NumPut("uint", 7, "uint", 8, "uint", 9, "uint", 10, Args[3])
		return { Value: 1 }
	}
	Stats := 0
	_NIW_WithExport("GetStats", Filled, () => Stats := NotifyIcon_WorkerStats())
	AssertEqual(7, Stats.published)
	AssertEqual(8, Stats.superseded)
	AssertEqual(9, Stats.failures)
	AssertEqual(10, Stats.lastOsError)
	Err := 0
	_NIW_WithExport("GetStats", (Args) => { Value: -2 }, () => Err := _MWT_Thrown(NotifyIcon_WorkerStats))
	AssertTrue(Err is Error)
	AssertEqual("The notification icon worker refused its counters", Err.Message)
	AssertEqual(-2, Err.Extra, "the refusal keeps the worker's status")
	AssertEqual("NotifyIcon_WorkerStats", Err.What)
}
Test("notify icon worker: the counters are read in their order, a refusal keeps its status",
	_NIW_CountersAreReadInOrder)

_NIW_AnswersAreTheWorkers() {
	for Name, Call in Map("Show", () => NotifyIcon_WorkerShow(0x1234, "tip"), "Hide", NotifyIcon_WorkerHide,
			"Reset", NotifyIcon_WorkerReset) {
		for Status in [1, -2] {
			Result := { Value: "" }
			_NIW_WithExport(Name, ((Answer, Args) => { Value: Answer }).Bind(Status),
				((Fn, Into) => Into.Value := Fn()).Bind(Call, Result))
			AssertEqual(Status == 1, Result.Value, Name . " is true only for the worker's OK")
		}
	}
	Asked := []
	_NIW_WithExport("Show", (Args) => (Asked.Push(Args), { Value: 1 }), () => NotifyIcon_WorkerShow(0x1234, "tip"))
	AssertEqual(0x1234, Asked[1][3], "the icon is handed over")
	AssertEqual("tip", Asked[1][5], "with its tip")
	Asked := []
	Answer := 0
	_NIW_WithExport("Stop", (Args) => (Asked.Push(Args), { Value: -5 }), () => Answer := NotifyIcon_WorkerStop(321))
	AssertEqual(-5, Answer, "the stop answers the worker's own status")
	AssertEqual(321, Asked[1][3], "with the time it may wait")
	Asked := []
	_NIW_WithExport("Start", (Args) => (Asked.Push(Args), { Value: 1 }), () => Answer := NotifyIcon_WorkerStart(77, 88))
	AssertEqual(1, Answer)
	AssertEqual(77, Asked[1][3], "the window the icon belongs to")
	AssertEqual(88, Asked[1][5], "and its id")
}
Test("notify icon worker: show, hide, reset, stop and start answer what the worker answers",
	_NIW_AnswersAreTheWorkers)

_NIW_CallsKeepTheWorkersSignature() {
	Ask := (Name, Status, Types, Body) => _NEC_With([{ Is: _NIW_Export(Name), Types: Types, Give: (*) => Status }], Body)
	for Call in [["Start", "ptr,uint,int", () => NotifyIcon_WorkerStart(77, 88)],
			["Show", "ptr,wstr,int", () => NotifyIcon_WorkerShow(0x1234, "tip")], ["Hide", "int", NotifyIcon_WorkerHide],
			["Reset", "int", NotifyIcon_WorkerReset], ["Stop", "uint,int", () => NotifyIcon_WorkerStop(321)],
			["GetStats", "ptr,int", NotifyIcon_WorkerStats]] {
		Outcome := Ask(Call[1], 1, Call[2], Call[3])
		AssertEqual(0, Outcome.Err, Call[1])
		AssertEqual("", _NIL_Join(Outcome.Faults), Call[1] . " is called with the worker's own signature")
	}
	Outcome := Ask("Stop", -5, "uint,int", () => NotifyIcon_WorkerStop(1))
	AssertEqual(NOTIFY_ICON_WORKER_STOP_TIMED_OUT, Outcome.Value, "a worker still waiting for Explorer is told apart")
}
_NIW_Export(Name) {
	return { Name: Name, Address: _NotifyIcon_WorkerExport(Name) }
}
Test("notify icon worker: each call keeps the worker's signature, a late stop is told apart",
	_NIW_CallsKeepTheWorkersSignature)

_NIW_IconHandlesAreReleased() {
	AssertTrue(NotifyIcon_DestroyIcon(0), "no handle, nothing to release")
	Icon := DllCall("User32\CopyIcon", "Ptr", DllCall("User32\LoadIconW", "Ptr", 0, "Ptr", 32512, "Ptr"), "Ptr")
	AssertTrue(Icon != 0, "setup: an icon of this process")
	AssertTrue(NotifyIcon_DestroyIcon(Icon), "an owned icon is released")
	AssertFalse(NotifyIcon_DestroyIcon(Icon), "a released icon is not released twice")
}
Test("notify icon worker: an icon handle is released once", _NIW_IconHandlesAreReleased)





; ===============================
; ===============================
; ======= 2/ Layout edges =======
; ===============================
; ===============================

_NIW_FitEdges() {
	Fit := NotifyIcon_FitText(1, 10, 0.5, 0.5)
	AssertEqual(0.5, Fit.scaleX, "an available width below one pixel is still a width")
	Fit := NotifyIcon_FitText(49, 10, 1, 1 / 49)
	AssertEqual(10, Fit.px, "a text narrowed exactly to the narrowest scale keeps its font size exactly")
	Err := _MWT_Thrown(() => NotifyIcon_FitText(1, 10, 0, 0.5))
	AssertTrue(Err is ValueError)
	AssertEqual("Invalid icon text fit", Err.Message)
	AssertEqual("NotifyIcon_FitText", Err.What)
	AssertEqual("10 0 0.5", Err.Extra)
}
Test("notify icon layout edges: a fit takes any positive width and names a refused one", _NIW_FitEdges)

_NIW_DigitEdges() {
	Row := NotifyIcon_DigitLayout([8], 0, 8, 16, 8, 0.5)
	AssertEqual(8, Row.widths[1], "a digit that fits exactly keeps its width")
	Row := NotifyIcon_DigitLayout([4, 4], 0.5, 8, 16, 14, 0.5)
	AssertEqual(2, Row.widths.Length, "a half-pixel gap is a gap")
	Row := NotifyIcon_DigitLayout([0.5], 0, 8, 16, 14, 0.5)
	AssertEqual(1, Row.widths[1], "sub-pixel ink keeps one column")
	Row := NotifyIcon_DigitLayout([10, 10, 10], 1, 10, 16, 8, 0.5)
	AssertEqual(4, Row.height, "a font shrunk to fit lowers the digits' band")
	Row := NotifyIcon_DigitLayout([20, 20], 0, 9, 32, 30, 0.5)
	AssertEqual(8, Row.height, "a narrowed row keeps its snapped height")
	AssertEqual(13, Row.widths[1], "and narrows its digits by the height's own scale too")
	; Three hair-thin digits keep a column each, so this row never fits: the
	; narrowing stops after its forty rounds instead of shrinking the wide digit on.
	Row := NotifyIcon_DigitLayout([10, 0.01, 0.01, 0.01], 0, 10, 64, 10, 0.05)
	AssertEqual(5, Row.widths[1], "a row that never fits stops narrowing after forty rounds")
	for Bad in [[[0], 1, 8], [[1], -1, 8], [[1], 1, 0]] {
		Err := _MWT_Thrown(NotifyIcon_DigitLayout.Bind(Bad[1], Bad[2], Bad[3], 16, 14, 0.5))
		AssertTrue(Err is ValueError, "refused measures " . A_Index)
		AssertEqual(A_Index == 1 ? "An icon digit without ink" : "Invalid icon digit measures", Err.Message)
		AssertEqual("NotifyIcon_DigitLayout", Err.What)
	}
}
Test("notify icon layout edges: exact fits, thin ink, shrunk fonts and refused measures", _NIW_DigitEdges)

_NIW_MissingLibrary() {
	PlatformChildExpect("notify_icon.ahk", "missing", "OSError 126", "OSError 126", "Error The native DLL lacks ErgoptiTrayIcon_Hide",
		"found 6", "found 6")
}
Test("notify icon worker: a missing DLL or export is named, and asked again", _NIW_MissingLibrary)
