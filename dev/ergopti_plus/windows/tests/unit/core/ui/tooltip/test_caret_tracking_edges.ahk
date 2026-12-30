; tests/unit/core/ui/tooltip/test_caret_tracking_edges.ahk

; ==============================================================================
; MODULE: Tooltip Caret Tracking Edge Tests
; DESCRIPTION:
; Two paths move a tooltip to its caret: the pushed caret and the idle probe.
; These tests take the edges of both: a window Windows refuses to move, a field
; without a caret, a worker that refuses, fails or answers nonsense, a first
; preview whose place is already known, and the idle prewarm that asks ahead.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Following a push =======
; ===================================
; ===================================

_TCFE_PushIsCachedWithItsFeed(Timers) {
	global _TooltipPositionCache, _TooltipPositionRefinement
	Focus := () => { Hwnd: 11, Control: 22 }
	Push := (Text, Hwnd := 11) => Map("Hwnd", Hwnd, "Control", 22, "Text", Text)
	Followed := [], Released := []
	_TTK_WithHooks(Map(UIASW_CaretFeed, () => "7:3", TooltipRWindowOrigin, (Hwnd) => "place of " . Hwnd,
		_TooltipReadPositionReceipt, (Hwnd, *) => "receipt of " . Hwnd,
		_TooltipFollowTo, (Anchor) => (Followed.Push(Anchor.X), "moved"),
		_TooltipReleaseWaitingPreview, () => Released.Push(_TooltipPositionCache["x"])), Body)
	Body() {
		AssertTrue(_TooltipOnCaretPush(Push("400`n300`n401`n320`nmsaa_caret", 12), Focus) == false, "another window")
		AssertFalse(IsObject(_TooltipPositionCache))
		AssertEqual("moved", _TooltipOnCaretPush(Push("400`n300`n401`n320`nmsaa_caret"), Focus))
		Cache := _TooltipPositionCache
		AssertEqual("11,22,caret,400,300,20,7:3,place of 11,receipt of 11", _TTK_Join([Cache["hwnd"], Cache["control"],
			Cache["type"], Round(Cache["x"]), Round(Cache["y"]), Round(Cache["h"]), Cache["feed"], Cache["origin"],
			Cache["environment"]]))
		AssertEqual("400,400", Round(Followed[1]) . "," . Round(Released[1]), "the waiting preview finds the new place")
		for Text in ["400`n300`n600`n900`nmsaa_caret", "nonsense", ""] {
			_TooltipPositionCache := Cache
			AssertTrue(_TooltipOnCaretPush(Push(Text), Focus) == false)
			AssertFalse(IsObject(_TooltipPositionCache), "« " . StrReplace(Text, "`n", "/") . " » is no caret: its place is forgotten")
		}
		AssertEqual(1, Followed.Length)
		_TooltipForgetFedPosition()
		_TooltipPositionCache := Map()
		_TooltipForgetFedPosition()
		Assert(_TooltipPositionCache is Map, "an entry that names no feed is a sample")
	}
}
Test("tooltip caret tracking: a pushed caret is cached with its feed", () => _TTK_WithScreen(_TCFE_PushIsCachedWithItsFeed,
	Map("_TOOLTIP_MAX_CARET_HEIGHT_PX", 80)))

_TCFE_FollowChecksItsSurface(Timers) {
	global _TooltipActiveSurface
	Anchor := { Type: "caret", X: 100, Y: 100, H: 18 }
	Moves := []
	Move := (Surface, Pos) => (Moves.Push(Pos.X . "," . Pos.Y), true)
	Next := { X: 7, Y: 8 }, Newer := 0
	Place := (A, W, H) => (IsObject(Newer) ? _TooltipActiveSurface := Newer : 0, Next)
	_TTK_WithHooks(Map(_TooltipPlaceOnScreen, Place), Body)
	Body() {
		for Rows in [0, []] {
			_TooltipActiveSurface := { Rows: Rows }
			AssertTrue(_TooltipFollowTo(Anchor, Move) == false, "a surface without a window")
		}
		Surface := _TooltipActiveSurface := { Rows: [{ W: 40, H: 20 }], Pos: 0, Anchor: 0, Generation: 100 }
		AssertTrue(_TooltipFollowTo(Anchor, Move) == true)
		Assert(Surface.Anchor == Anchor && Surface.Pos == Next)
		Next := { X: 7, Y: 9 }
		AssertTrue(_TooltipFollowTo(Anchor, Move) == true, "one line down")
		Next := { X: 6, Y: 9 }
		AssertTrue(_TooltipFollowTo(Anchor, Move) == true, "one column back")
		Another := { Type: "caret", X: 1, Y: 1, H: 1 }, Next := { X: 6, Y: 9 }
		AssertTrue(_TooltipFollowTo(Another, Move) == false)
		Assert(Surface.Anchor == Another, "the caret is remembered even when the tooltip cannot move closer")
		Newer := { Rows: [{ W: 1, H: 1 }] }, Next := { X: 1, Y: 1 }
		AssertTrue(_TooltipFollowTo(Anchor, Move) == false, "a newer surface took the screen meanwhile")
		AssertEqual("6,9", Surface.Pos.X . "," . Surface.Pos.Y)
		AssertEqual("7,8 7,9 6,9", _TTK_Join(Moves, " "))
		AssertFalse(A_IsCritical)
	}
}
Test("tooltip caret tracking: only the surface on screen follows", () => _TTK_WithScreen(_TCFE_FollowChecksItsSurface))

_TCFE_ARefusedMoveHides(Lines) {
	_TTK_WithScreen(Body)
	Body(Timers) {
		global _TooltipActiveSurface, _TooltipDequeueActive
		_TooltipDequeueActive := true
		Surface := _TREQ_Preview()
		Surface.Pos := 0
		Surface.Rows := [{ W: 40, H: 20, Gui: { Hwnd: 0 } }]
		AssertTrue(_TooltipFollowTo({ Type: "caret", X: 1, Y: 1, H: 1 }, (*) => false) == false)
		AssertEqual(0, _TooltipActiveSurface, "a tooltip whose windows may be apart is hidden")
	}
	AssertEqual(1, _TUBC_CountLines(Lines, "The tooltip could not follow the caret (Win32 "))
}
Test("tooltip caret tracking: a refused move hides the tooltip", () => _TUBC_WithLog(_TCFE_ARefusedMoveHides))

_TCFE_WindowsMoveTogether() {
	Placed := []
	Refuse := 0
	Move := (Border) => _TooltipMoveSurface({ Rows: [{ Gui: { Hwnd: 501 } }], Border: Border }, { X: 3, Y: 4 })
	_TTK_WithHooks(Map(TooltipRWindowPlace, (Args*) => (Placed.Push(_TTK_Join(Args)), Args[1] != Refuse)), Body)
	Body() {
		AssertTrue(Move({ Hwnd: 502 }) == true)
		AssertEqual("501,3,4,0,0,21 502,3,4,0,0,21", _TTK_Join(Placed, " "), "neither activated, resized nor reordered")
		AssertTrue(Move(0) == true)
		AssertEqual(3, Placed.Length)
		Refuse := 502
		AssertTrue(!Move({ Hwnd: 502 }))
		Refuse := 501
		AssertTrue(!Move({ Hwnd: 502 }))
		AssertEqual(6, Placed.Length, "the border does not leave without its content")
	}
}
Test("tooltip caret tracking: the content and border move or fail together", _TCFE_WindowsMoveTogether)

_TCFE_OnlyAWaitingPreviewIsReleased(Timers) {
	global _TooltipPositionRefinement
	F := _TPR_Fixture()
	_TooltipPositionRefinement := F.Owner
	_TooltipReleaseWaitingPreview()
	AssertFalse(F.Owner.Stopped, "a visible tooltip's own search goes on")
	_TooltipPositionRefinement := 0
	_TooltipReleaseWaitingPreview()
	_TooltipPositionRefinement := F.Owner
	_TooltipCancelPositionRefinement()
	AssertTrue(F.Owner.Stopped == true)
	AssertEqual(0, _TooltipPositionRefinement)
	_TooltipCancelPositionRefinement()
}
Test("tooltip caret tracking: a push releases a waiting preview only",
	() => _TTK_WithScreen(_TCFE_OnlyAWaitingPreviewIsReleased))





; =================================
; =================================
; ======= 2/ The idle probe =======
; =================================
; =================================

_TPRE_IntentIsACopy() {
	F := _TPR_Fixture()
	Context := F.State.Context
	Intent := F.Owner.Intent
	Assert(Intent.Context != Context && Intent.Context["Environment"] != Context["Environment"])
	AssertEqual("20,7001,8001,1000", _TTK_Join([Intent.InputGeneration, Intent.Context["Hwnd"], Intent.Context["Control"],
		F.Owner.Origin]))
	Context["Environment"]["dpi"] := 144
	AssertTrue(!F.Owner.Current(F.State), "the field changed after the request")
	F := _TPR_Fixture()
	F.State.Context := 0
	Bare := TooltipPositionRefinement(F.Surface, [], 30, () => F.State, (*) => 0, 0, 0, 0, 0, () => 5, 0, 0)
	AssertEqual(0, Bare.Intent.Context)
	AssertTrue(!Bare.Current(F.State), "no field, no search")
	AssertTrue(!_TooltipRefinementContextsMatch(0, Context) && !_TooltipRefinementContextsMatch(Context, 0))
	AssertTrue(!_TooltipRefinementContextsMatch(Map(), Map()), "two fields that cannot be placed do not match")
	Field := (Name, Value) => (C := Map("Hwnd", 1, "Control", 1, "Environment", _TPRB_Receipt()),
		Value == "" ? C.Delete(Name) : C[Name] := Value, C)
	for Name in ["Hwnd", "Control"] {
		AssertTrue(!_TooltipRefinementContextsMatch(Field(Name, ""), Field(Name, 1)), "an unknown " . Name)
		AssertTrue(!_TooltipRefinementContextsMatch(Field(Name, 1), Field(Name, "")))
	}
	AssertTrue(_TooltipRefinementContextsMatch(Field("Hwnd", 1), Field("Hwnd", 1)))
}
Test("tooltip caret tracking: a search remembers the field it began in", _TPRE_IntentIsACopy)

_TPRE_BeginAndIdle() {
	F := _TPR_Fixture()
	F.State.Serial := 31
	AssertTrue(F.Owner.Begin() == false)
	AssertTrue(F.Owner.Stopped == true)
	AssertEqual("0", _TTK_Join(F.Schedules), "its timer is off")
	F := _TPR_Fixture()
	for Idle, Wait in Map(0, 200, 150, 50, 199, 1, 200, 1, 900, 1) {
		F.Idle := Idle
		AssertEqual(Wait, F.Owner.RemainingIdle(), Idle . " ms without a key")
	}
	AssertEqual("", F.Owner.Cancel())
	AssertEqual("0,0,0,0", _TTK_Join([F.Owner.Pending, F.Owner.TimerFn, F.Owner.CacheFn, F.Schedules[1]]))
	AssertTrue(F.Owner.Cancel() == false)
	AssertEqual(1, F.Schedules.Length)
	AssertTrue(F.Owner.Pump() == false)
}
Test("tooltip caret tracking: a search waits for what is left of the idle time", () => _TTK_WithGlobals(
	Map("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), _TPRE_BeginAndIdle))

_TPRE_PumpAdmission(Lines) {
	F := _TPR_Fixture()
	F.Idle := 200, F.Ready := true
	F.Owner.Begin()
	AssertTrue(F.Owner.Pump() == true)
	AssertTrue(F.Owner.Pump() == false)
	AssertEqual("1,1", F.Requests . "," . F.Schedules.Length, "one probe is out: nothing more is asked or armed")
	Assert(F.Owner.Pending == F.Submitted)

	F := _TPR_Fixture()
	F.Idle := 200
	F.Owner.Begin()
	loop 2 {
		AssertTrue(F.Owner.Pump() == false)
		AssertEqual(0, F.Owner.Pending)
	}
	AssertEqual("2,1", F.Requests . "," . F.Starts, "a cold worker is started once")
	AssertEqual("1,25,25", _TTK_Join(F.Schedules))
	F.Clock := 1000 + UIASW_START_DEADLINE_MS - 1
	F.Owner.Pump()
	AssertFalse(F.Owner.Stopped, "one millisecond before the start deadline")
	F.Clock += 1
	F.Owner.Pump()
	AssertTrue(F.Owner.Stopped)

	F := _TPR_Fixture()
	F.Idle := 199
	F.Owner.Begin()
	AssertTrue(F.Owner.Pump() == false)

	F := _TPR_Fixture()
	F.Idle := 200, F.Owner.RequestFn := (*) => (F.State.Serial += 1, false)
	F.Owner.Begin()
	AssertTrue(F.Owner.Pump() == false)
	AssertEqual("1,0", F.Owner.Stopped . "," . F.Starts, "a request overtaken while it was refused ends the search")

	F := _TPR_Fixture()
	F.Idle := 200, F.Owner.StartFn := () => 0
	F.Owner.Begin()
	AssertTrue(F.Owner.Pump() == false)
	AssertEqual("1,1,0", F.Owner.Stopped . "," . _TTK_Join(F.Schedules), "a worker that cannot start is not waited for")

	F := _TPR_Fixture()
	F.Idle := 200, F.Owner.RequestFn := _TPRB_Throw
	F.Owner.Begin()
	AssertTrue(F.Owner.Pump() == false)
	AssertTrue(F.Owner.Stopped == true)
	AssertEqual(1, _TUBC_CountLines(Lines, "Idle position dispatch failed: injected native failure"))
}
Test("tooltip caret tracking: a probe is sent once, to a worker that starts in time", () => _TUBC_WithLog(
	(Lines) => _TTK_WithGlobals(Map("_TOOLTIP_OWNER_RETRY_MS", 25, "TOOLTIP_UIA_IDLE_REQUIRED_MS", 200),
		() => _TPRE_PumpAdmission(Lines))))

_TPRE_Asked(ProcName := "ttk-probe.exe") {
	F := _TPR_Fixture()
	F.State.Context["ProcName"] := ProcName
	F.Idle := 200, F.Ready := true
	F.Owner.Begin()
	AssertTrue(F.Owner.Pump() == true)
	return F
}

_TPRE_Answers() {
	global _TooltipUiaHostileCache, _TooltipResolveExits
	F := _TPRE_Asked()
	AssertTrue(F.Owner.Finish("ok", Map(), _TPR_Result(F)) == false)
	AssertFalse(F.Owner.Stopped, "an answer to another probe is not this one's")
	Moved := []
	F.Owner.MoveFn := (Surface, Pos) => Moved.Push(Pos)
	F.Owner.CacheFn := (Hwnd, Anchor) => Moved.Push(Hwnd, Anchor)
	Result := _TPR_Result(F)
	Result["Text"] .= "`nmsaa_caret"
	AssertTrue(F.Owner.Finish("ok", F.Submitted, Result) == true)
	AssertEqual(3, Moved.Length)
	Assert(F.Surface.Pos == Moved[1] && F.Surface.Anchor == Moved[3])
	AssertEqual("7001,caret,400,500,15", _TTK_Join([Moved[2], Moved[3].Type, Round(Moved[3].X), Round(Moved[3].Y),
		Round(Moved[3].H)]))
	AssertEqual("msaa_caret", _TooltipCaretSourceMemory().Learned("ttk-probe.exe"))
	AssertEqual(1, _TooltipResolveExits["msaa_caret"])
	AssertTrue(F.Owner.Stopped == true)
	AssertTrue(F.Owner.Finish("ok", F.Submitted, Result) == false)

	F := _TPRE_Asked()
	F.State.Serial += 1
	AssertTrue(F.Callback.Call("ok", F.Submitted, _TPR_Result(F)) == false)
	AssertEqual("1,0", F.Owner.Stopped . "," . F.Moves, "a newer request ends it")
	F := _TPRE_Asked()
	Result := _TPR_Result(F)
	Result["Hwnd"] := 1
	AssertTrue(F.Callback.Call("ok", F.Submitted, Result) == false, "an answer about another window")
	AssertEqual("0,0,1", _TTK_Join([F.Moves, F.Caches, F.Owner.Stopped]))
	for Status, Marked in Map("timeout", 1, "failed", 1, "ok", 1, "cancelled", 0) {
		_TooltipUiaHostileCache := Map()
		F := _TPRE_Asked()
		AssertTrue(F.Callback.Call(Status, F.Submitted, Map("Text", "")) == false)
		AssertEqual(Marked . ",1,0", _TTK_Join([_TooltipUiaHostileCache.Has("ttk-probe.exe"), F.Owner.Stopped, F.Moves]),
			Status . " without a rectangle")
	}
}
Test("tooltip caret tracking: an answer moves the tooltip, or marks the process", () => _TTK_WithGlobals(
	Map("_TooltipUiaHostileCache", Map(), "_TooltipResolveExits", Map(), "_TOOLTIP_MAX_CARET_HEIGHT_PX", 80,
		"TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), _TPRE_Answers))

_TPRE_AFailedMoveHides(Lines) {
	Hidden := []
	F := _TPRE_Asked()
	F.Owner.MoveFn := _TPRB_Throw
	_TTK_WithHooks(Map(TooltipHide, (Args*) => Hidden.Push(Args)),
		() => AssertTrue(F.Callback.Call("ok", F.Submitted, _TPR_Result(F)) == false))
	AssertEqual("1,1,1,40,30", _TTK_Join([F.Owner.Stopped, Hidden.Length, Hidden[1][2], Hidden[1][3], Hidden[1][5]]))
	Assert(Hidden[1][4] == F.Surface, "only the surface being moved")
	F := _TPRE_Asked()
	F.Owner.StateFn := _TPRB_Throw
	_TTK_WithHooks(Map(TooltipHide, (Args*) => Hidden.Push(Args)),
		() => AssertTrue(F.Callback.Call("ok", F.Submitted, _TPR_Result(F)) == false))
	AssertEqual("1,2", F.Owner.Stopped . "," . Hidden.Length, "a search that cannot tell its state ends too")
	Assert(_TUBC_CountLines(Lines, "Idle position commit failed: injected native failure") >= 1)
	AssertFalse(A_IsCritical)
}
Test("tooltip caret tracking: a move that fails hides the exact tooltip", () => _TUBC_WithLog(
	(Lines) => _TTK_WithGlobals(Map("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), () => _TPRE_AFailedMoveHides(Lines))))





; ====================================
; ====================================
; ======= 3/ The first preview =======
; ====================================
; ====================================

_TPRE_StateNamesItsRequest(Timers) {
	global _TooltipPendingRequest, _TooltipActiveSurface
	Surface := _TREQ_Preview()
	_TTK_WithHooks(Map(_TooltipCurrentUiaContext, () => "field", KS_GetPhysicalInputGeneration, () => 12), Body)
	Body() {
		State := _TooltipRefinementState()
		Assert(State.Surface == Surface)
		AssertEqual("100,50,0,12,field", _TTK_Join([State.Generation, State.Serial, State.Paused, State.InputGeneration,
			State.Context]))
		AssertTrue(_TTK_WhileSuspended(() => _TooltipRefinementState()).Paused == true)
		Request := { Serial: 50 }, Hidden := { Name: "hidden" }
		AssertEqual(0, _TooltipPendingPositionState(Request, Hidden).Surface)
		_TooltipPendingRequest := { Serial: 50 }
		AssertEqual(0, _TooltipPendingPositionState(Request, Hidden).Surface, "a newer request")
		_TooltipPendingRequest := Request
		Assert(_TooltipPendingPositionState(Request, Hidden).Surface == Hidden)
	}
}
Test("tooltip caret tracking: a waiting preview is current while its request waits",
	() => _TTK_WithScreen(_TPRE_StateNamesItsRequest))

_TPRE_PreviewWaitsOnlyForAnUnknownPlace(Timers) {
	global _TooltipPendingRequest, _TooltipPositionRefinement, _TooltipPositionCache, _TooltipUiaHostileCache
	Context := Map("Hwnd", 7001, "Control", 8001, "InputEpoch", 10, "ProcName", "ttk.exe", "Environment", _TPRB_Receipt())
	Caret := false
	Request := (Changes := Map()) => _TooltipPendingRequest := _TLSC_Assign({ Serial: 50, TimerFn: (*) => 0,
		Items: [{ Text: "a", PreviewStartedWallMs: 1 }], Position: { Done: false, Anchor: 0 } }, Changes)
	Prepare := (Changes := Map()) => _TooltipPreparePreviewPosition(Request(Changes))
	_TTK_WithHooks(Map(_TooltipCurrentUiaContext, () => Context, TooltipRHasNativeCaret, () => Caret,
		KS_GetPhysicalInputGeneration, () => 12, HotPath_RecordLatency, (*) => 0), Body)
	Body() {
		for Changes in [Map("Items", "text"), Map("Items", []), Map("Items", [{ Text: "a" }]),
				Map("Position", { Done: true, Anchor: 0 })]
			AssertTrue(!Prepare(Changes))
		Caret := true
		AssertTrue(!Prepare(), "Windows knows the caret")
		Caret := false
		Kept := Context
		Context := 0
		AssertTrue(!Prepare(), "no focused field")
		Context := Kept
		_TooltipUiaHostileCache := Map("ttk.exe", { Tick: A_TickCount, DurationMs: 60000 })
		AssertTrue(!Prepare(), "a process that does not answer")
		_TooltipUiaHostileCache := Map()
		Cache := Map("hwnd", 7001, "control", 8001, "tick", A_TickCount, "environment", _TPRB_Receipt())
		_TooltipPositionCache := Cache
		AssertTrue(!Prepare(), "its place is known")
		AssertEqual("0,0", _TooltipPositionRefinement . "," . Timers.Length)
		Cache["control"] := 8002
		_TTK_WithHooks(Map(HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => false),
			() => AssertTrue(Prepare() == false, "a word that moved on waits for nothing"))
		AssertEqual("0,0", _TooltipPositionRefinement . "," . Timers.Length)
		AssertTrue(Prepare() == true)
		Owner := _TooltipPositionRefinement
		Assert(Owner is TooltipPreviewPositionRequest)
		AssertEqual("1,1", Timers.Length . "," . (Timers[1].Ms < 0 && Timers[1].Ms >= -200))
		Assert(Timers[1].Fn == Owner.TimerFn)
		AssertTrue(Prepare() == true)
		AssertTrue(Owner.Stopped == true && _TooltipPositionRefinement != Owner, "one search at a time")

		; Found meanwhile: the place is kept for the render, which is asked at once.
		Pending := _TooltipPendingRequest, Owner := _TooltipPositionRefinement
		Owner.TerminalContext := Context
		Anchor := { Type: "caret", X: 1, Y: 2, H: 3 }
		Owner.StoreAnchor(7001, Anchor)
		Assert(Pending.Position.Anchor == Anchor && Pending.Position.Context == Context)
		AssertEqual("7001,8001,1", _TTK_Join([_TooltipPositionCache["hwnd"], _TooltipPositionCache["control"],
			_TooltipPositionCache["x"]]))
		Owner.Cancel()
		AssertEqual("-9", _TTK_Periods(Timers, Pending.TimerFn))
		AssertTrue(Pending.Position.Done == true)
		Assert(_TooltipPendingRequest == Pending)

		_TooltipPositionCache := false
		AssertTrue(Prepare() == true)
		Pending := _TooltipPendingRequest
		Timers.Length := 0
		_TooltipPositionRefinement.Cancel(false)
		AssertEqual("0", _TTK_Periods(Timers, Pending.TimerFn), "without a render the request is retired")
		AssertEqual(0, _TooltipPendingRequest)
		AssertFalse(A_IsCritical)
	}
}
Test("tooltip caret tracking: a first preview waits only for a place nobody knows", () => _TTK_WithScreen(
	_TPRE_PreviewWaitsOnlyForAnUnknownPlace, Map("_TooltipUiaHostileCache", Map(), "TOOLTIP_POSITION_CACHE_MS", 60000,
		"TOOLTIP_UIA_IDLE_REQUIRED_MS", 200, "TOOLTIP_RENDER_DEBOUNCE_MS", 9)))

_TPRE_PreparedPlaceIsCurrent() {
	Context := Map("Hwnd", 1, "Control", 2, "InputEpoch", 3, "Environment", _TPRB_Receipt())
	Asked := []
	AssertTrue(_TooltipPreparedPositionStillCurrent(0, () => Asked.Push(1)) == true)
	AssertEqual(0, Asked.Length, "without a context there is nothing to check")
	AssertTrue(!_TooltipPreparedPositionStillCurrent(Context, () => 0))
	AssertTrue(!_TooltipPreparedPositionStillCurrent({}, () => Context))
}
Test("tooltip caret tracking: a place without a context needs no check", _TPRE_PreparedPlaceIsCurrent)





; ==============================
; ==============================
; ======= 4/ The prewarm =======
; ==============================
; ==============================

_TPRE_WarmOnce(Timers) {
	global _TooltipPositionWarmStarted, _TooltipPositionRefinement
	Calls := []
	_TTK_WithHooks(Map(UIASW_FollowCaret, (Fn, Ms) => Calls.Push("follow " . (Fn == _TooltipOnCaretPush) . " " . Ms),
		UIASW_UnfollowCaret, () => Calls.Push("unfollow"), RegistryEarlyGet, (Section, Key) => Section . "." . Key), Body)
	Body() {
		AssertTrue(TooltipPositionWarmStart() == true)
		AssertTrue(TooltipPositionWarmStart() == false)
		AssertEqual("follow 1 tooltip.caret_follow_min_interval_ms", _TTK_Join(Calls))
		AssertEqual("444", _TTK_Periods(Timers, _TooltipPositionWarmPump))
		F := _TPR_Fixture()
		_TooltipPositionRefinement := F.Owner
		TooltipPositionWarmStop()
		AssertEqual("0,0,1", _TTK_Join([_TooltipPositionWarmStarted, _TooltipPositionRefinement, F.Owner.Stopped]))
		AssertEqual("444,0", _TTK_Periods(Timers, _TooltipPositionWarmPump))
		AssertEqual("unfollow", Calls[2])
	}
}
Test("tooltip caret tracking: the prewarm starts once and stops everything", () => _TTK_WithScreen(_TPRE_WarmOnce,
	Map("_TooltipPositionWarmStarted", false, "TOOLTIP_POSITION_WARM_PERIOD_MS", 444)))

_TPRE_PrewarmAdmission(Lines) {
	_TTK_WithScreen(Body, Map("_TooltipPositionWarmStarted", true, "_TooltipUiaHostileCache", Map(),
		"TOOLTIP_POSITION_CACHE_MS", 60000, "TOOLTIP_UIA_IDLE_REQUIRED_MS", 200))
	Body(Timers) {
		global _TooltipPositionWarmStarted, _TooltipPositionRefinement, _TooltipPositionCache, _TooltipUiaHostileCache
		Asked := []
		Context := Map("Hwnd", 7001, "Control", 8001, "ProcName", "ttk.exe", "Environment", _TPRB_Receipt())
		Pump := (Idle := 200, Caret := false, Field := Context, Schedule := (C) => Asked.Push(C)) =>
			_TooltipPositionWarmPump(() => Field, Schedule, () => Caret, () => Idle)
		Pump()
		AssertEqual(1, Asked.Length)
		Assert(Asked[1] == Context)
		Pump(199), Pump(, true), Pump(, , 0)
		_TTK_WhileSuspended(() => Pump())
		_TooltipPositionWarmStarted := false, Pump()
		_TooltipPositionWarmStarted := true
		_TooltipUiaHostileCache := Map("ttk.exe", { Tick: A_TickCount, DurationMs: 60000 }), Pump()
		_TooltipUiaHostileCache := Map()
		AssertEqual(1, Asked.Length, "busy, known, unknown, paused, stopped or silent: nothing is asked")
		_TooltipPositionRefinement := { Stopped: true }
		Pump()
		AssertEqual(2, Asked.Length, "a finished search does not hold the prewarm")
		; A sample is renewed at half its life, before a preview needs it.
		_TooltipPositionCache := Map("hwnd", 7001, "control", 8001, "tick", A_TickCount - 20000,
			"environment", _TPRB_Receipt())
		Pump()
		AssertEqual(2, Asked.Length)
		_TooltipPositionCache["tick"] := A_TickCount - 25000
		Pump()
		AssertEqual(2, Asked.Length)
		_TooltipPositionCache["tick"] := A_TickCount - 30001
		Pump()
		AssertEqual(3, Asked.Length)
		Pump(, , , _TPRB_Throw)
	}
	AssertEqual(1, _TUBC_CountLines(Lines, "Idle position prewarm failed: injected native failure"))
}
Test("tooltip caret tracking: the prewarm asks only while idle and unknown", () => _TUBC_WithLog(_TPRE_PrewarmAdmission))
