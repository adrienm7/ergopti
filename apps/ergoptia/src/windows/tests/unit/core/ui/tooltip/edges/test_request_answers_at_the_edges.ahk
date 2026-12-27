; tests/unit/core/ui/tooltip/edges/test_request_answers_at_the_edges.ahk

; ==============================================================================
; MODULE: Tooltip Request Answers at the Edges Tests
; DESCRIPTION:
; What a request, a hide, a timer and a caret search answer where one input of
; many shows the rule: asked with nothing but a text, given up for each reason
; there is, called again from inside its own answer, or served by a Windows call
; that fails. What the module starts with is read while the script loads.
; ==============================================================================

#Requires AutoHotkey v2.0

global _TRAE_AtStart := _TTK_Join([_TooltipActiveSurface, _TooltipGeneration, _TooltipTimerGeneration,
	_TooltipPendingRequest, _TooltipRequestSerial, _TooltipPositionCache, _TooltipUiaProbePending, _TooltipRenderCount,
	_TooltipDequeueItems, _TooltipDequeueDeadlineTimer, _TooltipDequeueActive, _TooltipPositionRefinement,
	_TooltipPositionWarmStarted, _TooltipBorderGdiBusy, _TooltipBorderGdiCleanupDebt])
global _TRAE_Lifetimes := _TTK_Join([_TOOLTIP_TIMEOUT_DECREMENT_SEC, _TOOLTIP_TIMEOUT_FLOOR_SEC, _TOOLTIP_SAFETY_SEC])
global _TRAE_Waits := _TTK_Join([TOOLTIP_RENDER_DEBOUNCE_MS, _TOOLTIP_OWNER_RETRY_MS, TOOLTIP_POSITION_CACHE_MS,
	TOOLTIP_POSITION_WARM_PERIOD_MS, TOOLTIP_UIA_IDLE_REQUIRED_MS, TOOLTIP_UIA_HOSTILE_TTL_MS, _TOOLTIP_STATS_LOG_EVERY])

_TRAE_TheModuleStartsWithNothing() {
	AssertEqual("0,0,0,0,0,0,0,0,0,0,0,0,0,0,0", _TRAE_AtStart, "nothing shown, asked, known, waited for or owed")
	AssertEqual("0,0,0", _TRAE_Lifetimes, "no lifetime is invented before the shared ones are read")
	AssertEqual("1,25,600,300,200,30000,100", _TRAE_Waits, "drawn on the next turn, retried after 25 ms, a place kept"
		. " 0.6 s and sought every 0.3 s after 0.2 s without a key, a silent process left alone 30 s, one count in 100")
}
Test("tooltip requests: the module starts with nothing shown and its own waits", _TRAE_TheModuleStartsWithNothing)





; ======================================
; ======================================
; ======= 1/ Requests and hides ========
; ======================================
; ======================================

_TRAE_ATextAloneIsARequest(Timers) {
	AssertTrue(TooltipShow("one") == true)
	Request := _TooltipPendingRequest
	AssertEqual("one,0,1,0", _TTK_Join([Request.Items, Request.DurationSec, Request.ArmSafety, Request.CommitFn]),
		"no duration of its own, and the safety one")
	AssertEqual("-1,0", Timers[Timers.Length].Ms . "," . Timers[Timers.Length].Priority)
}
Test("tooltip requests: a text alone is a request with the safety deadline",
	() => _TTK_WithScreen(_TRAE_ATextAloneIsARequest))

_TRAE_ATextAloneIsDrawn(Log) {
	_TooltipShowNow("one")
	AssertEqual("plan 1,build,place 0,present", _TSFO_Steps(Log))
	Given := Log.Presented
	AssertEqual("1,-1,0,0,0", _TTK_Join([Given.ArmSafety, Given.Serial, Given.CommitFn, Given.PositionContext,
		Given.Plan.DeadlineItems.Length]), "it belongs to no request and has no deadline of its own")
}
Test("tooltip requests: a text alone is drawn without a request", _TSFO_WithRender(_TRAE_ATextAloneIsDrawn))

_TRAE_AHideWithoutAReason(Timers) {
	global _TooltipDequeueActive
	Said := []
	_TTK_WithHooks(Map(_TooltipReportDebug, (Text) => Said.Push(Text)), Body)
	Body() {
		_TREQ_Preview()
		_TooltipDequeueActive := true
		AssertTrue(TooltipHide() == false, "rows that leave one by one are not hidden by the way")
		_TooltipDequeueActive := false
		Surface := _TLSC_Show(["one"])
		AssertTrue(TooltipHide() == false)
		AssertEqual("KEPT: hide tag=? ignored — a prediction owns the surface.", _TTK_Join(Said))
		AssertTrue(_TooltipTimerHideOrRetry(100, Surface) == true, "its own timer ends a prediction")
		AssertEqual(0, _TooltipActiveSurface)
	}
}
Test("tooltip requests: a hide without a reason spares what has an owner",
	() => _TTK_WithScreen(_TRAE_AHideWithoutAReason))

; Runs a body where a hide is only recorded, as "reason force".
_TRAE_WithHides(Body) {
	Said := []
	return _TTK_WithHooks(Map(TooltipHide, (Tag, Force, *) => (Said.Push(Tag . " " . Force), true),
		_UiOracleReportError, (Text) => 0), () => Body.Call((Ask) => (Said.Length := 0, Ask.Call(), _TTK_Join(Said))))
}

_TRAE_EachRenderGivenUpNamesItsReason(Log) {
	Current := (Items) => true
	Late := { Text: "late", ExpireOriginTick: A_TickCount - 5, ExpireDurationMs: 5 }
	Show := () => _TooltipShowNow("one")
	_TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => Current(Items)),
		() => _TRAE_WithHides(Body))
	Body(Reason) {
		AssertEqual("Suspend 1", Reason(() => _TTK_WhileSuspended(() => TooltipShow("one"))))
		AssertEqual("Suspend 1", Reason(() => _TTK_WhileSuspended(Show)))
		AssertEqual("DeadlineExpiredBeforeBuild 1", Reason(() => _TooltipShowNow([Late])))
		Current := _TPRB_Throw
		AssertEqual("DecisionCheckFailBeforeBuild 1", Reason(Show))
		Current := (Items) => false
		AssertEqual("DecisionStaleBeforeBuild 1", Reason(Show))
		Current := (Items) => true
		Log.Build := _TPRB_Throw
		AssertEqual("BuildFail 1", Reason(Show))
		Log.Build := (Plan) => 0
		AssertEqual("NoRows 1", Reason(Show))
		Log.Build := (Plan) => _TSFO_Row(0)
		Log.Present := _TPRB_Throw
		AssertEqual("ShowFail 1", Reason(Show))
		Log.Present := () => false
		AssertEqual("StaleBeforeReveal 1", Reason(Show))
	}
}
Test("tooltip requests: each render given up clears the screen under its own reason",
	_TSFO_WithRender(_TRAE_EachRenderGivenUpNamesItsReason))

_TRAE_APlanThatFailsClearsTheScreen(Reason) {
	global _TooltipDequeueItems
	_TTK_WithHooks(Map(_TooltipLayoutPlan, _TPRB_Throw),
		() => AssertEqual("BuildFail 1", Reason(() => _TooltipShowNow("one")), "before any window is taken"))
	_TREQ_Preview()
	_TooltipDequeueItems := [{ ExpireOriginTick: A_TickCount - 5, ExpireDurationMs: 5 }]
	AssertEqual("PollEmpty 1", Reason(() => _TooltipDequeuePollFn()), "nor do rows that all expired leave it")
	_TooltipDequeueItems := ""
	AssertTrue(_TooltipDequeuePollFn() == false, "no list, no row to take out")
}
Test("tooltip requests: a plan that fails, or a stack that ends, clears the screen",
	() => _TTK_WithScreen((Timers) => _TRAE_WithHides(_TRAE_APlanThatFailsClearsTheScreen)))

_TRAE_Request() {
	global _TooltipPendingRequest
	return _TooltipPendingRequest := { Serial: 50, Items: [], DurationSec: 0, ArmSafety: true, OriginMs: 1, CommitFn: 0,
		QueuedWallMs: 990, Position: { Done: false, Anchor: 0 }, TimerFn: 0 }
}

_TRAE_AWaitingRequestIsMeasuredAndSettled(Lines) {
	Waited := [], Alone := []
	_TTK_WithHooks(Map(BootClockWallMs, () => 1000, _TooltipPreparePreviewPosition, (Request) => false,
		_TooltipShowNow, (*) => 0, HotPath_RecordLatency, (Label, Ms, *) => Waited.Push(Label . " " . Ms)),
		() => (_TRAE_Request(), _TooltipDeferredShowFn(50)))
	AssertEqual("Tooltip.RenderQueue 10", _TTK_Join(Waited), "asked at 990, drawn at 1000")
	AssertEqual(0, _TooltipPendingRequest)
	; Two requests are told apart by their address, read under the same turn that forgets one.
	_TTK_WithHooks(Map(_TooltipPreparePreviewPosition, _TPRB_Throw, ObjPtr, (Request) => (Alone.Push(A_IsCritical != 0), 1)),
		() => _TRAE_WithHides((Reason) => AssertEqual("DeferredPreviewFail 1",
			Reason(() => (_TRAE_Request(), _TooltipDeferredShowFn(50))))))
	AssertEqual("1,1", _TTK_Join(Alone), "no newer request can come between the look and the forgetting")
	AssertEqual(0, _TooltipPendingRequest)
}
Test("tooltip requests: a waiting request is timed from its asking, and settled in one turn",
	() => _TUBC_WithLog((Lines) => _TTK_WithScreen((Timers) => _TRAE_AWaitingRequestIsMeasuredAndSettled(Lines))))

_TRAE_ARecordWithoutListsIsTakenDown(Lines) {
	Content := _TBPO_Window("content")
	_TTK_WithGlobals(Map("_LOGGER_WARN_ENABLED", true), () => (
		_TooltipDisposeRetired({ Generation: 5, ContentHwnds: 0, Rows: [{ Gui: Content }], Border: 0 }),
		_TooltipDisposeRetired({ Generation: 6, ContentHwnds: [], Rows: 0, Border: 0 })))
	AssertEqual("1,0", Content.Destroyed . "," . _TUBC_CountLines(Lines, "Deferred tooltip teardown failed"),
		"a record without one of its lists still gives back the rest")
}
Test("tooltip requests: a record without a list is taken down all the same",
	() => _TUBC_WithLog(_TRAE_ARecordWithoutListsIsTakenDown))





; ===================================
; ===================================
; ======= 2/ The caret search =======
; ===================================
; ===================================

_TRAE_AnAnswerIsTakenOnce() {
	global _TooltipUiaHostileCache
	F := _TPR_Fixture()
	F.Owner.Begin()
	AssertTrue(F.Owner.Terminal("ok", 0, 0) == false)
	AssertTrue(F.Owner.Stopped == false, "an answer nobody asked for does not end the search")
	F.Idle := 200, F.Ready := true
	AssertTrue(F.Owner.Pump())
	Result := _TPR_Result(F), Inner := "none"
	Again := (This) => (Inner == "none" ? (Inner := "asked", Inner := F.Callback.Call("ok", F.Submitted, Result)) : 0, true)
	F.DefineProp("Decisions", { Get: Again })
	AssertTrue(F.Callback.Call("ok", F.Submitted, Result) == true)
	AssertEqual("0,1", Inner . "," . F.Moves, "an answer that comes back while it is taken is not taken twice")

	F := _TPR_Fixture()
	F.State.Context.Delete("ProcName")
	F.Idle := 200, F.Ready := true
	F.Owner.Pump()
	AssertTrue(F.Callback.Call("failed", F.Submitted, Map()) == false)
	AssertEqual(0, _TooltipUiaHostileCache.Count, "a failure without a process name blames nobody")
}
Test("tooltip requests: the answer of a caret search is taken once", () => _TTK_WithGlobals(
	Map("_TooltipUiaHostileCache", Map(), "TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), _TRAE_AnAnswerIsTakenOnce))

_TRAE_APreviewWaitsForItsOwnIdleTime() {
	F := _TPR_Fixture()
	Request := { Items: [], Serial: 30, TimerFn: 0, Position: { Done: false, Anchor: 0 } }
	Owner := TooltipPreviewPositionRequest(Request, () => F.State, (*) => 0, (*) => false, (*) => true, () => 150)
	AssertEqual(50, Owner.RemainingIdle(), "what is left of 200 ms for a user idle for 150")
}
Test("tooltip requests: a preview waits for what is left of the idle time given to it", () => _TTK_WithGlobals(
	Map("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), _TRAE_APreviewWaitsForItsOwnIdleTime))

_TRAE_AFailedReadIsNoPlace() {
	_TTK_WithHooks(Map(DllCall, _TPRB_Throw), () => AssertEqual(0, _TooltipNativeMonitorWorkArea(5),
		"a call Windows does not have is no work area"))
	Anywhere := (*) => Map("left", 1, "top", 2, "right", 3, "bottom", 4)
	AssertEqual(0, _TPRB_Read(Map("monitor", _TPRB_Throw, "work", Anywhere)), "nor is a window on no known monitor placed")
	_TTK_WithHooks(Map(UIASW_CaretFeed, () => "7:3", TooltipRWindowOrigin, (Hwnd) => "1,2"),
		() => AssertEqual(0x7FFFFFFF, _TooltipPositionLifetime(Map("feed", "7:3", "origin", "1,2"), 9, 600),
			"a place the live feed keeps up to date does not age"))
}
Test("tooltip requests: a place that cannot be read is none, and a fed one does not age", _TRAE_AFailedReadIsNoPlace)





; ===============================
; ===============================
; ======= 3/ GDI handles ========
; ===============================
; ===============================

_TRAE_AnOwedRegionIsKeptInOneTurn() {
	global _TooltipRegionCleanupDebt
	Seen := [], Owed := []
	Owed.DefineProp("Push", { Call: (This, Receipt) => Seen.Push(Receipt["region"] . (A_IsCritical != 0)) })
	_TooltipRegionCleanupDebt := [Map("region", 5)]
	_TooltipRegionDrainDebt({ DeleteRegion: (This, Region) => (_TooltipRegionCleanupDebt := Owed, false) })
	AssertEqual("51", _TTK_Join(Seen), "what Windows still refuses is owed again, with no other build between")
	_TooltipRegionCleanupDebt := [Map("region", 5)]
	try _TooltipRasterizeBorderRing(0, { W: 4, H: 4, Diam: 0 }, { DeleteRegion: (*) => false })
	catch Error as Err
		Said := Err.Message
	AssertEqual("Previous tooltip region cleanup is still pending", Said)
}
Test("tooltip requests: a region Windows keeps stays owed", () => _TTK_WithGlobals(
	Map("_TooltipRegionCleanupDebt", []), _TRAE_AnOwedRegionIsKeptInOneTurn))

; A cache that refuses to keep a font.
class _TRAE_FullCache extends Map {
	__Item[Key] {
		set => _TPRB_Throw()
	}
}

_TRAE_AFontThatIsNotKeptIsFreed() {
	Native := _TGOR_Native()
	AssertEqual("Error", _TTK_Thrown(() => _TooltipMeasureAcquireCachedFont(-16, "Family", _TRAE_FullCache(), Native)))
	AssertEqual("CreateFont:-16/Family/0 DeleteObject:301", Native.Log())
	Native := _TGOR_Native()
	AssertTrue(_TooltipMeasureGdiRelease(Map("uncached_font", 301), Native) == true)
	AssertEqual("DeleteObject:301", Native.Log(), "a font no one selected can go at once")
	try _TooltipMeasureAcquireCachedFont(-16, "Family", 0, Native)
	catch TypeError as Err
		Said := Err.Message
	AssertEqual("Tooltip measurement font cache must be a Map", Said)
}
Test("tooltip requests: a font that could not be kept is freed", () => _TTK_WithGlobals(
	Map("_TooltipMeasureGdiCleanupDebt", []), _TRAE_AFontThatIsNotKeptIsFreed))

_TRAE_TheScreenIsGivenBackToTheScreen() {
	Owners := []
	_TTK_WithHooks(Map(DllCall, (Function, Kind, Window, *) => (Owners.Push(Window), 1)),
		() => (_TooltipMeasureGdiNative.GetScreenDC(), _TooltipMeasureGdiNative.ReleaseScreenDC(9)))
	AssertEqual("0,0", _TTK_Join(Owners), "a drawing context goes back to the window it was taken from")
}
Test("tooltip requests: the screen's drawing context is given back to the screen", _TRAE_TheScreenIsGivenBackToTheScreen)

; LOGFONT: five numbers, then eight bytes. The panels paint an upright, plain text.
_TRAE_TextIsMeasuredInThePlainFont() {
	Read := (Bold*) => (Font := _TooltipMeasureGdiNative.CreateFont(-20, "Segoe UI", Bold*), Fields := _TRAE_FontFields(Font),
		_TooltipMeasureGdiNative.DeleteObject(Font), Fields)
	AssertEqual("-20,0,0,0,400,0,0,0,1,0,0,0,0", Read(), "regular unless asked, neither slanted, turned nor narrowed")
	AssertEqual("-20,0,0,0,700,0,0,0,1,0,0,0,0", Read(true))
	Answer := 1
	Draw := (Function, KindA, Dc, KindB, Text, KindC, Length, KindD, Rect, *) => (
		NumPut("Int", 10, "Int", 20, "Int", 110, "Int", 70, Rect), Answer)
	Size := Buffer(8, 0)
	_TTK_WithHooks(Map(DllCall, Draw), () => (
		AssertTrue(_TooltipMeasureGdiNative.MeasureText(5, "abc", Size) == true),
		Answer := 0, AssertTrue(_TooltipMeasureGdiNative.MeasureText(5, "abc", Size) == false)))
	AssertEqual("100,50", NumGet(Size, 0, "Int") . "," . NumGet(Size, 4, "Int"), "from side to side, wherever it lies")
}

_TRAE_FontFields(Font) {
	Record := Buffer(92, 0), Fields := []
	Assert(DllCall("Gdi32\GetObjectW", "Ptr", Font, "Int", 92, "Ptr", Record, "Int") != 0)
	loop 5
		Fields.Push(NumGet(Record, (A_Index - 1) * 4, "Int"))
	loop 8
		Fields.Push(NumGet(Record, 19 + A_Index, "UChar"))
	return _TTK_Join(Fields)
}
Test("tooltip requests: a text is measured in the plain font it is painted with", _TRAE_TextIsMeasuredInThePlainFont)
