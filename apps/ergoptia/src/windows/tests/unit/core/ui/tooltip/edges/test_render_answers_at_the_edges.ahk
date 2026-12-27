; tests/unit/core/ui/tooltip/edges/test_render_answers_at_the_edges.ahk

; ==============================================================================
; MODULE: Tooltip Render Answers at the Edges Tests
; DESCRIPTION:
; What the render helpers answer where only one input of many shows the rule: a
; render asked with nothing but its owner, the reason each abandoned stack is
; hidden for, a time compared with itself, a native call that says yes and does
; nothing, a window that fails while somebody still holds it.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the module starts with, read while the script loads: no test has run yet.
global _TREA_AtStart := _TTK_Join([TooltipBorderPoolStats.created, TooltipBorderPoolStats.reused,
	TooltipBorderPoolStats.destroyed, TooltipBorderPoolStats.pooled, TOOLTIP_BORDER_POOL_MAX, _TooltipLastAnnouncement])

_TREA_NothingIsPooledNorSaidAtStart() {
	AssertEqual("0,0,0,0,8,", _TREA_AtStart, "no border yet, room for eight, nothing said")
}
Test("tooltip edges: the module starts with an empty pool of eight and nothing said",
	_TREA_NothingIsPooledNorSaidAtStart)





; ===================================
; ===================================
; ======= 1/ Commit and hide ========
; ===================================
; ===================================

_TREA_ARenderWithoutARequest(Log) {
	global _TooltipRequestSerial, _TooltipPendingRequest, _TooltipDequeueItems, _TooltipDequeueActive
	_TooltipDequeueItems := [1], _TooltipDequeueActive := true
	_TooltipPendingRequest := { Serial: -1 }
	Bare := () => _TooltipPresentStack({ Type: "caret", X: 1, Y: 2, H: 3 }, _TSFO_Row(), false, [], 100)
	AssertTrue(Bare() == true, "a render of no request is not refused for it")
	AssertEqual("surface 1,generation 100/100,request 50 waiting,rows 1 active", _TREQ_State(),
		"it ends no request, and no deadline of the rows")
	_TooltipRequestSerial := 1, _TooltipPendingRequest := { Serial: 1 }
	AssertTrue(_TSFO_Commit(, Map("Serial", 1)) == true)
	AssertEqual("surface 1,generation 100/100,request 1,rows 1 active", _TREQ_State(), "the first request of all is ended")
}
Test("tooltip edges: a render asked without a request leaves the waiting one alone",
	_TSFO_WithCommit(_TREA_ARenderWithoutARequest))

_TREA_ARetriedCommitSaysWhy(Log) {
	try _TTK_WithHooks(Map(LLM_NavEventOwner_BeginSurfaceSwap, (*) => Map("retry", true),
		LLM_NavEventOwner_AbortSurfaceSwap, (*) => 0), () => _TSFO_Commit())
	catch TooltipNavOwnerRetryError as Err
		Said := Err.Message
	AssertEqual("Navigation repaint index changed before its fence.", Said)
}
Test("tooltip edges: a commit to try again says why", _TSFO_WithCommit(_TREA_ARetriedCommitSaysWhy))

; A clock only the steps move: each one takes its own number of milliseconds.
_TREA_EachStepHasItsOwnTime(Timers) {
	Clock := 1000, Marks := []
	Takes := (Ms) => (*) => (Clock += Ms * 1000, 0)
	Plan := { W: 90, H: 33, Signature: "One", BackColor: "112233", Controls: [] }
	Row := _TooltipReuseRow(_TBPO_Surface(), Plan)
	Row.Parked := true
	_TTK_WithHooks(Map(PerfClockTicks, () => Clock, _TooltipPlaceOnScreen, (*) => { X: 10, Y: 20 },
		_TooltipApplyPlanInPlace, Takes(5), _TooltipHideSurfaceObjects, Takes(3), _TooltipRevealPreparedSurfaces, Takes(7),
		_TooltipNoteRenderPresented, Takes(2), _TooltipNotifySurfacePresented, Takes(4), _TooltipAnnouncePresented, Takes(6),
		_LLM_TooltipScheduleMetricDrain, Takes(8), _TooltipQueueSurfaceDisposal, Takes(9)),
		() => AssertTrue(_TooltipPresentStack(0, Row, false, [], 100, , , , , &Marks) == true))
	Times := Map()
	for Mark in Marks
		Times[Mark.L] := Round(Mark.Ms)
	Shown := []
	for Step in ["in_place", "retire", "reveal_total", "accounting", "notify", "announce", "post_present", "dispose_schedule"]
		Shown.Push(Step . " " . Times[Step])
	AssertEqual("in_place 5,retire 3,reveal_total 7,accounting 2,notify 4,announce 6,post_present 8,dispose_schedule 9",
		_TTK_Join(Shown), "no step is charged with the time of the one before")
}
Test("tooltip edges: each step of a present is timed by itself",
	() => _TTK_WithScreen(_TREA_EachStepHasItsOwnTime, Map("_HOTPATH_QPC_FREQ", 1000000)))

_TREA_EachAbandonedStackNamesItsReason(Log) {
	Said := [], Current := (Items) => true
	Reason := () => (Said.Length := 0, AssertTrue(_TooltipDequeueRebuild([{ Text: "free" }], _TooltipGeneration,
		_TREQ_Preview()) == false), _TTK_Join(Said))
	_TTK_WithHooks(Map(TooltipHide, (Tag, Force, *) => (Said.Push(Tag . " " . Force), true),
		_UiOracleReportError, (Text) => 0, HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => Current(Items)), Body)
	Body() {
		Current := _TPRB_Throw
		AssertEqual("DequeueDecisionCheckFail 1", Reason())
		Current := (Items) => false
		AssertEqual("DequeueStaleBeforeBuild 1", Reason())
		Current := (Items) => true
		Log.Build := _TPRB_Throw
		AssertEqual("DequeueBuildFail 1", Reason())
		Log.Build := (Plan) => 0
		AssertEqual("DequeueNoRows 1", Reason())
		Log.Build := (Plan) => _TSFO_Row(0)
		Log.Present := _TPRB_Throw
		AssertEqual("DequeuePresentFail 1", Reason())
		Log.Present := () => false
		AssertEqual("DequeueStaleBeforeReveal 1", Reason())
	}
}
Test("tooltip edges: each stack given up is hidden at once, under its own reason",
	_TSFO_WithRebuild(_TREA_EachAbandonedStackNamesItsReason))

; The same text exactly at the end of its silence, and after a pause of the reader.
_TREA_TheSilenceEndsOnTime() {
	global _TooltipLastAnnouncement, _TooltipLastAnnouncementTick
	Reader := true
	Say := () => _TooltipAnnouncePresented([{ Text: "one" }], 0, () => Reader, (*) => 0, () => true)
	Spoken := 0
	; The silence is the time already gone, read again: equal unless a tick passes between the two.
	_TTK_WithHooks(Map(TimingsGet, (*) => A_TickCount - _TooltipLastAnnouncementTick), () => _TREA_Repeat(200, () => (
		_TooltipLastAnnouncement := "one", _TooltipLastAnnouncementTick := A_TickCount - 500, Spoken += Say() == "one")))
	Assert(Spoken > 0, "a text is said again as soon as its silence is over")
	Reader := false
	AssertEqual("", Say())
	AssertEqual("", _TooltipLastAnnouncement, "a reader that starts later has heard nothing")
}
Test("tooltip edges: a text can be said again at the end of its silence", () => _TTK_WithScreen(
	(Timers) => _TREA_TheSilenceEndsOnTime(), Map("_TooltipLastAnnouncement", "", "_TooltipLastAnnouncementTick", 0)))

_TREA_Repeat(Times, Body) {
	loop Times
		Body.Call()
}





; =====================================
; =====================================
; ======= 2/ Layout and measure =======
; =====================================
; =====================================

_TREA_TheNarrowestLabelIsDrawn() {
	Plan := _TTK_WithHooks(Map(_TooltipMeasureTextSize, (*) => { W: 1, H: 5 }),
		() => _TooltipLayoutPlan([{ Text: "a", TriggerLabel: "i" }]))
	AssertEqual("i,a", _TTK_Join([Plan.Controls[1].Text, Plan.Controls[2].Text]), "one unit wide, against the text")
	Built := 0
	_TTK_WithHooks(Map(_TooltipPrepareContent, _TPRB_Throw, _TooltipQueueSurfaceDisposal, (Surface) => Built := Surface),
		() => AssertThrows(() => _TooltipBuildGuiFromPlan(Plan)))
	AssertEqual(0, Built.Generation, "a window that could not be built belongs to no render")
	Built.Gui.Destroy()
}
Test("tooltip edges: a label one unit wide is drawn, and a failed window belongs to no render", () => _TTK_WithGlobals(
	Map("_TOOLTIP_LABEL_GAP", 0), _TREA_TheNarrowestLabelIsDrawn))

_TREA_AMeasureStopsAtItsFirstRefusal() {
	Cache := Map()
	Measure := (Refuse, Bold*) => (Native := _TGOR_Native(Refuse), S := _TooltipMeasureTextSize("abcdefghijklmnop", 12,
		Native, Cache, Bold*), S.W . "x" . S.H . " " . Native.Log())
	Name := _TOOLTIP_FONT_NAME
	AssertEqual("144x20 GetScreenDC:", Measure(Map("GetScreenDC", 0)), "without a screen nothing else is asked")
	AssertEqual("144x20 GetScreenDC: GetVerticalDpi:201 CreateFont:-16/" . Name . "/0 ReleaseScreenDC:201",
		Measure(Map("CreateFont", 0)), "a font that was not made is not selected")
	AssertEqual("144x20", StrSplit(Measure(Map()), " ")[1], "a measure that says yes and writes nothing is no measure")
	AssertEqual("-16|regular|" . Name, _TREA_Keys(Cache), "a text is regular unless it is said bold")
	Measure(Map("GetVerticalDpi", 1))
	AssertEqual("-16|regular|" . Name . " 0|regular|" . Name, _TREA_Keys(Cache), "one pixel an inch is a resolution")
}

_TREA_Keys(Values) {
	Keys := []
	for Key in Values
		Keys.Push(Key)
	return _TTK_Join(Keys, " ")
}
Test("tooltip edges: a measure stops at its first refusal", () => _TTK_WithGlobals(
	Map("_TooltipMeasureGdiCleanupDebt", []), _TREA_AMeasureStopsAtItsFirstRefusal))





; ============================
; ============================
; ======= 3/ The ring ========
; ============================
; ============================

_TREA_AClearMiddleStaysClear() {
	AssertEqual("..... ..... ..... ..... .....", _TBPO_Coloured(5, 5, 0, 0, 0x40404040),
		"the two sides of a middle row are colored only where the ring is")
}
Test("tooltip edges: a clear pixel at the side of a row stays clear", _TREA_AClearMiddleStaysClear)

_TREA_ABorderWithoutItsWindowIsSkipped() {
	global _TooltipBorderPool, _TooltipBorderPoolOrder
	Gone := _TBPO_Window("gone", 0, "small")
	Gone.DeleteProp("Hwnd")
	_TooltipBorderPool["small"] := [Gone], _TooltipBorderPoolOrder.Push(Gone)
	AssertEqual(0, _TooltipTakePooledBorder("small", 1, 2), "a window Windows destroyed is no border")
	AssertEqual(1, Gone.Destroyed)
}
Test("tooltip edges: a pooled border whose window cannot be read is skipped",
	() => _TBPO_With(_TREA_ABorderWithoutItsWindowIsSkipped))

_TREA_ThePoolIsEmptiedInOnePiece() {
	Seen := []
	TooltipBorderPoolStats.DefineProp("pooled", { Get: (This) => 0, Set: (This, Value) => Seen.Push(Value . (A_IsCritical != 0)) })
	try TooltipReleaseRenderResources()
	finally TooltipBorderPoolStats.DefineProp("pooled", { Value: 0 })
	AssertEqual("01", _TTK_Join(Seen), "no key can take a border while the pool is given up")
	AssertFalse(A_IsCritical)
}
Test("tooltip edges: the pool is emptied in one piece", () => _TBPO_With(_TREA_ThePoolIsEmptiedInOnePiece))

; The window under construction is held here, so only its own destruction ends it.
_TREA_AFailedBorderEndsItsWindow() {
	global _TooltipBorderGdiCleanupDebt
	Held := 0, Handle := 0
	Hold := (Hwnd) => (Handle := Hwnd, Held := GuiFromHwnd(Hwnd))
	Exists := () => DllCall("User32\IsWindow", "Ptr", Handle, "Int")
	_TTK_WithHooks(Map(_TooltipDisableDwmRounding, (Hwnd) => (Hold(Hwnd), _TPRB_Throw())),
		() => AssertThrows(() => _TooltipBuildBorder(1, 2, 40, 20)))
	Assert(Handle != 0 && IsObject(Held))
	AssertEqual(0, Exists(), "a border that could not be drawn")
	Handle := 0
	_TTK_WithHooks(Map(_TooltipDisableDwmRounding, Hold, _TooltipBorderGdiRelease,
		(Receipt, *) => (_TBPO_FreeBorder(Receipt), false)), () => AssertThrows(() => _TooltipBuildBorder(1, 2, 40, 20)))
	Assert(Handle != 0)
	AssertEqual(0, Exists(), "nor one whose handles Windows kept")
	_TooltipBorderGdiCleanupDebt := Map("bitmap", 0x7FFFFFF1)
	try _TooltipBuildBorder(1, 2, 40, 20)
	catch Error as Err
		Said := Err.Message
	AssertEqual("Previous tooltip border GDI cleanup is still pending", Said)
}
Test("tooltip edges: a border that fails leaves no window", () => _TBPO_With(() => _TTK_WithGlobals(
	Map("_TooltipBorderGdiBusy", false, "_TooltipBorderGdiCleanupDebt", 0, "_TOOLTIP_BORDER_ALPHA", 0.6,
		"_TOOLTIP_CORNER_RADIUS", 14), _TREA_AFailedBorderEndsItsWindow)))





; ============================
; ============================
; ======= 4/ The caret =======
; ============================
; ============================

_TREA_ANamelessProcessIsNotBlamed() {
	global _TooltipUiaProbePending, _TooltipUiaHostileCache
	Context := _TUBC_Context()
	Context.Delete("ProcName")
	_TooltipUiaProbePending := Context
	AssertTrue(_TooltipOnUiaBoundsTerminal("failed", Context, "") == false)
	AssertEqual(0, _TooltipUiaHostileCache.Count, "no name, no process to leave alone")
}
Test("tooltip edges: a probe that failed for a nameless process blames none",
	_TUBC_With(_TREA_ANamelessProcessIsNotBlamed))

; The idle time required is the one just measured: exactly enough, or more by the time it is compared.
_TREA_JustIdleEnoughIsEnough() {
	global _TooltipPositionCache, TOOLTIP_UIA_IDLE_REQUIRED_MS
	Probes := 0, Asked := 0
	Field := Map("Hwnd", 4321)
	_TTK_WithHooks(Map(CaretGetPos, (*) => false, WinExist, (*) => 4321,
		WinGetProcessName, (*) => (TOOLTIP_UIA_IDLE_REQUIRED_MS := A_TimeIdlePhysical, "ttk-desk.exe"),
		WIGetFocusedControlToken, () => 8, _TooltipReadPositionReceipt, (*) => _TPRB_Receipt(),
		_TooltipCurrentUiaContext, () => Field, _TooltipScheduleUiaBounds, (Context) => (Probes += Context == Field, true)),
		() => _TREA_Repeat(50, () => (_TooltipPositionCache := false, Asked += 1, _TooltipResolvePosition())))
	AssertEqual(Asked, Probes, "the caret is asked for each time, by a render that says nothing of it")
}
Test("tooltip edges: a user idle just long enough is asked about", _TUBC_With(_TREA_JustIdleEnoughIsEnough,
	Map("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200, "TOOLTIP_POSITION_CACHE_MS", 60000)))
