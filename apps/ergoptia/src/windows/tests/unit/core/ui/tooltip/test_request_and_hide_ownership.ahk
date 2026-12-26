; tests/unit/core/ui/tooltip/test_request_and_hide_ownership.ahk

; ==============================================================================
; MODULE: Tooltip Request and Hide Ownership Tests
; DESCRIPTION:
; A preview is asked for on one key, drawn a moment later, and removed by a
; timer, a poll, a newer word or a pause. These tests give each of them a stale
; or an exact owner and check which one may act, what state it leaves, and which
; timers it arms or stops. Nothing is drawn and no timer runs.
; ==============================================================================

#Requires AutoHotkey v2.0

; The shared state of the engine as one comparable text.
_TREQ_State() {
	global _TooltipActiveSurface, _TooltipGeneration, _TooltipTimerGeneration, _TooltipPendingRequest
	global _TooltipRequestSerial, _TooltipDequeueItems, _TooltipDequeueActive, _TooltipDequeueDeadlineTimer
	return _TTK_Join(["surface " . _TREQ_Held(_TooltipActiveSurface), "generation " . _TooltipGeneration . "/"
		. _TooltipTimerGeneration, "request " . _TooltipRequestSerial . (IsObject(_TooltipPendingRequest) ? " waiting"
			: _TooltipPendingRequest == 0 ? "" : " ?"),
		"rows " . _TREQ_Held(_TooltipDequeueItems) . (_TooltipDequeueActive ? " active" : "")
			. (IsObject(_TooltipDequeueDeadlineTimer) ? " exact" : _TooltipDequeueDeadlineTimer == 0 ? "" : " ?")])
}

; 1 for an owner, 0 for none; anything else is no state of the engine.
_TREQ_Held(Value) {
	return IsObject(Value) ? 1 : Value == 0 ? 0 : "?"
}

; A preview on screen, drawn by the current render.
_TREQ_Preview() {
	global _TooltipActiveSurface
	return _TooltipActiveSurface := _TLSC_Surface()
}





; =============================
; =============================
; ======= 1/ Requesting =======
; =============================
; =============================

_TREQ_RequestIsQueued(Timers) {
	global _TooltipPendingRequest, _TooltipPositionRefinement
	Items := [{ Text: "one" }]
	Cancelled := []
	_TooltipPositionRefinement := { Cancel: (This, Resume) => Cancelled.Push(Resume) }
	Before := A_TickCount
	AssertTrue(TooltipShow(Items) == true)
	First := _TooltipPendingRequest
	Assert(First.Items == Items)
	AssertEqual("0,1,0,51,0,0", _TTK_Join([First.DurationSec, First.ArmSafety, First.CommitFn, First.Serial,
		First.Position.Done, First.Position.Anchor]))
	Assert(First.OriginMs >= Before && First.OriginMs <= A_TickCount, "a row's deadline runs from the request")
	Assert(Abs(BootClockWallMs() - First.QueuedWallMs) < 60000)
	AssertEqual("0", _TTK_Join(Cancelled), "the previous search for a caret ends, without a render of its own")
	AssertEqual("surface 0,generation 100/100,request 51 waiting,rows 0", _TREQ_State())
	AssertEqual("-9,0", Timers[1].Ms . "," . Timers[1].Priority)
	Assert(Timers[1].Fn == First.TimerFn)
	Commit := (*) => 0
	AssertTrue(TooltipShow(Items, 2, false, Commit, -1) == true)
	Second := _TooltipPendingRequest
	AssertEqual("2,0,52", _TTK_Join([Second.DurationSec, Second.ArmSafety, Second.Serial]))
	Assert(Second.CommitFn == Commit)
	AssertEqual("3,0,-9,-1", _TTK_Join([Timers.Length, Timers[2].Ms, Timers[3].Ms, Timers[3].Priority]),
		"the newer request stops the older one's timer")
	Assert(Timers[2].Fn == First.TimerFn && Timers[3].Fn == Second.TimerFn)
	AssertFalse(A_IsCritical)
}
Test("tooltip request: the newest request waits alone for its render", () => _TTK_WithScreen(_TREQ_RequestIsQueued,
	Map("TOOLTIP_RENDER_DEBOUNCE_MS", 9)))

_TREQ_RequestIsRefused(Timers) {
	global _TooltipActiveSurface, _TooltipDequeueActive
	Commit := (*) => 0
	Surface := _TREQ_Preview()
	AssertTrue(_TTK_WhileSuspended(() => TooltipShow("one", 0, true, Commit)) == false)
	Assert(_TooltipActiveSurface == Surface, "a paused prediction only waits")
	_TooltipDequeueActive := true
	AssertTrue(_TTK_WhileSuspended(() => TooltipShow("one")) == false)
	AssertEqual("surface 0,generation 101/101,request 51,rows 0", _TREQ_State(), "a paused preview leaves nothing on screen")
	Barrier := (Body) => _TTK_WithHooks(Map(LLM_NavEventOwner_LifecycleBarrierActive, () => true), Body)
	AssertTrue(Barrier(() => TooltipShow("one", 0, true, Commit)) == false)
	AssertEqual("surface 0,generation 101/101,request 51,rows 0", _TREQ_State())
	AssertTrue(Barrier(() => TooltipShow("one")) == true, "the navigation owner's pause concerns predictions only")
	_TLSC_Show(["one"])
	AssertTrue(TooltipShow("one") == false, "a prediction on screen is not covered by a preview")
	AssertEqual("surface 1,generation 101/101,request 52 waiting,rows 0", _TREQ_State())
	AssertTrue(TooltipShow("one", 0, true, Commit) == true, "but by the next prediction")
}
Test("tooltip request: a pause, a fence or a prediction refuses it", () => _TTK_WithScreen(_TREQ_RequestIsRefused))

_TREQ_CancelDropsOnlyAPreview(Timers) {
	global _TooltipPendingRequest, _TooltipPositionRefinement
	AssertTrue(TooltipCancelPendingRequest() == false)
	Timer := (*) => 0
	Owned := _TooltipPendingRequest := { CommitFn: (*) => 0, TimerFn: Timer }
	AssertTrue(TooltipCancelPendingRequest() == false)
	Assert(_TooltipPendingRequest == Owned, "a prediction's own request is left alone")
	AssertEqual(0, Timers.Length)
	_TREQ_Preview()
	Cancelled := []
	_TooltipPositionRefinement := { Cancel: (This, Resume) => Cancelled.Push(Resume) }
	_TooltipPendingRequest := { CommitFn: 0, TimerFn: Timer }
	AssertTrue(TooltipCancelPendingRequest() == true)
	AssertEqual("surface 1,generation 100/100,request 51,rows 0", _TREQ_State(), "a render already started loses its serial")
	AssertEqual("0", _TTK_Periods(Timers, Timer))
	AssertEqual("0,0", _TTK_Join(Cancelled) . "," . _TooltipPositionRefinement)
	_TooltipDisarmRequest(0), _TooltipDisarmRequest({}), _TooltipDisarmRequest({ TimerFn: 0 })
	AssertEqual(1, Timers.Length)
}
Test("tooltip request: a dropped word drops its waiting preview", () => _TTK_WithScreen(_TREQ_CancelDropsOnlyAPreview))

_TREQ_Request(Changes := Map()) {
	Request := { Items: [{ Text: "one" }], DurationSec: 2, ArmSafety: false, CommitFn: 0, OriginMs: 777, Serial: 50,
		Position: { Done: true, Anchor: "anchor" }, TimerFn: (*) => 0 }
	for Name, Value in Changes
		Request.%Name% := Value
	return Request
}

_TREQ_DeferredRender(Timers) {
	global _TooltipPendingRequest, _TooltipActiveSurface, _TooltipDequeueActive
	Shown := []
	Waits := false, Current := true, Fail := false
	Show := (Args*) => (Shown.Push(Args), Fail ? _TPRB_Throw() : 0)
	_TTK_WithHooks(Map(_TooltipShowNow, Show, _TooltipPreparePreviewPosition, (Request) => Waits,
		_TooltipPreparedPositionStillCurrent, (Context) => Current), Body)
	Body() {
		_TooltipDeferredShowFn(50)
		AssertEqual(0, Shown.Length, "nothing waits")
		Request := _TooltipPendingRequest := _TREQ_Request()
		_TooltipDeferredShowFn(49)
		Assert(_TooltipPendingRequest == Request && Shown.Length == 0, "the timer of an older request")
		_TooltipDeferredShowFn(50)
		AssertEqual("2,0,777,50,0,anchor,0", _TTK_Join([Shown[1][2], Shown[1][3], Shown[1][4], Shown[1][5], Shown[1][6],
			Shown[1][7], Shown[1][8]]), "drawn exactly as requested")
		Assert(Shown[1][1] == Request.Items)
		AssertEqual(0, _TooltipPendingRequest, "its turn is over")

		_TooltipPendingRequest := _TREQ_Request(Map("Position", { Done: true, Anchor: 0, Context: "context" }))
		_TooltipDeferredShowFn(50)
		AssertEqual("context", Shown[2][8])
		Waits := true
		Request := _TooltipPendingRequest := _TREQ_Request()
		_TooltipDeferredShowFn(50)
		Assert(_TooltipPendingRequest == Request, "a preview that waits for its caret stays queued")
		Waits := false
		_TTK_WhileSuspended(() => _TooltipDeferredShowFn(50))
		AssertEqual(0, _TooltipPendingRequest)
		Current := false
		_TooltipPendingRequest := _TREQ_Request()
		_TooltipDeferredShowFn(50)
		AssertEqual("2,0", Shown.Length . "," . _TooltipPendingRequest, "its caret belongs to another field now")
		Current := true

		; A newer request that arrives during the render keeps its turn.
		Newer := _TREQ_Request(Map("Serial", 51))
		_TooltipPendingRequest := _TREQ_Request(Map("Items", [1]))
		Waits := false
		Shown.DefineProp("Push", { Call: (This, Args) => _TooltipPendingRequest := Newer })
		_TooltipDeferredShowFn(50)
		Assert(_TooltipPendingRequest == Newer)
		Shown.DeleteProp("Push")

		_TREQ_Preview()
		_TooltipDequeueActive := true
		Fail := true
		_TooltipPendingRequest := _TREQ_Request()
		_TooltipDeferredShowFn(50)
		AssertEqual("0,0", _TooltipActiveSurface . "," . _TooltipPendingRequest, "a failed render leaves nothing on screen")
	}
}
Test("tooltip request: the deferred render takes exactly its own request", () => _TUBC_WithLog((Lines) => (
	_TTK_WithScreen(_TREQ_DeferredRender),
	AssertEqual(1, _TUBC_CountLines(Lines, "Deferred preview failed: injected native failure.")))))





; =========================
; =========================
; ======= 2/ Hiding =======
; =========================
; =========================

_TREQ_HideRefusesAStaleOwner(Timers) {
	global _TooltipActiveSurface, _TooltipPendingRequest, _TooltipDequeueActive
	Surface := _TREQ_Preview()
	Before := _TREQ_State()
	Refused := (Why, Args*) => (AssertTrue(TooltipHide(Args*) == false, Why), AssertEqual(Before, _TREQ_State(), Why))
	Refused("an older request", "Tag", true, unset, unset, 49)
	Refused("an older render", "Tag", true, 99)
	Refused("another surface", "Tag", true, unset, Surface.Clone())
	Refused("no surface", "Tag", true, unset, 0)
	Refused("the surface of an older render", "Tag", true, 99, Surface)
	Bare := _TooltipActiveSurface := _TLSC_Surface()
	Bare.DeleteProp("Generation")
	Refused("a surface without a render", "Tag", true, 100, Bare)
	_TooltipActiveSurface := 0
	Before := _TREQ_State()
	Refused("a surface already gone", "Tag", true, unset, Surface)
	_TREQ_Preview()
	_TooltipDequeueActive := true
	Before := _TREQ_State()
	Refused("rows that leave on their own", "Tag")
	_TooltipDequeueActive := false
	_TooltipPendingRequest := { TimerFn: 0 }
	Before := _TREQ_State()
	Refused("a newer preview waits to replace it", "TimerFn", true, unset, _TooltipActiveSurface)
	_TooltipPendingRequest := 0
	_TLSC_Show(["one"])
	Before := _TREQ_State()
	Refused("a prediction is not a preview's to hide", "ResetBuf", true)
	AssertEqual(0, Timers.Length)
}
Test("tooltip hide: a stale owner hides nothing", () => _TTK_WithScreen(_TREQ_HideRefusesAStaleOwner))

_TREQ_HideByItsOwner(Timers) {
	global _TooltipGeneration, _TooltipRequestSerial, _TooltipDequeueActive, _TooltipActiveSurface
	Hides := (Args*) => (AssertTrue(TooltipHide(Args*) == true), AssertEqual(0, _TooltipActiveSurface))
	_TREQ_Preview(), Hides()
	Surface := _TREQ_Preview(), Hides("Tag", true, _TooltipGeneration, Surface)
	Surface := _TREQ_Preview(), Hides("Tag", true, unset, Surface, _TooltipRequestSerial)
	_TREQ_Preview(), Hides("Tag", true, _TooltipGeneration)
	_TREQ_Preview(), Hides("Tag", true, unset, unset, -1)
	_TREQ_Preview(), _TooltipDequeueActive := true, Hides("Tag", true)
	for Tag in ["LLM", "Suspend", "TimerFn"]
		_TLSC_Show(["one"]), Hides(Tag, true)
	_TLSC_ShowLoading(), Hides("ResetBuf", true)
	Hides()
}
Test("tooltip hide: its owner, the user, a pause and the timer hide it", () => _TTK_WithScreen(_TREQ_HideByItsOwner))

_TREQ_HideEndsEverything(Timers) {
	global _TooltipPendingRequest, _TooltipDequeueItems, _TooltipDequeueActive, _TooltipDequeueDeadlineTimer
	global _TooltipPositionRefinement
	RequestTimer := (*) => 0, ExactTimer := (*) => 0
	_TooltipPendingRequest := { TimerFn: RequestTimer }, _TooltipDequeueItems := [1], _TooltipDequeueActive := true
	_TooltipDequeueDeadlineTimer := ExactTimer
	Cancelled := [], Hidden := [], Emitted := [], Record := { Name: "shown" }
	_TooltipPositionRefinement := { Cancel: (This, Resume) => Cancelled.Push(Resume) }
	Surface := _TREQ_Preview()
	_TTK_WithHooks(Map(_TooltipHideSurfaceObjects, (S) => Hidden.Push(S),
		HotstringPrefixWatcherClearVisibleDecisions, (Emit) => (Emitted.Push(Emit), Record),
		HotstringPrefixWatcherEmitDismissedRecord, (R) => Emitted.Push(R == Record ? "record" : "?")),
		() => AssertTrue(TooltipHide("Tag", true) == true))
	AssertEqual("surface 0,generation 101/101,request 51,rows 0", _TREQ_State())
	Assert(Hidden.Length == 1 && Hidden[1] == Surface)
	AssertEqual("0,record", _TTK_Join(Emitted), "the dismissal is told once the pixels are gone")
	AssertEqual("0", _TTK_Join(Cancelled))
	AssertEqual("0|0|0|-1", _TTK_Join([_TTK_Periods(Timers, RequestTimer), _TTK_Periods(Timers, ExactTimer),
		_TTK_Periods(Timers, _TooltipTimerFn), _TTK_Periods(Timers, _LLM_TooltipDrainMetricQueue)], "|"))
	AssertEqual(5, Timers.Length, "and the surface is destroyed on another turn")
	AssertEqual(-1, Timers[5].Ms)
	AssertFalse(A_IsCritical)
	Emitted.Length := 0
	_TREQ_Preview()
	_TTK_WithHooks(Map(HotstringPrefixWatcherClearVisibleDecisions, (Emit) => "",
		HotstringPrefixWatcherEmitDismissedRecord, (R) => Emitted.Push(1)), () => TooltipHide("Tag", true))
	AssertEqual(0, Emitted.Length, "nothing was shown, nothing is dismissed")
	Life := _TLSC_Show(["one"]).LlmPresented.Lifecycle
	TooltipHide("LLM", true)
	AssertEqual("dismissed", Life.Outcome, "a prediction hidden is a prediction dismissed")
}
Test("tooltip hide: it ends the request, the row deadlines and the search", () => _TTK_WithScreen(_TREQ_HideEndsEverything))

_TREQ_HideAndTheNavigationOwner(Timers) {
	global _TooltipActiveSurface
	Surface := _TREQ_Preview()
	Before := _TREQ_State()
	Hide := (Hooks) => _TTK_WithHooks(Hooks, () => TooltipHide("Tag", true))
	AssertTrue(Hide(Map(LLM_NavEventOwner_BeginSurfaceSwap, (*) => false)) == false)
	AssertEqual(Before, _TREQ_State(), "without its fence the surface stays")
	Swaps := []
	AssertTrue(Hide(Map(LLM_NavEventOwner_BeginSurfaceSwap, (Old, New) => (Swaps.Push(Old == Surface, New), Map("n", 1)),
		LLM_NavEventOwner_CommitSurfaceSwap, (Swap) => (Swaps.Push(Swap["n"]), false),
		LLM_NavEventOwner_AbortSurfaceSwap, (Swap) => Swaps.Push("abort"))) == false, "an owner that did not follow is told")
	AssertEqual("1,0,1", _TTK_Join(Swaps))
	AssertEqual(0, _TooltipActiveSurface, "but the pixels are gone")
	_TREQ_Preview()
	Swaps := []
	AssertEqual("Error", _TTK_Thrown(() => Hide(Map(LLM_NavEventOwner_BeginSurfaceSwap, (*) => Map("n", 2),
		_TooltipCancelPositionRefinement, _TPRB_Throw,
		LLM_NavEventOwner_AbortSurfaceSwap, (Swap) => Swaps.Push(Swap["n"])))))
	AssertEqual("2", _TTK_Join(Swaps), "a fence left open is closed")
	AssertFalse(A_IsCritical)
}
Test("tooltip hide: the navigation owner is fenced around it", () => _TTK_WithScreen(_TREQ_HideAndTheNavigationOwner))

_TREQ_HideIsTraced(Lines) {
	_TTK_WithScreen((Timers) => (_TREQ_Preview(), TooltipHide("Quiet", true),
		_TLSC_Show(["one"]), TooltipHide("ResetBuf", true), TooltipHide("LLM"),
		_TLSC_ShowLoading(), TooltipHide("Tag", true)), Map("_LOGGER_DEBUG_ENABLED", true))
	AssertEqual(0, _TUBC_CountLines(Lines, "tag=Quiet"), "a preview's hide is not worth a line")
	AssertEqual(1, _TUBC_CountLines(Lines, "KEPT: hide tag=ResetBuf ignored — a prediction owns the surface."))
	AssertEqual(1, _TUBC_CountLines(Lines, "KEPT:"), "a hide that was done is not also kept")
	AssertEqual(1, _TUBC_CountLines(Lines, "HIDE tag=LLM force=false (was visible=true loading=false)."))
	AssertEqual(1, _TUBC_CountLines(Lines, "HIDE tag=Tag force=true (was visible=false loading=true)."))
}
Test("tooltip hide: a prediction's hide is traced, kept or done", () => _TUBC_WithLog(_TREQ_HideIsTraced))

_TREQ_TraceLeavesTheTransaction(Lines) {
	_TTK_WithScreen(Body, Map("_LOGGER_DEBUG_ENABLED", true))
	Body(Timers) {
		Critical("On")
		try _TooltipReportDebug("said later")
		finally Critical("Off")
		AssertEqual("0,1,-1", _TTK_Join([_TUBC_CountLines(Lines, "said later"), Timers.Length, Timers[1].Ms]))
		Timers[1].Fn.Call()
		AssertEqual(1, _TUBC_CountLines(Lines, "said later"))
	}
}
Test("tooltip hide: its trace is written outside the transaction", () => _TUBC_WithLog(_TREQ_TraceLeavesTheTransaction))

_TREQ_OracleFailuresAreLogged(Lines) {
	_TTK_WithScreen((Timers) => (_TREQ_Preview(), _TTK_WithHooks(Map(HotstringPrefixWatcherClearVisibleDecisions,
		_TPRB_Throw), () => AssertTrue(TooltipHide("Tag", true) == true)),
		; The first failure met the hide's own transaction: its line waits for a free turn.
		AssertEqual(0, Lines.Length), _TREQ_RunReports(Timers),
		_TREQ_Preview(), _TTK_WithHooks(Map(HotstringPrefixWatcherClearVisibleDecisions, (*) => {},
			HotstringPrefixWatcherEmitDismissedRecord, _TPRB_Throw),
			() => AssertTrue(TooltipHide("Tag", true) == true))))
	AssertEqual(1, _TUBC_CountLines(Lines, "Visible-decision clear failed: injected native failure"))
	AssertEqual(1, _TUBC_CountLines(Lines, "Visible-decision dismissal failed: injected native failure"))
}

; Runs the first deferred error report among the recorded timers.
_TREQ_RunReports(Timers) {
	AssertEqual(-1, Timers[1].Ms)
	Timers[1].Fn.Call()
}
Test("tooltip hide: a watcher that fails does not keep the tooltip", () => _TUBC_WithLog(_TREQ_OracleFailuresAreLogged))

_TREQ_TokenIsTheVisibleSurface(Timers) {
	global _TooltipGeneration, _TooltipActiveSurface
	AssertTrue(TooltipSurfaceTokenIsCurrent(0) == false)
	Surface := _TREQ_Preview()
	AssertTrue(TooltipSurfaceTokenIsCurrent(Surface) == true)
	AssertTrue(!TooltipSurfaceTokenIsCurrent(Surface.Clone()))
	_TooltipGeneration += 1
	AssertTrue(!TooltipSurfaceTokenIsCurrent(Surface), "a newer render began")
	_TooltipActiveSurface := 0
	AssertTrue(!TooltipSurfaceTokenIsCurrent(Surface))
	AssertTrue(TooltipIsVisible() == false)
}
Test("tooltip hide: a token names the surface on screen", () => _TTK_WithScreen(_TREQ_TokenIsTheVisibleSurface))





; ==================================
; ==================================
; ======= 3/ Timers and poll =======
; ==================================
; ==================================

_TREQ_AutoHide(Timers) {
	global _TooltipActiveSurface, _TooltipTimerGeneration, _TooltipPendingRequest, _TooltipDequeueActive
	_TooltipDequeueActive := true
	Surface := _TREQ_Preview()
	_TooltipTimerGeneration := 99
	_TooltipTimerFn()
	Assert(_TooltipActiveSurface == Surface, "the timer of an older render")
	AssertEqual(0, Timers.Length)
	_TooltipTimerGeneration := 100
	_TooltipPendingRequest := { TimerFn: 0 }
	_TooltipTimerFn()
	Assert(_TooltipActiveSurface == Surface)
	AssertEqual("1,-33", Timers.Length . "," . Timers[1].Ms, "refused while a newer preview waits: asked again")
	_TooltipPendingRequest := 0
	AssertTrue(Timers[1].Fn.Call() == true)
	AssertEqual(0, _TooltipActiveSurface)
	Count := Timers.Length
	AssertTrue(_TooltipTimerHideOrRetry(100, Surface) == false, "a surface already gone is not retried")
	Asked := []
	Later := (Fn, Ms) => Asked.Push(Ms)
	Surface := _TREQ_Preview()
	AssertTrue(_TooltipScheduleTimerRetry(99, Surface, Later) == false)
	AssertTrue(_TooltipScheduleTimerRetry(101, Surface, Later) == true)
	AssertTrue(_TTK_WhileSuspended(() => _TooltipTimerHideOrRetry(101, Surface, Later)) == true)
	Assert(_TooltipActiveSurface == Surface, "a pause keeps the obligation")
	AssertEqual("-33,-33", _TTK_Join(Asked))
	AssertEqual(Count, Timers.Length)
	AssertFalse(A_IsCritical)
}
Test("tooltip timers: the auto-hide keeps trying for its own surface only", () => _TTK_WithScreen(_TREQ_AutoHide,
	Map("_TOOLTIP_OWNER_RETRY_MS", 33)))

_TREQ_ExactRowDeadline(Timers) {
	global _TooltipDequeueDeadlineTimer, _TooltipPendingRequest
	Polled := []
	_TTK_WithHooks(Map(_TooltipDequeuePollFn, (G, S) => Polled.Push(G . " " . (S == Surface))), Body)
	Surface := 0
	Body() {
		Surface := _TREQ_Preview()
		Mine := _TooltipDequeueDeadlineTimer := (*) => 0
		_TTK_WhileSuspended(() => _TooltipDequeueDeadlineFn(100, Surface))
		_TooltipDequeueDeadlineFn(99, Surface)
		_TooltipDequeueDeadlineFn(100, Surface.Clone())
		Assert(_TooltipDequeueDeadlineTimer == Mine, "the timer of a newer render is not touched")
		AssertEqual("0,0", Polled.Length . "," . Timers.Length)
		_TooltipPendingRequest := { TimerFn: 0 }
		_TooltipDequeueDeadlineFn(100, Surface)
		AssertEqual("0,1,-33", _TTK_Join([Polled.Length, Timers.Length, Timers[1].Ms]))
		Assert(Timers[1].Fn == _TooltipDequeueDeadlineTimer && Timers[1].Fn != Mine, "armed again while a newer one waits")
		_TooltipPendingRequest := 0
		Timers[1].Fn.Call()
		AssertEqual("100 1", _TTK_Join(Polled))
		AssertEqual(0, _TooltipDequeueDeadlineTimer)
	}
}
Test("tooltip timers: a row's exact deadline polls its own surface", () => _TTK_WithScreen(_TREQ_ExactRowDeadline,
	Map("_TOOLTIP_OWNER_RETRY_MS", 33)))

_TREQ_PollInputs(Timers) {
	global _TooltipDequeueItems, _TooltipActiveSurface, _TooltipPendingRequest, _TooltipTimerGeneration
	global _TooltipDequeueActive
	_TooltipDequeueActive := true
	Rebuilt := []
	Late := { Text: "late", DurationSec: 1, ExpireOriginTick: A_TickCount - 50, ExpireDurationMs: 50 }
	Timed := { Text: "timed", DurationSec: 2, ExpireOriginTick: A_TickCount, ExpireDurationMs: 60000 }
	Free := { Text: "free", DurationSec: 0, ExpireOriginTick: A_TickCount, ExpireDurationMs: 0 }
	_TTK_WithHooks(Map(_TooltipDequeueRebuild, (Args*) => Rebuilt.Push(Args)), Body)
	Body() {
		AssertTrue(!_TooltipDequeuePollFn(), "nothing on screen")
		Surface := _TREQ_Preview()
		AssertTrue(!_TooltipDequeuePollFn(), "no row has a deadline")
		_TooltipDequeueItems := [Late, Timed, Free]
		AssertTrue(!_TTK_WhileSuspended(() => _TooltipDequeuePollFn()))
		AssertTrue(!_TooltipDequeuePollFn(99, Surface))
		AssertTrue(!_TooltipDequeuePollFn(100, Surface.Clone()))
		_TooltipPendingRequest := { TimerFn: 0 }
		AssertTrue(!_TooltipDequeuePollFn(), "a newer preview waits")
		_TooltipPendingRequest := 0
		_TooltipTimerGeneration := 99
		AssertTrue(!_TooltipDequeuePollFn())
		_TooltipTimerGeneration := 100
		AssertEqual(0, Rebuilt.Length)

		AssertTrue(_TooltipDequeuePollFn() == true)
		AssertEqual("1,2,timed,0,60000,free,2", _TTK_Join([Rebuilt.Length, Rebuilt[1][1].Length, Rebuilt[1][1][1].Text,
			Rebuilt[1][1][1].DurationSec, Rebuilt[1][1][1].ExpireDurationMs, Rebuilt[1][1][2].Text, Timed.DurationSec]),
			"the others are drawn again with the deadline they had")
		Assert(Rebuilt[1][2] == 100 && Rebuilt[1][3] == Surface)
		_TooltipDequeueItems := [Timed, Free]
		AssertTrue(!_TooltipDequeuePollFn(), "none is late")
		AssertEqual(1, Rebuilt.Length)
		_TooltipDequeueItems := [{ Text: "brief", ExpireOriginTick: A_TickCount - 1, ExpireDurationMs: 1 }, Timed]
		_TooltipDequeuePollFn()
		AssertEqual("2,1", Rebuilt.Length . "," . Rebuilt[2][1].Length, "a row of one millisecond leaves too")
		Rebuilt.Pop()
		_TooltipDequeueItems := [Late]
		AssertTrue(_TooltipDequeuePollFn(100, Surface) == true)
		AssertEqual("1,0", Rebuilt.Length . "," . _TooltipActiveSurface, "the last row takes the tooltip with it")
	}
}
Test("tooltip timers: the poll draws again without the rows that expired", () => _TTK_WithScreen(_TREQ_PollInputs))

_TREQ_PollIsArmed(Timers) {
	_TTK_WithHooks(Map(TimingsGet, (Section, Key) => Section . "." . Key), TooltipDequeueInit)
	AssertEqual("tooltip.dequeue_poll_ms", _TTK_Periods(Timers, _TooltipDequeuePollFn))
	AssertEqual(1, Timers.Length)
}
Test("tooltip timers: the poll runs at its shared period", () => _TTK_WithScreen(_TREQ_PollIsArmed))





; =========================
; =========================
; ======= 4/ Styles =======
; =========================
; =========================

; The tooltip's own name of each shared style, both sides written by hand.
_TREQ_StylesAreRefreshed() {
	global
	local Pairs := Map("FONT_NAME", "FONT_NAME", "FONT_SIZE", "FONT_SIZE_MAIN", "PADDING_X", "PAD_X",
		"PADDING_Y", "PAD_Y", "OFFSET_BELOW", "OFFSET_BELOW", "OFFSET_RIGHT", "OFFSET_RIGHT",
		"WINDOW_OFFSET_Y", "WINDOW_OFFSET_Y", "SCREEN_MARGIN", "SCREEN_MARGIN", "LOADING_TEXT_HEX", "LOADING_TEXT_HEX",
		"TEXT_HEX", "TEXT_HEX", "DEFAULT_BG_HEX", "BG_HEX", "SEP_COLOR_HEX", "SEP_COLOR_HEX",
		"DIM_COLOR_HEX", "DIM_COLOR_HEX", "BORDER_COLOR_HEX", "BORDER_COLOR_HEX", "BORDER_ALPHA", "BORDER_ALPHA",
		"BORDER_THICKNESS", "BORDER_THICKNESS", "CORNER_RADIUS", "CORNER_RADIUS", "LABEL_FONT_SIZE", "FONT_SIZE_HINT",
		"LABEL_GAP", "LABEL_GAP", "LABEL_COLOR_HEX", "LABEL_COLOR_HEX", "GLYPH_BADGE_HEX", "GLYPH_BADGE_HEX",
		"GLYPH_BADGE_PAD_X", "GLYPH_BADGE_PAD_X", "GLYPH_BADGE_PAD_Y", "GLYPH_BADGE_PAD_Y",
		"GLYPH_BADGE_GAP", "GLYPH_BADGE_GAP", "HINT_COLOR_HEX", "HINT_COLOR_HEX", "INFO_COLOR_HEX", "INFO_COLOR_HEX",
		"INFO_FONT_SIZE", "FONT_SIZE_INFO", "LINE_SPACING", "LINE_SPACING", "HINT_SPACING", "HINT_SPACING",
		"LIGHTNESS", "TINT_LIGHTNESS", "SATURATION", "TINT_SATURATION", "MAX_CARET_HEIGHT_PX", "MAX_CARET_HEIGHT_PX",
		"WINDOW_BOTTOM_INSET_PX", "WINDOW_BOTTOM_INSET_PX", "TIMEOUT_DECREMENT_SEC", "TIMEOUT_DECREMENT_SEC",
		"TIMEOUT_FLOOR_SEC", "TIMEOUT_FLOOR_SEC", "SAFETY_SEC", "TOOLTIP_SAFETY_SEC")
	local Values := Map(), Mine, Shared
	for Mine, Shared in Pairs {
		Values["_TOOLTIP_" . Mine] := "stale"
		Values["UI_" . Shared] := "value of " . Shared
	}
	AssertEqual(72, Values.Count, "every pair has two names of its own")
	Check() {
		local Mine, Shared, Name
		Tooltip_UpdateStyles()
		for Mine, Shared in Pairs {
			Name := "_TOOLTIP_" . Mine
			AssertEqual("value of " . Shared, _TREQ_Global(Name), Name)
		}
	}
	_TTK_WithGlobals(Values, Check)
}

_TREQ_Global(Name) {
	global
	return %Name%
}
Test("tooltip styles: every style follows its shared value", _TREQ_StylesAreRefreshed)
