; tests/unit/core/ui/tooltip/test_caret_follow.ahk

; ==============================================================================
; MODULE: Tooltip Caret Follow Tests
; DESCRIPTION:
; A tooltip on screen stayed where it was drawn, and its next place waited for
; 200 ms without typing or came from a position up to 600 ms old. The UIA worker
; now pushes the caret when the system announces that it moved. These tests pin
; the subscription, what a push may do, how long a pushed position lives, and
; the worker's filter and rate bound.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Fixtures ===========================
; ===============================================
; ===============================================

; Runs a body over a ready fake worker, and restores every owner it touches.
; @param Body {Func} (Posts) => ; Posts collects [Hwnd, Generation, IntervalMs].
_TCF_WithWorker(Body) {
	global _TooltipPositionCache, _TooltipActiveSurface, _TooltipPositionRefinement
	global _TOOLTIP_MAX_CARET_HEIGHT_PX
	Names := ["handle", "worker_hwnd", "worker_generation", "worker_process_handle", "open_process_fn",
		"start_deadline_fn", "follow_fn", "follow_interval_ms", "follow_generation", "follow_post_fn"]
	Saved := Map()
	for Name in Names
		Saved[Name] := UIASWState.%Name%
	Cache := _TooltipPositionCache
	Surface := _TooltipActiveSurface
	Refinement := _TooltipPositionRefinement
	CaretHeight := _TOOLTIP_MAX_CARET_HEIGHT_PX
	Posts := []
	try {
		_TOOLTIP_MAX_CARET_HEIGHT_PX := 80
		UIASWState.handle := {}
		UIASWState.worker_hwnd := 4242
		UIASWState.worker_generation := 7
		UIASWState.follow_fn := 0
		UIASWState.follow_generation := 0
		UIASWState.follow_post_fn := (Hwnd, Generation, IntervalMs) =>
			(Posts.Push([Hwnd, Generation, IntervalMs]), true)
		_TooltipPositionCache := false
		_TooltipActiveSurface := 0
		_TooltipPositionRefinement := 0
		Body.Call(Posts)
	} finally {
		for Name in Names
			UIASWState.%Name% := Saved[Name]
		_TooltipPositionCache := Cache
		_TooltipActiveSurface := Surface
		_TooltipPositionRefinement := Refinement
		_TOOLTIP_MAX_CARET_HEIGHT_PX := CaretHeight
	}
}

; One push payload of the current subscription.
_TCF_Payload(Version, Generation, Text := "400`n300`n401`n320`nmsaa_caret") {
	return Version . "`n" . Generation . "`n11`n22`n" . Text
}




; ===============================================
; ===============================================
; ======= 2/ Subscription =======================
; ===============================================
; ===============================================

_TCF_SubscriptionFollowsTheWorker(Posts) {
	UIASW_FollowCaret((Push) => true, 16)
	AssertEqual(1, Posts.Length, "a ready worker is told at once")
	AssertEqual(4242, Posts[1][1])
	AssertEqual(16, Posts[1][3], "the worker receives the rate bound it must keep")
	Feed := UIASW_CaretFeed()
	Assert(Feed != "", "a subscribed ready worker feeds the caret")
	UIASWState.worker_generation := 8
	Assert(UIASW_CaretFeed() != Feed, "another worker is another feed")
	UIASWState.worker_hwnd := 0
	AssertEqual("", UIASW_CaretFeed(), "a worker that is not ready feeds nothing")
	AssertFalse(_UIASW_PostFollow(), "and is told nothing")
	UIASWState.start_deadline_fn := 0
	UIASWState.open_process_fn := (Hwnd, Pid) => 9001
	AssertEqual(1, UIASW_OnWorkerReady(4243, 8, 0, A_ScriptHwnd), "the worker that replaces it is ready")
	AssertEqual(2, Posts.Length, "and is subscribed by its ready handshake")
	AssertEqual(4243, Posts[2][1])
	AssertTrue(UIASW_UnfollowCaret())
	AssertEqual(0, Posts[3][3], "an interval of 0 ends the subscription")
	AssertEqual("", UIASW_CaretFeed())
	AssertFalse(UIASW_UnfollowCaret(), "ending it twice does nothing")
}
Test("tooltip caret follow: the subscription outlives a worker and ends once (caret-tooltip)",
	() => _TCF_WithWorker(_TCF_SubscriptionFollowsTheWorker))

_TCF_OnlyACurrentPushIsTaken(Posts) {
	global UIASW_FOLLOW_PROTOCOL_VERSION
	Taken := []
	UIASW_FollowCaret((Push) => Taken.Push(Push), 16)
	Current := UIASWState.follow_generation
	Version := UIASW_FOLLOW_PROTOCOL_VERSION
	AssertEqual(1, _UIASW_OnCaretPush(4242, _TCF_Payload(Version, Current)))
	AssertEqual(1, Taken.Length)
	AssertEqual(11, Taken[1]["Hwnd"])
	AssertEqual(22, Taken[1]["Control"])
	AssertEqual("400`n300`n401`n320`nmsaa_caret", Taken[1]["Text"])
	AssertEqual(0, _UIASW_OnCaretPush(4242, _TCF_Payload(Version + 1, Current)), "another protocol version")
	AssertEqual(0, _UIASW_OnCaretPush(4242, _TCF_Payload(Version, Current - 1)), "an ended subscription")
	AssertEqual(0, _UIASW_OnCaretPush(999, _TCF_Payload(Version, Current)), "a window that is not the worker")
	AssertEqual(0, _UIASW_OnCaretPush(4242, "1`nx`n11`n22`nnone"), "a malformed header")
	AssertEqual(0, _UIASW_OnCaretPush(4242, "1`n2"), "a truncated payload")
	UIASW_UnfollowCaret()
	AssertEqual(0, _UIASW_OnCaretPush(4242, _TCF_Payload(Version, UIASWState.follow_generation)), "nobody follows")
	AssertEqual(1, Taken.Length, "a refused push reaches no consumer")
}
Test("tooltip caret follow: only a current, well-formed push is taken (caret-tooltip)",
	() => _TCF_WithWorker(_TCF_OnlyACurrentPushIsTaken))




; ===============================================
; ===============================================
; ======= 3/ Position and surface ===============
; ===============================================
; ===============================================

_TCF_PushFeedsThePosition(Posts) {
	global _TooltipPositionCache, UIASW_CARET_PUSH_NONE
	UIASW_FollowCaret(_TooltipOnCaretPush, 16)
	Focus := () => { Hwnd: 11, Control: 22 }
	Push := Map("Hwnd", 11, "Control", 22, "Text", "400`n300`n401`n320`nmsaa_caret")
	AssertFalse(_TooltipOnCaretPush(Push, () => { Hwnd: 11, Control: 23 }))
	AssertFalse(IsObject(_TooltipPositionCache), "a push of a field that lost the focus is dropped")
	_TooltipOnCaretPush(Push, Focus)
	Assert(IsObject(_TooltipPositionCache), "a push of the focused field is the position now")
	AssertEqual("caret", _TooltipPositionCache["type"])
	AssertEqual(UIASW_CaretFeed(), _TooltipPositionCache["feed"])
	_TooltipOnCaretPush(Map("Hwnd", 11, "Control", 22, "Text", UIASW_CARET_PUSH_NONE), Focus)
	AssertFalse(IsObject(_TooltipPositionCache), "a field without a caret keeps no position no event would correct")
	Sampled := Map("feed", "", "origin", "")
	_TooltipPositionCache := Sampled
	_TooltipForgetFedPosition()
	Assert(_TooltipPositionCache == Sampled, "a sampled position keeps its own bound")
}
Test("tooltip caret follow: a push replaces the cached position, and its absence drops it (caret-tooltip)",
	() => _TCF_WithWorker(_TCF_PushFeedsThePosition))

_TCF_FedPositionHasNoAge(Posts) {
	UIASW_FollowCaret((Push) => true, 16)
	Hwnd := A_ScriptHwnd
	DetectHiddenWindows(true)
	Origin := _TooltipWindowOrigin(Hwnd)
	Assert(Origin != "", "the script window has a readable place")
	Fed := Map("feed", UIASW_CaretFeed(), "origin", Origin)
	Assert(_TooltipPositionLifetime(Fed, Hwnd, 600) > 86400000,
		"without a new event the caret did not move, however long ago it was read")
	AssertEqual(600, _TooltipPositionLifetime(Map("feed", "", "origin", ""), Hwnd, 600), "a sample ages")
	AssertEqual(600, _TooltipPositionLifetime(false, Hwnd, 600))
	AssertEqual(600, _TooltipPositionLifetime(Map("feed", Fed["feed"], "origin", "0,0,1,1"), Hwnd, 600),
		"a window that moved took its caret along without an event")
	UIASWState.worker_generation += 1
	AssertEqual(600, _TooltipPositionLifetime(Fed, Hwnd, 600), "a position of a stopped feed ages like a sample")
}
Test("tooltip caret follow: a pushed position ages only once its feed or window changed (caret-tooltip)",
	() => _TCF_WithWorker(_TCF_FedPositionHasNoAge))

_TCF_VisibleSurfaceFollows(Posts) {
	global _TooltipActiveSurface
	Moves := []
	Move := (Surface, Pos) => (Moves.Push(Pos), true)
	AssertFalse(_TooltipFollowTo({ Type: "caret", X: 100, Y: 100, H: 18 }, Move), "nothing on screen, nothing moves")
	Surface := { Generation: 1, Rows: [{ W: 40, H: 20 }], Border: 0, Pos: { X: 0, Y: 0 }, Anchor: 0 }
	_TooltipActiveSurface := Surface
	AssertTrue(_TooltipFollowTo({ Type: "caret", X: 100, Y: 100, H: 18 }, Move))
	AssertTrue(_TooltipFollowTo({ Type: "caret", X: 130, Y: 100, H: 18 }, Move))
	AssertEqual(30, Moves[2].X - Moves[1].X, "the tooltip follows by the caret's own distance")
	AssertEqual(Moves[2].X, Surface.Pos.X)
	AssertFalse(_TooltipFollowTo({ Type: "caret", X: 130, Y: 100, H: 18 }, Move))
	AssertEqual(2, Moves.Length, "an unmoved caret moves no window")
}
Test("tooltip caret follow: the visible surface moves with the caret (caret-tooltip)",
	() => _TCF_WithWorker(_TCF_VisibleSurfaceFollows))

_TCF_BothWindowsMove() {
	Content := Gui("-Caption +ToolWindow +E0x20")
	Border := Gui("-Caption +ToolWindow +E0x20")
	try {
		Surface := { Rows: [{ W: 40, H: 20, Gui: Content }], Border: Border }
		AssertTrue(_TooltipMoveSurface(Surface, { X: 123, Y: 77 }))
		for Window in [Content, Border] {
			Rect := Buffer(16, 0)
			DllCall("User32\GetWindowRect", "Ptr", Window.Hwnd, "Ptr", Rect, "Int")
			AssertEqual(123, NumGet(Rect, 0, "Int"))
			AssertEqual(77, NumGet(Rect, 4, "Int"))
		}
	} finally {
		Content.Destroy()
		Border.Destroy()
	}
}
Test("tooltip caret follow: the content and its border move together (caret-tooltip)",
	_TCF_BothWindowsMove)

_TCF_WaitingPreviewIsDrawnAtOnce(Posts) {
	global _TooltipPositionRefinement, _TooltipGeneration
	F := _TPR_Fixture()
	Request := { Serial: 30, Items: [], Position: { Done: false, Anchor: 0 }, TimerFn: (*) => true }
	Renders := []
	Owner := TooltipPreviewPositionRequest(Request, () => F.State,
		(Fn, Ms) => (Fn == Request.TimerFn ? Renders.Push(Ms) : true),
		(Context, Fn) => _TPR_Request(F, Context, Fn),
		() => true, () => F.Idle, (Items) => true)
	F.State.Surface := Owner.Surface
	F.State.Generation := _TooltipGeneration
	AssertTrue(Owner.Begin())
	_TooltipPositionRefinement := Owner
	_TooltipReleaseWaitingPreview()
	AssertEqual(1, Renders.Length, "the preview is drawn without the 200 ms wait")
	AssertEqual(0, F.Requests, "and without a probe")
	_TooltipReleaseWaitingPreview()
	AssertEqual(1, Renders.Length, "it is released once")
}
Test("tooltip caret follow: a preview waiting for the idle probe is released (caret-tooltip)",
	() => _TCF_WithWorker(_TCF_WaitingPreviewIsDrawnAtOnce))




; ===============================================
; ===============================================
; ======= 4/ Worker =============================
; ===============================================
; ===============================================

; The event filter and the coalescing, in this process: no hook is installed and
; the armed read is cancelled before it runs.
_TCF_WorkerFiltersAndCoalesces() {
	static OBJID_CARET := 0xFFFFFFF8, OBJID_CURSOR := 0xFFFFFFF7
	static EVENT_FOREGROUND := 0x0003, EVENT_FOCUS := 0x8005, EVENT_LOCATION := 0x800B
	try {
		UIASW_WorkerOnWinEvent(0, EVENT_LOCATION, 0, OBJID_CARET, 0, 0, 0)
		AssertFalse(UIASWFollowState.armed, "without a subscription nothing is read")
		UIASWFollowState.generation := 3
		UIASWFollowState.interval_ms := 60000
		UIASWFollowState.last_flush_tick := A_TickCount
		UIASWFollowState.rescope := false
		UIASW_WorkerOnWinEvent(0, EVENT_LOCATION, 0, OBJID_CURSOR, 0, 0, 0)
		UIASW_WorkerOnWinEvent(0, EVENT_LOCATION, 0, 0, 0, 0, 0)
		AssertFalse(UIASWFollowState.armed, "the pointer and moving windows are not the caret")
		UIASW_WorkerOnWinEvent(0, EVENT_LOCATION, 0, OBJID_CARET, 0, 0, 0)
		AssertTrue(UIASWFollowState.armed, "a caret move arms one read")
		loop 100
			UIASW_WorkerOnWinEvent(0, EVENT_LOCATION, 0, OBJID_CARET, 0, 0, 0)
		AssertTrue(UIASWFollowState.armed, "a burst keeps that one")
		AssertFalse(UIASWFollowState.rescope)
		UIASW_WorkerOnWinEvent(0, EVENT_FOREGROUND, 0, 0, 0, 0, 0)
		AssertTrue(UIASWFollowState.rescope, "another window may belong to another process")
	} finally {
		UIASW_WorkerStopFollow()
	}
	AssertFalse(UIASWFollowState.armed, "the end of the subscription cancels the read")
	AssertEqual(0, UIASWFollowState.generation)
}
Test("tooltip caret follow: the worker reads caret moves only, once per window (caret-tooltip)",
	_TCF_WorkerFiltersAndCoalesces)

; The system's own event path, on this process: a caret announced through
; NotifyWinEvent reaches the callback out of context and arms a read.
_TCF_HookDeliversTheCaret() {
	static EVENT_OBJECT_LOCATIONCHANGE := 0x800B, OBJID_CARET := 0xFFFFFFF8
	try {
		UIASWFollowState.generation := 3
		UIASWFollowState.interval_ms := 60000
		UIASWFollowState.last_flush_tick := A_TickCount
		if !UIASWFollowState.callback
			UIASWFollowState.callback := CallbackCreate(UIASW_WorkerOnWinEvent, "F", 7)
		Hook := UIASW_WorkerHookEvent(EVENT_OBJECT_LOCATIONCHANGE, DllCall("Kernel32\GetCurrentProcessId", "UInt"))
		Assert(Hook != 0, "Windows installs the hook of one process")
		UIASWFollowState.process_hooks.Push(Hook)
		DllCall("User32\NotifyWinEvent", "UInt", EVENT_OBJECT_LOCATIONCHANGE, "Ptr", A_ScriptHwnd,
			"Int", OBJID_CARET - 0x100000000, "Int", 0)
		Started := A_TickCount
		while !UIASWFollowState.armed && A_TickCount - Started < 2000
			Sleep(10)
		AssertTrue(UIASWFollowState.armed, "the announced caret move arms one read")
	} finally {
		UIASW_WorkerStopFollow()
	}
	AssertEqual(0, UIASWFollowState.process_hooks.Length, "the end of the subscription removes its hooks")
}
Test("tooltip caret follow: a system caret event reaches the worker's reader (caret-tooltip)",
	_TCF_HookDeliversTheCaret)

; A push waits while a request that has a deadline is answered.
_TCF_PushWaitsForARequest() {
	Busy := UIASWWorkerState.busy
	try {
		UIASWWorkerState.busy := true
		UIASWFollowState.generation := 3
		UIASWFollowState.interval_ms := 60000
		UIASWFollowState.sent := "unchanged"
		UIASW_WorkerFlushFollow()
		AssertTrue(UIASWFollowState.armed, "the read is put off, not dropped")
		AssertEqual("unchanged", UIASWFollowState.sent)
	} finally {
		UIASWWorkerState.busy := Busy
		UIASW_WorkerStopFollow()
	}
}
Test("tooltip caret follow: a push never lengthens a request being answered (caret-tooltip)",
	_TCF_PushWaitsForARequest)

; The monitors in both coordinate spaces, on whatever this machine has.
_TCF_MonitorSpacesArePaired() {
	Spaces := _TooltipMonitorSpaces()
	Assert(Spaces.Length = 0 || Spaces.Length = MonitorGetCount(), "one pair for each monitor, or one space")
	for Space in Spaces
		Assert(Space.Physical.W > 0 && Space.Driver.W > 0 && Space.Physical.H > 0 && Space.Driver.H > 0)
}
Test("tooltip caret follow: every monitor has its rectangle in both coordinate spaces (caret-tooltip)",
	_TCF_MonitorSpacesArePaired)
