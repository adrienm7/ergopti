; tests/unit/core/ui/tooltip/test_present_commit_order.ahk

; ==============================================================================
; MODULE: Tooltip Present and Commit Order Tests
; DESCRIPTION:
; A render is planned, built, placed and committed; anything may change between
; two of these steps. These tests stop the render at each step with a changed
; owner, a stale word or an expired row, and check that the visible surface is
; left alone, that the candidate is given back, and, when it does commit, the
; order of the window calls, the timers armed and the state published.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Before the build =======
; ===================================
; ===================================

; Runs Body(Log) with planning, building, placing and presenting recorded.
; Log.Answers replaces what a step does: Build, Place, Present.
_TSFO_WithRender(Body, More := Map()) {
	return () => _TTK_WithScreen(Run, More)
	Run(Timers) {
		Log := { Steps: [], Presented: 0, Timers: Timers, Released: [],
			Build: (Plan) => { Gui: { Hwnd: 0 }, W: 40, H: 20, Signature: Plan.Signature },
			Place: () => { Type: "caret", X: 1, Y: 2, H: 3 }, Present: () => true }
		_TTK_WithHooks(Map(
			_TooltipLayoutPlan, (Items) => (Log.Steps.Push("plan " . Items.Length), { Signature: "shape", W: 40, H: 20,
				BackColor: "242424", Controls: [] }),
			_TooltipBuildGuiFromPlan, (Plan) => (Log.Steps.Push("build"), Log.Build.Call(Plan)),
			_TooltipResolvePosition, (Defer := false) => (Log.Steps.Push("place " . Defer), Log.Place.Call()),
			_TooltipReleaseCandidateRow, (Row, Generation) => Log.Released.Push(Generation),
			_TooltipPresentStack, _TTK_PresentHook((Args) => (Log.Steps.Push("present"), Log.Presented := Args,
				Log.Present.Call()))), () => Body.Call(Log))
	}
}

_TSFO_Steps(Log) {
	Steps := _TTK_Join(Log.Steps)
	Log.Steps.Length := 0
	return Steps
}

_TSFO_PlainRender(Log) {
	global _TooltipDequeueItems, _TooltipDequeueActive, _TooltipDequeueDeadlineTimer
	ExactTimer := (*) => 0
	_TooltipDequeueItems := [1], _TooltipDequeueActive := true, _TooltipDequeueDeadlineTimer := ExactTimer
	_TooltipShowNow("one", 1, false, 5000, 50)
	AssertEqual("plan 1,build,place 0,present", _TSFO_Steps(Log))
	Given := Log.Presented
	AssertEqual("one,1,", _TTK_Join([Given.Items[1].Text, Given.Items[1].DurationSec, Given.Items[1].ColorHex]),
		"a text is one row")
	AssertEqual("1,2,3,0,101,0,50,0,0", _TTK_Join([Given.Pos.X, Given.Pos.Y, Given.Pos.H, Given.ArmSafety,
		Given.Generation, Given.ClearDequeue, Given.Serial, Given.CommitFn, Given.PositionContext]))
	AssertEqual("5000,800", Given.Plan.DeadlineItems[1].ExpireOriginTick . ","
		. Given.Plan.DeadlineItems[1].ExpireDurationMs, "its lifetime runs from the request")
	AssertEqual("surface 0,generation 101/101,request 50,rows 0", _TREQ_State(), "the previous rows' deadlines are over")
	AssertEqual("0|0", _TTK_Periods(Log.Timers, ExactTimer) . "|" . _TTK_Periods(Log.Timers, _TooltipTimerFn))

	Item := { Text: "alone" }
	Before := A_TickCount
	_TooltipShowNow(Item, 3, , , , , { Type: "caret", X: 1, Y: 2, H: 3 }, "context")
	AssertEqual("plan 1,build,present", _TSFO_Steps(Log), "a place already known is not sought")
	Given := Log.Presented
	Assert(Given.Items[1] == Item && Given.Items.Length == 1)
	AssertEqual("1,-1,context", _TTK_Join([Given.ArmSafety, Given.Serial, Given.PositionContext]))
	Origin := Given.Plan.DeadlineItems[1].ExpireOriginTick
	Assert(Origin >= Before && Origin <= A_TickCount, "without a request the lifetime runs from now")
}
Test("tooltip present: a text or a row is planned, built, placed and presented",
	_TSFO_WithRender(_TSFO_PlainRender, Map("_TOOLTIP_TIMEOUT_DECREMENT_SEC", 0.2, "_TOOLTIP_TIMEOUT_FLOOR_SEC", 0.05)))

_TSFO_PreparedAnchorObject(Log) {
	Anchor := { Type: "caret", X: 9, Y: 8, H: 7 }
	_TooltipShowNow([{ Text: "a", PreviewStartedWallMs: 1 }], , , , , , Anchor)
	AssertEqual("plan 1,build,present", _TSFO_Steps(Log))
	Assert(Log.Presented.Pos == Anchor)
	_TooltipShowNow([{ Text: "a", PreviewStartedWallMs: 1 }])
	AssertEqual("plan 1,build,place 1,present", _TSFO_Steps(Log), "a preview never asks the worker while it renders")
}
Test("tooltip present: a preview uses the anchor prepared for it", _TSFO_WithRender(_TSFO_PreparedAnchorObject))

_TSFO_Refusals(Log) {
	global _TooltipActiveSurface, _TooltipRequestSerial, _TooltipDequeueActive
	Commit := (*) => 0
	Refuse := (Body, Why) => (_TooltipDequeueActive := true, AssertTrue(!Body.Call(), Why), Nothing(Why),
		_TooltipDequeueActive := false)
	Late := { Text: "late", ExpireOriginTick: A_TickCount - 9, ExpireDurationMs: 9 }
	Surface := _TREQ_Preview()
	Nothing := (Why) => AssertEqual("", _TSFO_Steps(Log), Why)
	Refuse(() => _TTK_WhileSuspended(() => _TooltipShowNow("one", , , , , Commit)), "paused")
	Assert(_TooltipActiveSurface == Surface)
	Refuse(() => _TTK_WithHooks(Map(LLM_NavEventOwner_LifecycleBarrierActive, () => true),
		() => _TooltipShowNow("one", , , , , Commit)), "fenced")
	AssertEqual("surface 1,generation 100/100,request 50,rows 0", _TREQ_State())
	_TooltipShowNow("one", , , , 49), Nothing("an older request")
	AssertEqual("surface 1,generation 100/100,request 50,rows 0", _TREQ_State())
	Refuse(() => _TTK_WhileSuspended(() => _TooltipShowNow("one")), "paused preview")
	AssertEqual(0, _TooltipActiveSurface, "a paused preview clears the screen")
	Surface := _TREQ_Preview()
	Refuse(() => _TooltipShowNow([Late]), "its row expired while it waited")
	AssertEqual(0, _TooltipActiveSurface)
	_TREQ_Preview()
	Refuse(() => _TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => false),
		() => _TooltipShowNow("one")), "its word moved on")
	AssertEqual(0, _TooltipActiveSurface)
	Prediction := _TLSC_Show(["one"])
	_TooltipShowNow("one"), Nothing("a prediction owns the screen")
	Assert(_TooltipActiveSurface == Prediction)

	_TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => false),
		() => _TooltipShowNow([Late, { Text: "x" }], , , , , Commit))
	AssertEqual("plan 2,build,place 0,present", _TSFO_Steps(Log), "a prediction's rows are its own, not the watcher's")
	AssertEqual("0,1", Log.Presented.Items.Length . "," . Log.Presented.ClearDequeue)
	Assert(Log.Presented.CommitFn == Commit)
	_TooltipActiveSurface := 0
	_TooltipShowNow([Late, { Text: "x" }])
	AssertEqual("plan 1,build,place 0,present", _TSFO_Steps(Log), "only the expired row is left out")
}
Test("tooltip present: a render without a right to the screen builds nothing", _TSFO_WithRender(_TSFO_Refusals))

_TSFO_AFailedCheckHides(Lines) {
	_TSFO_WithRender(Body).Call()
	Body(Log) {
		global _TooltipDequeueActive
		_TREQ_Preview()
		_TooltipDequeueActive := true
		_TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, _TPRB_Throw), () => _TooltipShowNow("one"))
		AssertEqual("", _TSFO_Steps(Log))
		AssertEqual(0, _TooltipActiveSurface)
	}
	AssertEqual(1, _TUBC_CountLines(Lines, "Visible-decision freshness check failed: injected native failure"))
}
Test("tooltip present: a check that fails is logged and clears the screen", () => _TUBC_WithLog(_TSFO_AFailedCheckHides))

_TSFO_LostDuringBuild(Log) {
	global _TooltipActiveSurface, _TooltipGeneration, _TooltipRequestSerial
	Surface := _TREQ_Preview()
	Row := { Gui: { Hwnd: 0 }, W: 40, H: 20, Signature: "shape" }
	Kept := (Expected, Why) => (AssertEqual(Expected, _TSFO_Steps(Log), Why), Assert(_TooltipActiveSurface == Surface, Why),
		AssertEqual(1, Log.Released.Length, Why . ": the candidate is given back"), Log.Released.Length := 0)
	Log.Build := (Plan) => (_TooltipGeneration += 1, Row)
	_TooltipShowNow("one"), Kept("plan 1,build", "a newer render began")
	Log.Build := (Plan) => (_TooltipRequestSerial += 1, Row)
	_TooltipShowNow("one", , , , _TooltipRequestSerial), Kept("plan 1,build", "a newer request came")
	Log.Build := (Plan) => Row
	Anchor := { Type: "caret", X: 1, Y: 2, H: 3 }
	Log.Place := () => (_TooltipGeneration += 1, Anchor)
	_TooltipShowNow("one"), Kept("plan 1,build,place 0", "a newer render began while placing")
	Log.Place := () => (_TooltipRequestSerial += 1, Anchor)
	_TooltipShowNow("one", , , , _TooltipRequestSerial), Kept("plan 1,build,place 0", "a newer request came while placing")

	Log.Build := (Plan) => 0
	_TooltipShowNow("one")
	AssertEqual("plan 1,build,0", _TSFO_Steps(Log) . "," . _TooltipActiveSurface, "no window, no tooltip")
	_TREQ_Preview()
	Log.Build := _TPRB_Throw
	_TooltipShowNow("one")
	AssertEqual("plan 1,build,0", _TSFO_Steps(Log) . "," . _TooltipActiveSurface)
}
Test("tooltip present: a render overtaken while it builds gives its window back", _TSFO_WithRender(_TSFO_LostDuringBuild))

_TSFO_PresentAnswers(Log) {
	global _TooltipActiveSurface
	Log.Place := () => { Type: "caret", X: 1, Y: 2, H: 3 }
	Show := (Present) => (Log.Present := Present, S := _TREQ_Preview(), Answer := _TooltipShowNow("one"),
		AssertTrue(!Answer), _TooltipActiveSurface == S)
	AssertTrue(Show(() => true))
	AssertTrue(!Show(() => false), "a refused commit leaves no stale preview")
	AssertTrue(!Show(_TPRB_Throw))
	AssertTrue(Show(() => _TLAC_Throw(TooltipNavOwnerRetryError)), "a navigation in progress keeps its surface")
	AssertTrue(Show(() => _TLAC_Throw(TooltipLlmStaleRenderError)))
}
Test("tooltip present: a refused commit clears the screen, a retried one does not",
	_TSFO_WithRender(_TSFO_PresentAnswers))

_TSFO_WindowsAreReused(Log) {
	global _TooltipParkedSurface, _TooltipActiveSurface
	Visible := _TooltipActiveSurface := _TBPO_Surface()
	Visible.Rows[1].Signature := "shape"
	_TooltipShowNow("one")
	AssertEqual("plan 1,place 0,present", _TSFO_Steps(Log), "the same shape needs no window")
	Assert(Log.Presented.Row.ReuseFrom == Visible && !Log.Presented.Row.HasOwnProp("Parked"))
	Visible.Rows[1].Signature := "another"
	Parked := _TooltipParkedSurface := _TBPO_Surface()
	Parked.Rows[1].Signature := "shape"
	_TooltipShowNow("one")
	AssertEqual("plan 1,place 0,present", _TSFO_Steps(Log))
	Assert(Log.Presented.Row.ReuseFrom == Parked && Log.Presented.Row.Parked == true, "the hidden one is taken")
	AssertEqual(0, _TooltipParkedSurface)
	Visible.Rows[1].Signature := "shape"
	_TooltipParkedSurface := Parked
	_TooltipShowNow("one", , , , , (*) => 0)
	AssertEqual("plan 1,build,place 0,present", _TSFO_Steps(Log), "a prediction's panel always has its own window")
	Assert(_TooltipParkedSurface == Parked)
	Visible.Rows[1].Signature := "another"
	_TTK_WithHooks(Map(_TooltipReuseRow, _TPRB_Throw), () => _TooltipShowNow("one"))
	AssertEqual("plan 1", _TSFO_Steps(Log))
	Assert(_TooltipParkedSurface == Parked, "a parked window is not lost with its row")
}
Test("tooltip present: a window of the same shape is reused, visible or parked", _TSFO_WithRender(_TSFO_WindowsAreReused))





; =============================
; =============================
; ======= 2/ The commit =======
; =============================
; =============================

; Runs Body(Log) with each window call recorded in order. A candidate row is
; prepared, shaped and bordered before the commit; the reveal is the last step.
_TSFO_WithCommit(Body, More := Map()) {
	return () => _TBPO_With(() => _TTK_WithScreen(Run, More))
	Run(Timers) {
		Log := { Steps: [], Timers: Timers, Reports: [], Disposed: 0, InPlace: false, Reveal: () => 0, Border: () => { Hwnd: 502, Name: "border" },
			Current: (Items) => true, Publish: (Items) => true }
		Step := (Text, Answer := 0) => (Log.Steps.Push(Text), Answer)
		_TTK_WithHooks(Map(
			_TooltipPlaceOnScreen, (Anchor, W, H) => Step("place " . W . "x" . H, { X: 10, Y: 20 }),
			_TooltipPositionPreparedContent, (Row, X, Y) => Step("content " . X . "," . Y),
			_TooltipApplyStackedCorners, (Row) => Step("corners"),
			_TooltipBuildBorder, (X, Y, W, H, *) => (Step("border " . X . "," . Y . " " . W . "x" . H), Log.Border.Call()),
			_TooltipApplyPlanInPlace, (Row, Border, X, Y) => Step("in place " . X . "," . Y, Log.InPlace),
			_TooltipHideSurfaceObjects, (Surface) => Step("hide " . _TSFO_Name(Surface)),
			_TooltipRevealPreparedSurfaces, (Surface, *) => (Step("reveal"), Log.Reveal.Call()),
			HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => Log.Current.Call(Items),
			HotstringPrefixWatcherPublishVisibleDecisions, (Items) => (Step("publish " . Items.Length), Log.Publish.Call(Items)),
			HotstringPrefixWatcherOnSurfacePresented, (Items, Surface) => Step("told"),
			_TooltipAnnouncePresented, (Items, Surface) => Step("announce"),
			_TooltipQueueSurfaceDisposal, (Surface) => (Log.Disposed := Surface, Step("dispose " . _TSFO_Name(Surface))),
			_UiOracleReportError, (Text) => Log.Reports.Push(Text),
			_TooltipNoteRenderPresented, () => Step("counted")), () => Body.Call(Log))
	}
}

_TSFO_Name(Surface) {
	return !IsObject(Surface) ? "nothing" : Surface.HasOwnProp("Name") ? Surface.Name : "candidate"
}

_TSFO_Row(Hwnd := 501) {
	return { Gui: { Hwnd: Hwnd }, W: 40, H: 20 }
}

_TSFO_Commit(Row := 0, More := Map()) {
	Given := Map("Items", [], "Safety", true, "Generation", 100, "Clear", false, "Serial", -1, "Plan", 0, "Commit", 0,
		"Context", 0)
	for Name, Value in More
		Given[Name] := Value
	return _TooltipPresentStack({ Type: "caret", X: 1, Y: 2, H: 3 }, IsObject(Row) ? Row : _TSFO_Row(), Given["Safety"],
		Given["Items"], Given["Generation"], Given["Clear"], Given["Serial"], Given["Plan"], Given["Commit"], , Given["Context"])
}

_TSFO_NewWindowCommit(Log) {
	global _TooltipActiveSurface, _TooltipPendingRequest, _TooltipTimerGeneration, _TooltipDequeueItems
	global _TooltipDequeueActive
	Old := _TREQ_Preview()
	Old.Name := "old"
	Items := [{ Text: "one" }]
	_TooltipPendingRequest := { Serial: 50 }
	_TooltipTimerGeneration := 99
	_TooltipDequeueItems := [1]
	AssertTrue(_TSFO_Commit(, Map("Items", Items, "Serial", 50)) == true)
	AssertEqual("place 40x20,content 10,20,corners,border 10,20 40x20,hide old,reveal,publish 1,counted,told,announce,dispose old",
		_TSFO_Steps(Log), "all is ready while hidden, then the old goes and the new comes")
	Surface := _TooltipActiveSurface
	AssertEqual("10,20,3,501,502,100,0,1", _TTK_Join([Surface.Pos.X, Surface.Pos.Y, Surface.Anchor.H, Surface.ContentHwnds[1],
		Surface.BorderHwnds[1], Surface.Generation, Surface.LlmPresented, Surface.Rows.Length]))
	AssertEqual("-1", _TTK_Periods(Log.Timers, _LLM_TooltipDrainMetricQueue), "the metrics follow on another turn")
	Assert(Surface.DecisionItems == Items)
	AssertEqual("surface 1,generation 100/100,request 50,rows 1", _TREQ_State(), "its own request is over")
	AssertEqual("-3000", _TTK_Periods(Log.Timers, _TooltipTimerFn), "a preview without a duration has the safety one")

	_TooltipPendingRequest := { Serial: 51 }
	_TooltipActiveSurface := 0
	_TooltipDequeueActive := true
	AssertTrue(_TSFO_Commit(, Map("Items", 0, "Clear", true, "Safety", false, "Serial", 50)) == true)
	AssertEqual("surface 1,generation 100/100,request 50 waiting,rows 0", _TREQ_State(), "a newer request waits on")
	AssertEqual("-3000", _TTK_Periods(Log.Timers, _TooltipTimerFn), "and one without a deadline arms none")
	Assert(InStr(_TSFO_Steps(Log), "hide nothing,reveal,publish 0"))
	AssertFalse(A_IsCritical)
	Log.Border := () => 0
	AssertTrue(_TSFO_Commit() == true)
	AssertEqual("0,0", _TooltipActiveSurface.Border . "," . _TooltipActiveSurface.BorderHwnds.Length)
	AssertTrue(_TSFO_Commit({ Gui: _TSFO_LateGui(), W: 40, H: 20 }) == true)
	AssertEqual("1,601", _TooltipActiveSurface.ContentHwnds.Length . "," . _TooltipActiveSurface.ContentHwnds[1],
		"a window made while it is prepared is recorded too")
}
Test("tooltip present: a new window is prepared hidden, then swapped with the old",
	_TSFO_WithCommit(_TSFO_NewWindowCommit, Map("_TOOLTIP_SAFETY_SEC", 3)))

; A window that has no handle until it is prepared.
class _TSFO_LateGui {
	Reads := 0

	Hwnd {
		get {
			this.Reads += 1
			if (this.Reads == 1)
				throw Error("no window yet")
			return 601
		}
	}
}

_TSFO_CommitRefusals(Log) {
	global _TooltipActiveSurface, _TooltipGeneration
	Old := _TREQ_Preview()
	Old.Name := "old"
	Prepared := "place 40x20,content 10,20,corners,border 10,20 40x20,"
	Refused := (Why, More) => (AssertTrue(_TSFO_Commit(, More) == false, Why), AssertEqual(Prepared . "dispose candidate",
		_TSFO_Steps(Log), Why), Assert(_TooltipActiveSurface == Old, Why))
	Refused("an older render", Map("Generation", 99))
	Refused("an older request", Map("Serial", 49))
	Refused("an expired row", Map("Items", [{ ExpireOriginTick: A_TickCount - 5, ExpireDurationMs: 5 }]))
	Refused("an expired stack", Map("Plan", { DeadlineItems: [{ ExpireOriginTick: A_TickCount - 5, ExpireDurationMs: 5 }],
		DequeueItems: 0, DequeueActive: false, ArmExactDeadline: false }))
	Log.Current := (Items) => false
	Refused("a word that moved on", Map())
	Log.Current := (Items) => true
	_TTK_WithHooks(Map(_TooltipPreparedPositionStillCurrent, (Context) => Context != "field"),
		() => Refused("a caret of another field", Map("Context", "field")))
	AssertEqual("", _TTK_Periods(Log.Timers, _TooltipTimerFn))
}
Test("tooltip present: a render that lost its turn is disposed without a flash", _TSFO_WithCommit(_TSFO_CommitRefusals))

_TSFO_DeadlinesAreArmed(Log) {
	global _TooltipDequeueDeadlineTimer, _TooltipDequeueItems, _TooltipActiveSurface, _TooltipDequeueActive
	Now := A_TickCount
	Items := [{ ExpireOriginTick: Now, ExpireDurationMs: 60000 }, { ExpireOriginTick: Now, ExpireDurationMs: 90000 }]
	Plan := { DeadlineItems: Items, DequeueItems: Items, DequeueActive: true, ArmExactDeadline: true }
	Previous := _TooltipDequeueDeadlineTimer := (*) => 0
	_TSFO_Commit(, Map("Plan", Plan))
	Near := (Ms, Wanted) => Assert(Ms <= -Wanted + 10000 && Ms >= -Wanted, Ms . " is not about -" . Wanted)
	Near(_TTK_Periods(Log.Timers, _TooltipTimerFn), 90000)
	AssertEqual("0", _TTK_Periods(Log.Timers, Previous))
	Assert(IsObject(_TooltipDequeueDeadlineTimer))
	Near(_TTK_Periods(Log.Timers, _TooltipDequeueDeadlineTimer), 60000)
	Assert(_TooltipDequeueItems == Items && _TooltipDequeueActive == true)
	Plan.ArmExactDeadline := false, Plan.DequeueActive := false, Plan.DequeueItems := 0
	Log.Timers.Length := 0
	_TSFO_Commit(, Map("Plan", Plan))
	AssertEqual("0,0,0", _TTK_Join([_TooltipDequeueDeadlineTimer, _TooltipDequeueItems, _TooltipDequeueActive]),
		"rows that leave together need no exact timer")
	Near(_TTK_Periods(Log.Timers, _TooltipTimerFn), 90000)

	Log.Timers.Length := 0
	Timed := (Ms) => (Surface, Retired) => Surface.LlmPresented := { Kind: "prediction", Slots: ["one"], ActiveIdx: 1, TimeoutRemainingMs: Ms, IsFinal: 0 }
	_TSFO_Commit(, Map("Plan", Plan, "Commit", Timed(4800)))
	AssertEqual("-4800", _TTK_Periods(Log.Timers, _TooltipTimerFn), "a prediction has its own lifetime")
	Log.Timers.Length := 0
	_TSFO_Commit(, Map("Commit", Timed(0), "Safety", false))
	AssertEqual("", _TTK_Periods(Log.Timers, _TooltipTimerFn), "or none")
	Log.Timers.Length := 0
	_TSFO_Commit(, Map("Commit", Timed(1)))
	AssertEqual("-1", _TTK_Periods(Log.Timers, _TooltipTimerFn), "to its last millisecond")

	Plan.ArmExactDeadline := true
	AtOne := (First, Last) => (Log.Timers.Length := 0, _TTK_WithHooks(Map(_TooltipLifecycleDeadlineBounds,
		(*) => { Expired: false, EarliestMs: First, LatestMs: Last }), () => _TSFO_Commit(, Map("Plan", Plan))),
		_TTK_Periods(Log.Timers, _TooltipTimerFn) . "|" . (IsObject(_TooltipDequeueDeadlineTimer)
			? _TTK_Periods(Log.Timers, _TooltipDequeueDeadlineTimer) : _TooltipDequeueDeadlineTimer))
	AssertEqual("-1|-1", AtOne(1, 1))
	AssertEqual("-7|0", AtOne(0, 7), "no row has a deadline left")
}
Test("tooltip present: the deadlines are armed with the pixels", _TSFO_WithCommit(_TSFO_DeadlinesAreArmed,
	Map("_TOOLTIP_SAFETY_SEC", 3)))

_TSFO_PredictionCommit(Log) {
	global _TooltipActiveSurface
	Order := []
	Old := _TLSC_Show(["one"], 1, Map("offer_id", 5))
	Old.Name := "old"
	Life := Old.LlmPresented.Lifecycle
	Attach := (Surface, Retired) => (Order.Push(Retired == Old, Life.Outcome),
		Surface.LlmPresented := { Kind: "prediction", Slots: ["one"], ActiveIdx: 1, TimeoutRemainingMs: 0, IsFinal: true, Lifecycle: Life })
	Life.Suggested := true
	AssertTrue(_TSFO_Commit(, Map("Commit", Attach)) == true)
	AssertEqual("1,", _TTK_Join(Order), "the record is attached before the old pixels go")
	AssertEqual("", Life.Outcome, "a repaint of the same offer does not dismiss it")
	New := _TooltipActiveSurface
	New.Name := "new"
	AssertTrue(_TSFO_Commit() == true)
	AssertEqual("dismissed", Life.Outcome, "a preview that takes the surface does")
	Life := { Outcome: "", Suggested: false, AppName: "a.exe", Slots: ["one"] }
	_TSFO_Commit(, Map("Commit", (Surface, Retired) => Surface.LlmPresented := { Kind: "prediction", Slots: ["one"], ActiveIdx: 1, TimeoutRemainingMs: 0,
		IsFinal: true, Lifecycle: Life }))
	AssertTrue(Life.Suggested == true, "a finished prediction on screen is a suggestion")
	Assert(InStr(_TLSC_Metrics(), "suggested a.exe 1/one"))
}
Test("tooltip present: a prediction's record is attached before the swap", _TSFO_WithCommit(_TSFO_PredictionCommit))

_TSFO_FailuresAtEachStep(Log) {
	global _TooltipActiveSurface
	Old := _TREQ_Preview()
	Old.Name := "old"
	Thrown := (More := Map()) => _TTK_Thrown(() => _TSFO_Commit(, More))
	Log.Border := _TPRB_Throw
	AssertEqual("Error", Thrown())
	AssertEqual("place 40x20,content 10,20,corners,border 10,20 40x20", _TSFO_Steps(Log))
	AssertEqual("1,-1", Log.Timers.Length . "," . Log.Timers[1].Ms, "a half-prepared window is destroyed later")
	Log.Border := () => { Hwnd: 502, Name: "border" }
	AssertEqual("Error", Thrown(Map("Commit", _TPRB_Throw)))
	Assert(_TooltipActiveSurface == Old)
	Assert(InStr(_TSFO_Steps(Log), "dispose candidate"), "a refused record costs the visible surface nothing")
	for Class in [TooltipNavOwnerRetryError, TooltipLlmTerminalOutcomeError, TooltipLlmStaleRenderError] {
		AssertEqual(Class.Prototype.__Class, Thrown(Map("Commit", _TLAC_Throw.Bind(Class))))
		Assert(_TooltipActiveSurface == Old)
	}
	AssertEqual("Presentation commit failed: injected native failure", _TTK_Join(Log.Reports),
		"an expected refusal is not an error to report")
	_TSFO_Steps(Log)
	Swaps := []
	Fence := (Answer, Follows := true) => Map(LLM_NavEventOwner_BeginSurfaceSwap, (*) => Answer,
		LLM_NavEventOwner_CommitSurfaceSwap, (*) => (Swaps.Push("commit"), Follows),
		LLM_NavEventOwner_AbortSurfaceSwap, (*) => Swaps.Push("abort"))
	AssertEqual("Error", _TTK_WithHooks(Fence(false), () => Thrown()))
	AssertEqual("TooltipNavOwnerRetryError", _TTK_WithHooks(Fence(Map("retry", true)), () => Thrown()))
	AssertEqual("abort", _TTK_Join(Swaps))
	Assert(_TooltipActiveSurface == Old)
	_TSFO_Steps(Log)
	AssertEqual("Error", _TTK_WithHooks(Fence(Map(), false), () => Thrown()))
	AssertEqual("abort,commit", _TTK_Join(Swaps), "past the swap there is nothing to abort")
	Assert(_TooltipActiveSurface != Old)
	Assert(InStr(_TSFO_Steps(Log), "dispose old"), "and the old surface is the one to destroy")

	Log.Reveal := _TPRB_Throw
	Old := _TREQ_Preview(), Old.Name := "old"
	AssertEqual("Error", Thrown())
	AssertEqual("place 40x20,content 10,20,corners,border 10,20 40x20,hide old,reveal,dispose old", _TSFO_Steps(Log))
	Log.Reveal := () => 0, Log.Publish := (Items) => false
	Old := _TREQ_Preview(), Old.Name := "old"
	AssertEqual("Error", Thrown(), "a word that moved during the reveal")
	AssertEqual("place 40x20,content 10,20,corners,border 10,20 40x20,hide old,reveal,publish 0,dispose old",
		_TSFO_Steps(Log), "is neither counted nor announced")
	AssertFalse(A_IsCritical)
}
Test("tooltip present: a failure disposes the surface that is not on screen", _TSFO_WithCommit(_TSFO_FailuresAtEachStep))

_TSFO_ReuseCommit(Log) {
	global _TooltipActiveSurface
	Visible := _TooltipActiveSurface := _TBPO_Surface(Map("ContentHwnds", [501], "BorderHwnds", [502]))
	Visible.Generation := 100, Visible.Name := "visible"
	Plan := { W: 90, H: 33, Signature: "One", BackColor: "112233", Controls: [] }
	Row := _TooltipReuseRow(Visible, Plan)
	AssertTrue(_TSFO_Commit(Row) == true)
	AssertEqual("place 90x33,in place 10,20,reveal,publish 0,counted,told,announce,dispose visible", _TSFO_Steps(Log),
		"nothing is hidden, prepared or built")
	New := _TooltipActiveSurface
	Assert(New != Visible && New.Rows[1] == Row && New.Border.Name == "border")
	AssertEqual("501,502", New.ContentHwnds[1] . "," . New.BorderHwnds[1])
	AssertEqual("0,0,0,0", _TTK_Join([Visible.Rows.Length, Visible.Border, Visible.ContentHwnds.Length,
		Visible.BorderHwnds.Length]), "the retired record no longer owns the windows")
	AssertEqual("0,0", Row.HasOwnProp("ReuseFrom") . "," . Row.HasOwnProp("Plan"))

	Log.InPlace := true
	Again := _TooltipReuseRow(New, Plan)
	AssertTrue(_TSFO_Commit(Again) == true)
	AssertEqual("place 90x33,in place 10,20,publish 0,counted,told,announce,dispose candidate", _TSFO_Steps(Log),
		"a window only moved is already in front")

	Stale := _TooltipReuseRow(_TBPO_Surface(), Plan)
	Current := _TooltipActiveSurface
	AssertTrue(_TSFO_Commit(Stale) == false, "its window is no longer the one on screen")
	AssertEqual("place 90x33,dispose candidate", _TSFO_Steps(Log))
	AssertEqual("0,0,0,0", _TTK_Join([Log.Disposed.Rows.Length, Log.Disposed.ContentHwnds.Length, Log.Disposed.Border,
		Log.Disposed.LlmPresented]), "the refused record owned no window")
	Assert(_TooltipActiveSurface == Current)
	_TooltipActiveSurface := 0
	AssertTrue(_TSFO_Commit(_TooltipReuseRow(Current, Plan)) == false)
	AssertEqual(1, Current.Rows.Length)
}
Test("tooltip present: a redraw moves the windows to the new record", _TSFO_WithCommit(_TSFO_ReuseCommit))

_TSFO_ParkedCommit(Log) {
	global _TooltipActiveSurface
	Old := _TREQ_Preview()
	Old.Name := "old"
	Plan := { W: 90, H: 33, Signature: "One", BackColor: "112233", Controls: [] }
	Take := () => (P := _TBPO_Surface(Map("ContentHwnds", [501], "BorderHwnds", [502])), R := _TooltipReuseRow(P, Plan),
		R.Parked := true, [P, R])
	Taken := Take()
	Parked := Taken[1], Row := Taken[2]
	AssertTrue(_TSFO_Commit(Row) == true)
	AssertEqual("place 90x33,in place 10,20,hide old,reveal,publish 0,counted,told,announce,dispose old", _TSFO_Steps(Log),
		"drawn while hidden, then shown over the old one")
	New := _TooltipActiveSurface
	AssertEqual("501,502,border,1,0", _TTK_Join([New.ContentHwnds[1], New.BorderHwnds[1], New.Border.Name, New.Rows.Length,
		New.LlmPresented]))
	AssertEqual("0,0,0,0", _TTK_Join([Parked.Rows.Length, Parked.Border, Parked.ContentHwnds.Length, Parked.BorderHwnds.Length]))
	AssertEqual("0,0,0", _TTK_Join([Row.HasOwnProp("ReuseFrom"), Row.HasOwnProp("Plan"), Row.HasOwnProp("Parked")]))
	AssertTrue(_TSFO_Commit(Take()[2], Map("Generation", 99)) == false)
	AssertEqual("place 90x33,dispose candidate", _TSFO_Steps(Log), "a refused one goes back through disposal")
}
Test("tooltip present: a parked window is drawn hidden, then revealed", _TSFO_WithCommit(_TSFO_ParkedCommit))

_TSFO_NoticeLeavesTheTransaction(Timers) {
	Told := []
	Run() {
		Critical("On")
		try _TooltipNotifySurfacePresented(["item"], "token")
		finally Critical("Off")
		AssertEqual("0,-1", Told.Length . "," . Timers[1].Ms, "never inside a transaction")
		Timers[1].Fn.Call()
		AssertEqual("1 token", _TTK_Join(Told))
	}
	_TTK_WithHooks(Map(HotstringPrefixWatcherOnSurfacePresented, (Items, Token) => Told.Push(Items.Length . " " . Token)), Run)
	_TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => "current " . Items,
		HotstringPrefixWatcherPublishVisibleDecisions, (Items) => "published " . Items), () => (
		AssertEqual("current rows", _TooltipDecisionItemsStillCurrent("rows")),
		AssertEqual("published rows", _TooltipPublishVisibleDecisions("rows"))))
}
Test("tooltip present: the watcher is told outside the transaction", () => _TTK_WithScreen(_TSFO_NoticeLeavesTheTransaction))

_TSFO_AFailedNoticeIsLogged(Lines) {
	_TTK_WithHooks(Map(HotstringPrefixWatcherOnSurfacePresented, _TPRB_Throw), () => _TooltipNotifySurfacePresented([], 0))
	AssertEqual(1, _TUBC_CountLines(Lines, "Visible-decision post-present callback failed: injected native failure"))
}
Test("tooltip present: a failed notice is logged", () => _TUBC_WithLog(_TSFO_AFailedNoticeIsLogged))





; ==================================
; ==================================
; ======= 3/ Rows that leave =======
; ==================================
; ==================================

; Runs Body(Log) with the smaller stack's build and presentation recorded.
_TSFO_WithRebuild(Body) {
	return _TSFO_WithRender((Log) => _TTK_WithHooks(Map(_TooltipBuildGui,
		(Items) => (Log.Steps.Push("build " . Items.Length), Log.Build.Call({ Signature: "" }))), () => Body.Call(Log)))
}

_TSFO_Rebuild(Log) {
	global _TooltipActiveSurface, _TooltipDequeueItems, _TooltipDequeueActive, _TooltipDequeueDeadlineTimer
	Surface := _TREQ_Preview()
	Surface.Anchor := { Type: "window", X: 5, Y: 6, H: 7 }
	ExactTimer := (*) => 0
	_TooltipDequeueItems := [1], _TooltipDequeueActive := true, _TooltipDequeueDeadlineTimer := ExactTimer
	Late := { Text: "late", ExpireOriginTick: A_TickCount - 5, ExpireDurationMs: 5 }
	Timed := { Text: "timed", ExpireOriginTick: A_TickCount, ExpireDurationMs: 60000 }
	AssertTrue(_TooltipDequeueRebuild([Late, Timed], 100, Surface) == true)
	AssertEqual("build 1,present", _TSFO_Steps(Log), "placed from the anchor it had")
	Given := Log.Presented
	Assert(Given.Pos == Surface.Anchor)
	AssertEqual("timed,0,101,0,50,0,1,60000", _TTK_Join([Given.Items[1].Text, Given.ArmSafety, Given.Generation,
		Given.ClearDequeue, Given.Serial, Given.CommitFn, Given.Plan.ArmExactDeadline,
		Given.Plan.DeadlineItems[1].ExpireDurationMs]))
	AssertEqual("surface 1,generation 101/101,request 50,rows 0", _TREQ_State(), "a second rebuild cannot start meanwhile")
	AssertEqual("0|0", _TTK_Periods(Log.Timers, ExactTimer) . "|" . _TTK_Periods(Log.Timers, _TooltipTimerFn))
	Surface := _TREQ_Preview()
	AssertTrue(_TooltipDequeueRebuild([Timed], 101, Surface) == true)
	AssertEqual("build 1,place 0,present", _TSFO_Steps(Log), "without an anchor it is sought")
	Surface := _TREQ_Preview()
	_TooltipDequeueRebuild([{ Text: "free" }], 102, Surface)
	AssertEqual(0, Log.Presented.Plan.DeadlineItems.Length, "a row without a deadline is given none")
}
Test("tooltip present: the rows left are drawn at the same anchor", _TSFO_WithRebuild(_TSFO_Rebuild))

_TSFO_RebuildRefusals(Log) {
	global _TooltipActiveSurface, _TooltipPendingRequest, _TooltipGeneration, _TooltipDequeueActive
	Free := [{ Text: "free" }]
	Late := [{ Text: "late", ExpireOriginTick: A_TickCount - 5, ExpireDurationMs: 5 }]
	Surface := _TREQ_Preview()
	AssertTrue(_TooltipDequeueRebuild(Free, 99, Surface) == false)
	AssertTrue(_TooltipDequeueRebuild(Free, 100, Surface.Clone()) == false)
	_TooltipPendingRequest := { TimerFn: 0 }
	AssertTrue(_TooltipDequeueRebuild(Free, 100, Surface) == false, "a newer preview waits")
	_TooltipPendingRequest := 0
	AssertEqual("surface 1,generation 100/100,request 50,rows 0", _TREQ_State())
	; The word moves on while the check itself lets a newer render in.
	Overtake := (Items) => (_TooltipGeneration := 101, true)
	_TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, Overtake),
		() => AssertTrue(_TooltipDequeueRebuild(Free, 100, Surface) == false))
	_TooltipGeneration := 100
	AssertEqual("", _TSFO_Steps(Log))
	Clears := (Why, Steps, Body) => (S := _TREQ_Preview(), _TooltipDequeueActive := true, AssertTrue(Body(S) == false, Why),
		AssertEqual(Steps, _TSFO_Steps(Log), Why), AssertEqual(0, _TooltipActiveSurface, Why))
	Rebuild := (Items) => (S) => _TooltipDequeueRebuild(Items, _TooltipGeneration, S)
	Clears("no row is left", "", Rebuild(Late))
	Clears("the word moved on", "", (S) => _TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent,
		(Items) => false), () => Rebuild(Free)(S)))
	Log.Build := _TPRB_Throw
	Clears("the build failed", "build 1", Rebuild(Free))
	Log.Build := (Plan) => 0
	Clears("no window was built", "build 1", Rebuild(Free))
	Row := _TSFO_Row(0)
	Log.Build := (Plan) => Row
	Log.Present := () => false
	Clears("the commit was refused", "build 1,place 0,present", Rebuild(Free))
	Log.Present := _TPRB_Throw
	Clears("the commit failed", "build 1,place 0,present", Rebuild(Free))
	Log.Present := () => true

	Disposed := []
	Overtaken := (Steps) => (S := _TREQ_Preview(), _TTK_WithHooks(Map(_TooltipQueueSurfaceDisposal,
		(D) => Disposed.Push(D.Rows[1] == Row)), () => AssertTrue(Rebuild(Free)(S) == false)),
		AssertEqual(Steps, _TSFO_Steps(Log)), Assert(_TooltipActiveSurface == S))
	Log.Build := (Plan) => (_TooltipGeneration += 1, Row)
	Overtaken("build 1")
	Log.Build := (Plan) => Row
	Log.Place := () => (_TooltipGeneration += 1, { Type: "caret", X: 1, Y: 2, H: 3 })
	Overtaken("build 1,place 0")
	AssertEqual("1,1", _TTK_Join(Disposed), "an overtaken stack gives its window back")
	Log.Build := (Plan) => (_TooltipGeneration += 1, 0)
	Overtaken("build 1")
	AssertEqual(2, Disposed.Length)
}
Test("tooltip present: a smaller stack that cannot be drawn clears the screen", _TSFO_WithRebuild(_TSFO_RebuildRefusals))

_TSFO_RebuildCheckFailure(Lines) {
	_TSFO_WithRebuild(Body).Call()
	Body(Log) {
		global _TooltipDequeueActive
		_TooltipDequeueActive := true
		Surface := _TREQ_Preview()
		_TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, _TPRB_Throw),
			() => AssertTrue(_TooltipDequeueRebuild([{ Text: "a" }], 100, Surface) == false))
		AssertEqual(0, _TooltipActiveSurface)
	}
	AssertEqual(1, _TUBC_CountLines(Lines,
		"Visible-decision freshness check failed during destack: injected native failure"))
}
Test("tooltip present: a failed check while rows leave is logged", () => _TUBC_WithLog(_TSFO_RebuildCheckFailure))





; =============================
; =============================
; ======= 4/ Said aloud =======
; =============================
; =============================

_TSFO_SpokenText() {
	Final := { IsFinal: true, Slots: ["one", "two"], ActiveIdx: 2 }
	Say := (Items, Record := 0) => StrReplace(_TooltipAnnouncementText(Items, Record), "`n", "/")
	AssertEqual("a/category, b/c", Say(["x", {}, { Text: "" }, { Text: "a", Glyph: "g" },
		{ Text: "b", Glyph: "g", GlyphNameKey: "k" }, { Text: "c", Glyph: "", GlyphNameKey: "k" },
		{ Text: "d", IsDimmed: true }]), "only a shown glyph with a name is named")
	AssertEqual("e", Say([{ Text: "e", Glyph: "g", GlyphNameKey: "" }]))
	AssertEqual("a/two", Say([{ Text: "a" }], Final))
	AssertEqual("two", Say(0, Final))
	for Change in [Map("IsFinal", false), Map("Slots", 0), Map("ActiveIdx", 3), Map("Slots", ["one", "..."])]
		AssertEqual("", Say(0, _TLSC_Assign(Final.Clone(), Change)))
	AssertEqual("", Say(0, {}))
	AssertEqual("", Say(0, { IsFinal: true }))
}
Test("tooltip present: a screen reader is told what can be used", () => _TTK_WithHooks(Map(t, (Key, *) => "category"),
	_TSFO_SpokenText))

_TSFO_SaidOnce(Lines) {
	global _TooltipLastAnnouncementTick
	Said := [], Reader := true
	Announce := (Hwnd, Text) => Said.Push(Hwnd . " " . Text)
	Say := (Text, Surface := 0, ScreenReader := () => Reader) => _TooltipAnnouncePresented([{ Text: Text }], Surface,
		ScreenReader, Announce, () => true)
	_TTK_WithScreen(Body, Map("_TooltipLastAnnouncement", "", "_TooltipLastAnnouncementTick", 0))
	Body(Timers) {
		_TTK_WithHooks(Map(TimingsGet, (Section, Key) => Section . Key == "uitooltip_announce_repeat_ms" ? 60000 : 0), Speak)
		Speak() {
			AssertEqual("one", Say("one"))
			AssertEqual("0,-1", Said.Length . "," . Timers[1].Ms, "off the keyboard's path")
			Timers[1].Fn.Call()
			AssertEqual("0 one", _TTK_Join(Said), "without a window it is said for none")
			AssertEqual("", Say("one"), "the same text again")
			AssertEqual("two", Say("two"), "another one at once")
			_TooltipLastAnnouncementTick := A_TickCount - 60001
			AssertEqual("two", Say("two"), "the same one after a while")
			Reader := false
			AssertEqual("", Say("two"))
			Reader := true
			AssertEqual("two", Say("two"), "a reader started meanwhile has not heard it")
			AssertEqual("three", Say("three", { Gui: { Hwnd: 77 } }))
			Timers[Timers.Length].Fn.Call()
			AssertEqual("77 three", Said[2])
			Count := Timers.Length
			AssertEqual("", Say("four", { Gui: { Hwnd: 0 } }), "a window already gone")
			AssertEqual("", Say("five", 0, _TPRB_Throw))
			AssertEqual(Count, Timers.Length)
			AssertEqual("", _TooltipAnnouncePresented([], 0, () => true, Announce, () => true))
			AssertEqual("", _TooltipAnnouncePresented([{ Text: "six" }], 0, () => true, Announce, () => false))
		}
	}
	AssertEqual(1, _TUBC_CountLines(Lines, "Tooltip screen-reader notice failed: injected native failure"))
}
Test("tooltip present: a text is said once, off the keyboard's path", () => _TUBC_WithLog(_TSFO_SaidOnce))
