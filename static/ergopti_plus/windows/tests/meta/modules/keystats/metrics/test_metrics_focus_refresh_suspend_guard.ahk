; static/ergopti_plus/windows/tests/meta/modules/keystats/metrics/test_metrics_focus_refresh_suspend_guard.ahk

; ==============================================================================
; MODULE: Metrics Focus-Refresh Suspend Guard Meta Test
; DESCRIPTION:
; Static source guard for finding F-06 (metrics-focus-poll-bypasses-suspend),
; audit 2026-07-20 second pass.
;
; A generation-bound callback delegates to MF_RefreshFocus as a REPEATING
; SetTimer at MF_FOCUS_TTL_MS (50 ms), acquiring one bounded canonical focus
; snapshot. The previous lifecycle had
; three compounding defects:
;   1. no A_IsSuspended guard  — SetTimer callbacks bypass native Suspend, which
;      only disarms hotkeys, so it probed the foreground window 20x/second for
;      the entire pause. Even a bounded probe still observes the foreground and
;      shares the keyboard-dispatch thread. This violates « pause = tout
;      éteint » and is privacy-relevant.
;   2. no exact cancel site    — there was exactly one repeating timer arm and
;      no cancellation of that timer’s exact callback identity, so it ran for
;      the whole process lifetime. A shared callback would also let a stale
;      Stop cancel a newer Start during a rapid pause/resume transition.
;   3. armed unconditionally   — MF_StartFocusRefresh() sat OUTSIDE the
;      `if MetricsShortcuts.enabled` guard, so users with metrics disabled paid
;      the poll for a cache whose only reader (MF_ShouldFilter) never runs.
;
; Structural checks retain timer ownership and acquisition ordering. The real
; capture predicate is also exercised through all four independent pause states;
; the native sampler child tests separately prove publication and resume.
;
; NOTE on shape: this test deliberately asserts the invariant across the whole
; suspend-reactor CLASS (guard + cancel + re-arm), not just the one line that
; was missing. Five findings in this audit exist because a guard test named the
; site that was fixed instead of enumerating the class it belongs to.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================================================
; ========================================================
; ======= 1/ The tick owns the bounded acquisition =======
; ========================================================
; ========================================================

; The pause refusals before and after the acquisition are called under a real
; Suspend in tests/unit/core/ui/windows/test_bounded_focus_snapshot.ahk; that
; test injects the acquisition, so the production default stays a source read.
_MFS_TickOwnsBoundedAcquisition() {
	NativeBody := _DriverFuncBody("_MF_RefreshFocusNonCritical")
	Assert(NativeBody != "" && InStr(NativeBody,
		"WICaptureBoundedFocusSnapshot") > 0,
		"the delegated refresh must still own the bounded foreground acquisition")
}
Test("metrics: the focus refresh owns the bounded foreground acquisition (F-06)", _MFS_TickOwnsBoundedAcquisition)





; ==========================================================
; ==========================================================
; ======= 2/ The repeating timer must be cancellable =======
; ==========================================================
; ==========================================================

_MFS_PollIsCancellable() {
	Start := _DriverFuncBody("MF_StartFocusRefresh")
	Stop := _DriverFuncBody("MF_StopFocusRefresh")
	Tick := _DriverFuncBody("_MF_FocusTimerTick")
	Assert(Start != "" && Stop != "" && Tick != "",
		"the focus refresh lifecycle must expose start, stop, and generation-bound tick functions")

	Pending := InStr(Start, 'failure_reason: "refresh_pending"')
	PendingPublish := InStr(Start, "_MF_ApplyFocusStateLocked(PendingState)")
	Bind := InStr(Start, "_MF_FocusTimerTick.Bind(StartGeneration)")
	Store := InStr(Start, "MetricsFocusCache.timer_fn := FocusTimerFn")
	; The interval is the fast poll, or the slow safety net while system focus events drive the cache.
	Arm := InStr(Start, "TimerSetCallback(FocusTimerFn, EventsLive ? MF_FOCUS_FALLBACK_POLL_MS : MF_FOCUS_TTL_MS)")
	Assert(Pending > 0 && PendingPublish > Pending && Bind > PendingPublish
		&& Store > Bind && Arm > Store,
		"each start must publish a fail-closed pending barrier, bind its lifecycle generation, publish that exact callback identity, then arm it — a shared timer callback lets stale stop/start work target the wrong owner")

	Capture := InStr(Stop, "FocusTimerFn := MetricsFocusCache.timer_fn")
	Clear := InStr(Stop, "MetricsFocusCache.timer_fn := 0")
	Cancel := InStr(Stop, "NativeCancelFn.Call(FocusTimerFn)")
	Assert(Capture > 0 && Cancel > Capture && Clear > Cancel,
		"stop must retain the exact timer identity until native cancellation succeeds — otherwise failure loses cleanup ownership and resume can arm a duplicate poll")

	Assert(InStr(Tick, "MetricsFocusCache.lifecycle_generation = OwnerGeneration") > 0,
		"a queued callback from an older lifecycle must verify its owner generation before acquiring focus")
	Assert(InStr(Stop, 'failure_reason: "refresh_stopped"') > 0
		&& InStr(Stop, "_MF_ApplyFocusStateLocked(StoppedState)") > 0,
		"stop must publish an invalid canonical snapshot before native Suspend can lift; otherwise an early resumed keystroke can reuse the pre-pause window identity")
}
Test("metrics: the focus poll has generation-bound arm/cancel ownership (F-06)", _MFS_PollIsCancellable)





; =========================================================
; =========================================================
; ======= 3/ Suspend stops it and resume re-arms it =======
; =========================================================
; =========================================================

; Both halves matter and fail in opposite directions: without the stop, a paused
; driver keeps probing (leak); without the re-arm, the cache freezes after the
; first pause and every metrics privacy filter reads a stale foreground window
; for the rest of the session (dead feature).
_MFS_SuspendReactorOwnsThePoll() {
	Enter := _DriverFuncBody("Ergopti_OnSuspendEnter")
	Assert(Enter != "", "Ergopti_OnSuspendEnter must exist in core/lifecycle/engine/lifecycle.ahk")
	Assert(InStr(Enter, "MF_StopFocusRefresh") > 0,
		"Ergopti_OnSuspendEnter must stop the metrics focus poll, like it already stops the LLM pointer watch and the updater async checks — all three are timers that bypass native Suspend")

	Resume := _DriverFuncBody("Ergopti_OnSuspendResume")
	Assert(Resume != "", "Ergopti_OnSuspendResume must exist in core/lifecycle/engine/lifecycle.ahk")
	Assert(InStr(Resume, "MF_StartFocusRefresh") > 0,
		"Ergopti_OnSuspendResume must re-arm the metrics focus poll — a stop with no matching re-arm leaves the focus cache frozen after the first pause, so every metrics privacy filter reads a stale foreground window for the rest of the session")
}
Test("metrics: suspend stops and resume re-arms the focus poll (F-06)", _MFS_SuspendReactorOwnsThePoll)





; =============================================================
; =============================================================
; ======= 4/ The poll is gated on its consuming feature =======
; =============================================================
; =============================================================

; The cache has exactly ONE reader, MF_ShouldFilter, which only runs when the
; keystats/metrics feature is on. Arming the poll unconditionally made users
; with metrics disabled pay 20 foreground metadata probes a second for data
; nothing reads.
_MFS_PollIsFeatureGated() {
	; Helper read, never a pinned path (a CI ratchet caps those at 20). Each
	; file’s content is contiguous inside the concatenation, so anchoring on two
	; tokens unique to the boot block isolates it without knowing which file it
	; lives in. Comment-stripped so prose mentioning these tokens cannot satisfy
	; the assertion.
	Src := _DriverSourceNoComments()

	; The boot metrics block opens with this debug line and closes past KL_Init;
	; both strings appear exactly once in the driver.
	GatePos := InStr(Src, 'LoggerDebug("Startup", "Metrics enabled')
	Assert(GatePos > 0,
		"prerequisite: the boot metrics gate must still open with its `Metrics enabled` debug line — update this anchor if that log message was reworded")

	InitPos := InStr(Src, "KL_Init(", , GatePos)
	Assert(InitPos > GatePos,
		"prerequisite: KL_Init() must follow the metrics gate — it is the consumer that reads the focus cache")

	Segment := SubStr(Src, GatePos, InitPos - GatePos)
	Assert(InStr(Segment, "MF_StartFocusRefresh()") > 0,
		"the boot-time MF_StartFocusRefresh() must sit INSIDE the `if MetricsShortcuts.enabled` block and BEFORE KL_Init — the focus cache's only reader is MF_ShouldFilter, so with metrics off the poll probes metadata nobody reads, and arming it after KL_Init would leave the first events reading an empty cache")
}
Test("metrics: the focus poll is gated on MetricsShortcuts.enabled (F-06)", _MFS_PollIsFeatureGated)

; Sensor sampling delegates to the collection gate, which also owns native Suspend.
; The other recurring ticks still own their direct native pause checks.
_ATG_MetricsTicksGatedOnSuspend() {
	; Move-resilient: locate each tick function across the whole driver source
	; via the framework helper rather than a pinned per-module path.
	; KL_CaptureHeld() is the shared capture gate: driver suspension OR the
	; user's collection pause; _MFS_CaptureGateKeepsBothPauseCauses below calls
	; it under a real Suspend. KL_Hook_Tick and KL_Hook_LivePush run under a
	; real Suspend in tests/unit/modules/keystats/test_keystats_hook_tick_pause.ahk.
	; The ingest
	; tick re-checks the pause inside its journal scope, so its admission guard
	; cannot be observed apart from the second one and stays a source read.
	Body := _DriverFuncBody("KL_IngestOnce")
	Assert(Body != "", "KL_IngestOnce( must exist")
	Assert(InStr(Body, "A_IsSuspended") > 0 || InStr(Body, "KL_CaptureHeld()") > 0,
		"KL_IngestOnce( must early-return on A_IsSuspended or KL_CaptureHeld() so metrics timers go quiet while paused (metrics-timers-bypass-pause)")
	Sensor := _StripFullLineComments(_DriverFuncBody("KL_Sensors_Tick"))
	Assert(Sensor != "", "KL_Sensors_Tick() must exist")
	Gate := InStr(Sensor, "KL_CaptureHeld()")
	Filter := InStr(Sensor, "MF_ShouldFilter()")
	Native := InStr(Sensor, "DllCall(")
	Publish := InStr(Sensor, "KL_LogSystemEvent(")
	Assert(Gate > 0 && Filter > Gate && Native > Gate && Publish > Gate,
		"the real collection pause gate must precede sensor filtering, native acquisition and publication")
}
Test("metrics: the recurring keystats/metrics ticks gate on A_IsSuspended (metrics-timers-bypass-pause)", _ATG_MetricsTicksGatedOnSuspend)

_MFS_CaptureGateKeepsBothPauseCauses() {
	WasSuspended := A_IsSuspended
	CollectionWasSuspended := KLCollection.suspended
	try {
		Suspend(false)
		KLCollection.suspended := false
		AssertFalse(KL_CaptureHeld(), "neither pause must leave capture available")
		KLCollection.suspended := true
		AssertTrue(KL_CaptureHeld(), "the independent metrics pause must hold capture")
		Suspend(true)
		AssertTrue(KL_CaptureHeld(), "the combined pauses must retain the hold")
		KLCollection.suspended := false
		AssertTrue(KL_CaptureHeld(), "the driver pause alone must still hold capture")
	} finally {
		KLCollection.suspended := CollectionWasSuspended
		Suspend(WasSuspended)
	}
}
Test("metrics: the real capture gate retains both independent pause causes (metrics-capture-pause-owner)",
	_MFS_CaptureGateKeepsBothPauseCauses)





; ======================================================
; ======================================================
; ======= 3/ System focus events drive the cache =======
; ======================================================
; ======================================================

_MFS_WithEventState(Body) {
	Saved := [MetricsFocusCache.running, MetricsFocusCache.event_mode,
		MetricsFocusCache.event_refresh_pending, MetricsFocusCache.state]
	try Body.Call()
	finally {
		SetTimer(_MF_FocusEventRefresh, 0)
		MetricsFocusCache.running := Saved[1]
		MetricsFocusCache.event_mode := Saved[2]
		MetricsFocusCache.event_refresh_pending := Saved[3]
		MetricsFocusCache.state := Saved[4]
	}
}

_MFS_EventHandlerFiltersAndCoalesces() {
	Counts := _PerfCountersOwner().Counts
	_Body() {
		Foreground := DllCall("User32\GetForegroundWindow", "Ptr")
		MetricsFocusCache.running := false
		MetricsFocusCache.event_refresh_pending := false
		_MF_FocusWinEvent(0, MF_EVENT_SYSTEM_FOREGROUND, 1, 0, 0, 0, 0)
		AssertFalse(MetricsFocusCache.event_refresh_pending, "a stopped cache ignores events")
		MetricsFocusCache.running := true
		Before := Counts.Get("metrics.focus_event", 0)
		_MF_FocusWinEvent(0, MF_EVENT_SYSTEM_FOREGROUND, 1, 0, 0, 0, 0)
		AssertTrue(MetricsFocusCache.event_refresh_pending, "a foreground change schedules one refresh")
		_MF_FocusWinEvent(0, MF_EVENT_SYSTEM_FOREGROUND, 2, 0, 0, 0, 0)
		AssertTrue(Counts.Get("metrics.focus_event", 0) >= Before + 2, "both foreground events are counted")
		AssertTrue(MetricsFocusCache.event_refresh_pending, "the burst is still one pending refresh")
	}
	_MFS_WithEventState(_Body)
}
Test("metrics: focus events are filtered to real focus changes and coalesced into one refresh (metrics-focus-events)",
	_MFS_EventHandlerFiltersAndCoalesces)

_MFS_EventHooksLifecycle() {
	AssertTrue(_MF_StopFocusWinEvents(), "stopping with no hooks is a clean no-op")
	if IsSet(_AHK_DRY_RUN)
		AssertFalse(_MF_StartFocusWinEvents(), "the dry-run harness keeps the 50 ms poll")
	_Body() {
		AssertTrue(_MF_StartFocusWinEvents(true), "the foreground hook installs")
		AssertTrue(MetricsFocusCache.event_mode)
		AssertEqual(1, MetricsFocusCache.hooks.Length, "the foreground event only: no system-wide name-change hook")
		; The native callback ABI: seven arguments, as the system delivers them.
		MetricsFocusCache.running := true
		MetricsFocusCache.event_refresh_pending := false
		DllCall(MetricsFocusCache.event_callback, "Ptr", 0, "UInt", MF_EVENT_SYSTEM_FOREGROUND, "Ptr", 1,
			"Int", 0, "Int", 0, "UInt", 0, "UInt", 0)
		AssertTrue(MetricsFocusCache.event_refresh_pending, "the installed native callback reaches the handler")
		MetricsFocusCache.running := false
		AssertTrue(_MF_StartFocusWinEvents(true), "a second start is idempotent")
		AssertEqual(1, MetricsFocusCache.hooks.Length, "and installs nothing more")
		AssertTrue(_MF_StopFocusWinEvents(), "every hook is removed")
		AssertFalse(MetricsFocusCache.event_mode)
		AssertEqual(0, MetricsFocusCache.hooks.Length)
		AssertEqual(0, MetricsFocusCache.event_callback)
	}
	_MFS_WithEventState(_Body)
	_MF_StopFocusWinEvents()
}
Test("metrics: the focus event hooks install once and are fully removed on stop (metrics-focus-events)",
	_MFS_EventHooksLifecycle)

_MFS_ReadRefreshesOnlyWhenEventsDriveTheCache() {
	Counts := _PerfCountersOwner().Counts
	_Body() {
		Foreground := DllCall("User32\GetForegroundWindow", "Ptr")
		MetricsFocusCache.running := false
		MetricsFocusCache.state := {valid: true, last_at: A_TickCount, hwnd: Foreground + 777, process_name: "x.exe",
			title: "t", class: "c", failure_reason: "", timed_out: false}
		MetricsFocusCache.event_mode := false
		Before := Counts.Get("metrics.focus_read_refresh", 0)
		MF_GetFocusSnapshot()
		AssertEqual(Before, Counts.Get("metrics.focus_read_refresh", 0), "polling mode reads the cache as before")
		MetricsFocusCache.event_mode := true
		MF_GetFocusSnapshot()
		AssertEqual(Before + 1, Counts.Get("metrics.focus_read_refresh", 0),
			"event mode re-checks a snapshot whose window is no longer the foreground")
		MetricsFocusCache.state := {valid: false, last_at: A_TickCount, hwnd: 0, process_name: "", title: "",
			class: "", failure_reason: "process_unavailable", timed_out: false}
		Mid := Counts.Get("metrics.focus_read_refresh", 0)
		MF_GetFocusSnapshot()
		AssertEqual(Mid, Counts.Get("metrics.focus_read_refresh", 0),
			"an invalid snapshot is already fail-closed and is not re-probed on every read")
	}
	_MFS_WithEventState(_Body)
}
Test("metrics: a read re-checks a stale foreground only while events drive the cache (metrics-focus-events)",
	_MFS_ReadRefreshesOnlyWhenEventsDriveTheCache)

; Field report #119: a system-wide EVENT_OBJECT_NAMECHANGE hook received every
; name change of every process, by the thousand per second from a browser with
; its accessibility tree on, on the thread that answers the keyboard hook.
_MFS_NoSystemWideNameChangeHook() {
	Start := _DriverFuncBody("_MF_StartFocusWinEvents")
	Assert(Start != "", "the hook installer is found")
	AssertFalse(InStr(Start, "NAMECHANGE") || InStr(Start, "0x800C"),
		"the focus cache subscribes to no system-wide name-change event")
}
Test("metrics: the focus cache hooks no system-wide name change (issue-119-winevent-flood)",
	_MFS_NoSystemWideNameChangeHook)

_MFS_ReadCatchesATitleChange() {
	Counts := _PerfCountersOwner().Counts
	SavedRead := MetricsFocusCache.title_read_fn
	SavedChecked := MetricsFocusCache.title_checked_at
	Reads := []
	Caption := "same"
	MetricsFocusCache.title_read_fn := (Hwnd) => (Reads.Push(Hwnd), { ok: true, title: Caption, timed_out: false })
	_Body() {
		Foreground := DllCall("User32\GetForegroundWindow", "Ptr")
		if !Foreground
			return
		MetricsFocusCache.running := false
		MetricsFocusCache.event_mode := true
		Old := A_TickCount - 10 * MF_FOCUS_TTL_MS
		Seed := () => (MetricsFocusCache.state := {valid: true, last_at: Old, hwnd: Foreground,
			process_name: "x.exe", title: "same", class: "c", failure_reason: "", timed_out: false},
			MetricsFocusCache.title_checked_at := Old)
		Seed()
		Before := Counts.Get("metrics.focus_read_refresh", 0)
		MF_GetFocusSnapshot()
		AssertEqual(1, Reads.Length, "a snapshot older than the freshness gate compares the caption")
		AssertEqual(Before, Counts.Get("metrics.focus_read_refresh", 0), "an unchanged caption keeps the snapshot")
		MF_GetFocusSnapshot()
		AssertEqual(1, Reads.Length, "the caption is read at most once per freshness interval")
		Seed()
		Caption := "InPrivate"
		MF_GetFocusSnapshot()
		AssertEqual(Before + 1, Counts.Get("metrics.focus_read_refresh", 0),
			"a changed caption refreshes the snapshot at the read, without any name-change event")
		Seed()
		MetricsFocusCache.title_read_fn := (*) => { ok: false, title: "", timed_out: false }
		MF_GetFocusSnapshot()
		AssertEqual(Before + 2, Counts.Get("metrics.focus_read_refresh", 0), "an unreadable caption refreshes (fail-closed)")
	}
	try _MFS_WithEventState(_Body)
	finally {
		MetricsFocusCache.title_read_fn := SavedRead
		MetricsFocusCache.title_checked_at := SavedChecked
	}
}
Test("metrics: a read catches a title change without a name-change hook (issue-119-winevent-flood)",
	_MFS_ReadCatchesATitleChange)

_MFS_StopAlwaysRemovesTheHooks() {
	Stop := _DriverFuncBody("MF_StopFocusRefresh")
	Start := _DriverFuncBody("MF_StartFocusRefresh")
	Assert(InStr(Stop, "_MF_StopFocusWinEvents()") > 0
		&& InStr(Stop, "_MF_StopFocusWinEvents()") < InStr(Stop, "NativeCancelFn.Call(FocusTimerFn)"),
		"stop removes the focus hooks before it cancels the timer, so no event outlives the lifecycle")
	Assert(InStr(Start, "_MF_StartFocusWinEvents()") > 0
		&& InStr(Start, "_MF_StartFocusWinEvents()") < InStr(Start, "TimerSetCallback(FocusTimerFn, EventsLive"),
		"the interval is chosen after the hooks are known to be live")
	Assert(InStr(Start, "_MF_StopFocusWinEvents()") > InStr(Start, "TimerSetCallback(FocusTimerFn, EventsLive"),
		"a failed arm releases the hooks it installed")
}
Test("metrics: the lifecycle installs the hooks before choosing the interval and removes them on stop (metrics-focus-events)",
	_MFS_StopAlwaysRemovesTheHooks)


_MFRSG_PartialHookCleanup() {
	Freed := []
	Removed := []
	Free := (Address) => Freed.Push(Address)
	AssertFalse(_MF_ReleaseFocusHooks([101], 202, (*) => false, Free))
	AssertEqual(0, Freed.Length, "a hook that survived partial installation keeps its callback")
	AssertTrue(_MF_ReleaseFocusHooks([101, 102], 202,
		(Handle) => (Removed.Push(Handle), true), Free))
	AssertEqual(2, Removed.Length, "every installed hook is removed")
	AssertEqual(1, Freed.Length, "only successful removal permits callback release")
	AssertEqual(202, Freed[1], "the callback released belongs to these hooks")
}
Test("metrics focus: partial hook cleanup retains live callbacks (focus-hook-partial-cleanup)",
	_MFRSG_PartialHookCleanup)


_MFRSG_FailedCleanupCanRetry() {
	SavedHooks := MetricsFocusCache.hooks
	SavedCallback := MetricsFocusCache.event_callback
	SavedMode := MetricsFocusCache.event_mode
	SavedPending := MetricsFocusCache.event_refresh_pending
	Freed := []
	try {
		MetricsFocusCache.hooks := [101, 102]
		MetricsFocusCache.event_callback := 202
		MetricsFocusCache.event_mode := false
		AssertFalse(_MF_StopFocusWinEvents((Hook) => Hook == 101, (Address) => Freed.Push(Address)))
		AssertEqual(1, MetricsFocusCache.hooks.Length, "only the refused hook remains owned")
		AssertEqual(102, MetricsFocusCache.hooks[1])
		AssertEqual(202, MetricsFocusCache.event_callback, "cleanup debt retains its callback")
		AssertEqual(0, Freed.Length)
		AssertTrue(_MF_StopFocusWinEvents((*) => true, (Address) => Freed.Push(Address)))
		AssertEqual(0, MetricsFocusCache.hooks.Length)
		AssertEqual(1, Freed.Length, "a later cleanup can release the callback exactly once")
	} finally {
		MetricsFocusCache.hooks := SavedHooks
		MetricsFocusCache.event_callback := SavedCallback
		MetricsFocusCache.event_mode := SavedMode
		MetricsFocusCache.event_refresh_pending := SavedPending
	}
}
Test("metrics focus: failed hook cleanup remains retryable (focus-hook-cleanup-retry)",
	_MFRSG_FailedCleanupCanRetry)
