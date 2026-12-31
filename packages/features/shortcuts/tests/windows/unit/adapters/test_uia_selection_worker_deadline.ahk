; tests/unit/shortcuts/adapters/test_uia_selection_worker_deadline.ahk

; ==============================================================================
; MODULE: UIA Selection Worker Deadline Tests
; DESCRIPTION:
; Behavioral regression coverage for AHK-02. A fake worker deliberately never
; completes; the real controller must return without waiting, kill that worker
; at the 60 ms owner deadline and reject every late result. Context vectors also
; prove that HWND, focused-control HWND and physical-input generation are all
; required before a snapshot can be published.
; ==============================================================================

#Requires AutoHotkey v2.0+

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ===================================
; ===================================
; ======= 1/ Fake worker seam =======
; ===================================
; ===================================

global _UIASW_TestTerminateCount := 0
global _UIASW_TestTerminals := []
global _UIASW_TestSpawnCount := 0
global _UIASW_TestSpawnArgs := []
global _UIASW_TestRequestCode := 0
global _UIASW_TestLiveTooltipContext := 0

_UIASW_TestFakeHandle() {
	Handle := {}
	_Start(*) {
		return true
	}
	_Terminate(*) {
		global _UIASW_TestTerminateCount
		_UIASW_TestTerminateCount += 1
		return true
	}
	_ProcessId(*) {
		return 5151
	}
	Handle.start := _Start
	Handle.terminate := _Terminate
	Handle.terminateAsync := _Terminate
	Handle.processId := _ProcessId
	return Handle
}

_UIASW_TestPost(WorkerHwnd, RequestGeneration, MaxTextChars) {
	global _UIASW_TestRequestCode
	_UIASW_TestRequestCode := MaxTextChars
	; Intentionally never completes: the real deadline owns this fake stall.
	return WorkerHwnd = 4242 && RequestGeneration > 0 && MaxTextChars > 0
}

_UIASW_TestSpawn(Executable, Args, Done, OnChunk?) {
	global _UIASW_TestSpawnCount, _UIASW_TestSpawnArgs
	_UIASW_TestSpawnCount += 1
	_UIASW_TestSpawnArgs := Args
	return _UIASW_TestFakeHandle()
}

_UIASW_TestOpenProcess(WorkerHwnd, ExpectedRootPid) {
	return WorkerHwnd && ExpectedRootPid = 5151 ? 9001 : 0
}

_UIASW_TestTerminateProcess(ProcessHandle) {
	global _UIASW_TestTerminateCount
	_UIASW_TestTerminateCount += 1
	return ProcessHandle = 9001
}

_UIASW_TestCloseProcess(ProcessHandle) {
	return ProcessHandle = 9001
}

_UIASW_TestTerminal(Status, Context, Result) {
	global _UIASW_TestTerminals
	_UIASW_TestTerminals.Push(Status)
}

_UIASW_TestQpcMs() {
	static Frequency := 0
	if !Frequency
		DllCall("QueryPerformanceFrequency", "Int64*", &Frequency)
	Counter := 0
	DllCall("QueryPerformanceCounter", "Int64*", &Counter)
	return Counter * 1000.0 / Frequency
}





; ========================================
; ========================================
; ======= 2/ Deadline behavior ==========
; ========================================
; ========================================

_UIASW_StalledWorkerCannotBlockDispatcher() {
	global _UIASW_TestTerminateCount, _UIASW_TestTerminals
	OldHandle := UIASWState.handle
	OldHwnd := UIASWState.worker_hwnd
	OldProcessHandle := UIASWState.worker_process_handle
	OldWorkerGeneration := UIASWState.worker_generation
	OldRequestGeneration := UIASWState.request_generation
	OldPending := UIASWState.pending
	OldPost := UIASWState.post_fn
	try {
		_UIASW_TestTerminateCount := 0
		_UIASW_TestTerminals := []
		UIASWState.handle := _UIASW_TestFakeHandle()
		UIASWState.worker_hwnd := 4242
		UIASWState.worker_process_handle := 0
		UIASWState.worker_generation := 73
		UIASWState.request_generation := 0
		UIASWState.pending := 0
		UIASWState.post_fn := _UIASW_TestPost
		Context := Map("Hwnd", 11, "Control", 22, "InputEpoch", 33, "ProcName", "stall.exe")

		; The fastest of three posts is the driver's own cost: a slower one was interrupted
		; by the host. The third stays pending and meets its real deadline.
		DispatchMs := 0
		TestTimersHeld(PostThreeTimes)
		Assert(DispatchMs < 5.0,
			"posting a UIA request must return within 5 ms instead of executing COM on the keyboard thread (observed " . Round(DispatchMs, 3) . " ms)")

		Sleep(UIASW_DEADLINE_MS + 100)
		Assert(_UIASW_TestTerminateCount = 1,
			"the 60 ms deadline must terminate exactly one stalled worker process")
		Assert(_UIASW_TestTerminals.Length = 1 && _UIASW_TestTerminals[1] = "timeout",
			"a stalled request must receive exactly one timeout terminal")
		Assert(!IsObject(UIASWState.pending),
			"timeout must retire request ownership before terminating the worker")
		Assert(!UIASW_Complete(1, 73, "ok",
			Map("Status", "ok", "Hwnd", 11, "Control", 22, "Text", "late")),
			"a result arriving after timeout must be stale and unable to publish")
		Assert(_UIASW_TestTerminals.Length = 1,
			"a late result must not emit a second terminal")

		PostThreeTimes() {
			loop 3 {
				UIASWState.request_generation := 0
				Started := _UIASW_TestQpcMs()
				Accepted := UIASW_Request(Context, _UIASW_TestTerminal)
				Spent := _UIASW_TestQpcMs() - Started
				Assert(Accepted, "the fake UIA worker request must be accepted")
				DispatchMs := A_Index = 1 ? Spent : Min(DispatchMs, Spent)
				Assert(IsObject(UIASWState.pending) && _UIASW_TestTerminals.Length = 0,
					"the post must return before the provider has answered")
				if A_Index < 3 {
					Assert(UIASW_Complete(1, 73, "canceled", Map(), false), "the post must release its request")
					_UIASW_TestTerminals := []
				}
			}
		}
	} finally {
		if IsObject(UIASWState.pending)
			UIASW_Stop("canceled")
		UIASWState.handle := OldHandle
		UIASWState.worker_hwnd := OldHwnd
		UIASWState.worker_process_handle := OldProcessHandle
		UIASWState.worker_generation := OldWorkerGeneration
		UIASWState.request_generation := OldRequestGeneration
		UIASWState.pending := OldPending
		UIASWState.post_fn := OldPost
	}
}

Test("UIA worker: a stalled provider is killed without blocking dispatch (uia-worker-deadline)",
	_UIASW_StalledWorkerCannotBlockDispatcher)

_UIASW_PasswordRequestUsesIsolatedProtocolCode() {
	global _UIASW_TestRequestCode, UIASW_PASSWORD_REQUEST_CODE
	global UIASW_BOUNDS_REQUEST_CODE
	OldHandle := UIASWState.handle
	OldHwnd := UIASWState.worker_hwnd
	OldProcessHandle := UIASWState.worker_process_handle
	OldWorkerGeneration := UIASWState.worker_generation
	OldRequestGeneration := UIASWState.request_generation
	OldPending := UIASWState.pending
	OldPost := UIASWState.post_fn
	try {
		_UIASW_TestRequestCode := 0
		UIASWState.handle := _UIASW_TestFakeHandle()
		UIASWState.worker_hwnd := 4242
		UIASWState.worker_process_handle := 0
		UIASWState.worker_generation := 81
		UIASWState.request_generation := 0
		UIASWState.pending := 0
		UIASWState.post_fn := _UIASW_TestPost
		Context := Map("Hwnd", 11, "Control", 22,
			"InputEpoch", 33, "ProcName", "password.exe")

		Assert(UIASW_RequestPassword(Context, _UIASW_TestTerminal),
			"the ready worker must accept a password request")
		Assert(_UIASW_TestRequestCode = UIASW_PASSWORD_REQUEST_CODE,
			"password probes need a transport code outside the selection-length domain")
		Pending := UIASWState.pending
		Assert(UIASW_Complete(Pending["request_generation"],
			Pending["worker_generation"], "canceled", Map(), false),
			"the test request must release through its exact terminal owner")

		Assert(UIASW_RequestBounds(Context, _UIASW_TestTerminal),
			"the ready worker must accept a bounds request")
		Assert(_UIASW_TestRequestCode = UIASW_BOUNDS_REQUEST_CODE
			&& UIASW_BOUNDS_REQUEST_CODE != UIASW_PASSWORD_REQUEST_CODE,
			"bounds probes need their own transport code outside every other request domain")
		Pending := UIASWState.pending
		Assert(UIASW_Complete(Pending["request_generation"],
			Pending["worker_generation"], "canceled", Map(), false),
			"the bounds request must release through its exact terminal owner")
	} finally {
		if IsObject(UIASWState.pending) {
			Pending := UIASWState.pending
			UIASW_Complete(Pending["request_generation"],
				Pending["worker_generation"], "canceled", Map(), false)
		}
		UIASWState.handle := OldHandle
		UIASWState.worker_hwnd := OldHwnd
		UIASWState.worker_process_handle := OldProcessHandle
		UIASWState.worker_generation := OldWorkerGeneration
		UIASWState.request_generation := OldRequestGeneration
		UIASWState.pending := OldPending
		UIASWState.post_fn := OldPost
	}
}
Test("UIA worker: password and bounds probes use isolated request protocols (password-uia-process-isolation)",
	TestTimersHeld.Bind(_UIASW_PasswordRequestUsesIsolatedProtocolCode))

_UIASW_BoundsPayloadIsStrictlyValidated() {
	Valid := _TooltipParseUiaBounds("ok",
		Map("Text", "10.5`n20`n110.5`n40"))
	Assert(IsObject(Valid) && Valid.l = 10.5 && Valid.t = 20
		&& Valid.r = 110.5 && Valid.b = 40,
		"a complete finite positive-area worker rectangle must be accepted")
	for Payload in [
		"10`n20`n10`n40",
		"10`n20`n110",
		"10`n20`n110`n40`nextra",
		"nan`n20`n110`n40",
		"10`n20`n10000001`n40"
	] {
		Assert(!IsObject(_TooltipParseUiaBounds("ok", Map("Text", Payload))),
			"malformed, degenerate and unbounded worker rectangles must fail closed")
	}
	Assert(!IsObject(_TooltipParseUiaBounds("failed",
		Map("Text", "10`n20`n110`n40"))),
		"a non-ok terminal must not publish a syntactically valid rectangle")
}

Test("UIA worker: tooltip bounds payloads are finite, complete and positive-area",
	_UIASW_BoundsPayloadIsStrictlyValidated)

_UIASW_TestTooltipContext() {
	global _UIASW_TestLiveTooltipContext
	return _UIASW_TestLiveTooltipContext
}

_UIASW_TooltipBoundsRejectChangedMonitorEnvironment() {
	global _UIASW_TestLiveTooltipContext
	global _TooltipPositionCache, _TooltipUiaProbePending
	OldLive := _UIASW_TestLiveTooltipContext
	OldCache := _TooltipPositionCache
	OldPending := _TooltipUiaProbePending
	try {
		Environment := Map("monitor", 1, "work_left", 0, "work_top", 0,
			"work_right", 1920, "work_bottom", 1080, "dpi", 96)
		Context := Map("Hwnd", 11, "Control", 22, "InputEpoch", 33,
			"ProcName", "editor.exe", "Environment", Environment)
		MovedEnvironment := Environment.Clone()
		MovedEnvironment["monitor"] := 2
		_UIASW_TestLiveTooltipContext := Map("Hwnd", 11, "Control", 22,
			"InputEpoch", 33, "ProcName", "editor.exe",
			"Environment", MovedEnvironment)
		Sentinel := Map("sentinel", true)
		_TooltipPositionCache := Sentinel
		_TooltipUiaProbePending := Context
		Result := Map("Hwnd", 11, "Control", 22,
			"Text", "10`n20`n110`n40")

		Assert(!_TooltipOnUiaBoundsTerminal("ok", Context, Result,
			_UIASW_TestTooltipContext),
			"a bounds result measured before a monitor/work-area/DPI change must be stale")
		Assert(_TooltipPositionCache == Sentinel,
			"a stale bounds result must not overwrite the current position cache")
		Assert(!IsObject(_TooltipUiaProbePending),
			"the exact stale terminal must still release its pending owner")
	} finally {
		_UIASW_TestLiveTooltipContext := OldLive
		_TooltipPositionCache := OldCache
		_TooltipUiaProbePending := OldPending
	}
}

Test("UIA worker: tooltip bounds are fenced by monitor, work area and DPI",
	_UIASW_TooltipBoundsRejectChangedMonitorEnvironment)

_UIASW_StartupDeadlineIsOwnedAndBackedOff() {
	global UIASW_START_DEADLINE_MS, UIASW_START_BACKOFF_MS
	global _UIASW_TestTerminateCount, _UIASW_TestSpawnCount, _UIASW_TestSpawnArgs
	OldHandle := UIASWState.handle
	OldHwnd := UIASWState.worker_hwnd
	OldProcessHandle := UIASWState.worker_process_handle
	OldWorkerGeneration := UIASWState.worker_generation
	OldPending := UIASWState.pending
	OldDeadlineFn := UIASWState.start_deadline_fn
	OldFailureTick := UIASWState.start_failure_tick
	OldStartDiagnostic := UIASWState.start_diagnostic
	OldSpawn := UIASWState.spawn_fn
	OldOpenProcess := UIASWState.open_process_fn
	OldTerminateProcess := UIASWState.terminate_process_fn
	OldCloseProcess := UIASWState.close_process_fn
	OldStartDeadlineMs := UIASW_START_DEADLINE_MS
	OldStartBackoffMs := UIASW_START_BACKOFF_MS
	try {
		UIASWState.handle := 0
		UIASWState.worker_hwnd := 0
		UIASWState.worker_process_handle := 0
		UIASWState.pending := 0
		UIASWState.start_deadline_fn := 0
		UIASWState.start_failure_tick := 0
		UIASWState.start_diagnostic := "test reset"
		UIASWState.spawn_fn := _UIASW_TestSpawn
		UIASWState.open_process_fn := _UIASW_TestOpenProcess
		UIASWState.terminate_process_fn := _UIASW_TestTerminateProcess
		UIASWState.close_process_fn := _UIASW_TestCloseProcess
		UIASW_START_DEADLINE_MS := 25
		UIASW_START_BACKOFF_MS := 1000
		_UIASW_TestTerminateCount := 0
		_UIASW_TestSpawnCount := 0
		_UIASW_TestSpawnArgs := []

		; The 25 ms of the start are not spent by the checks made before the worker is ready.
		TestTimersHeld(StartUntilReady)
		Sleep(UIASW_START_DEADLINE_MS + 60)
		Assert(_UIASW_TestTerminateCount = 0 && UIASW_IsReady(),
			"readiness must cancel the startup deadline instead of killing a healthy worker")
		UIASW_Stop("canceled")

		_UIASW_TestTerminateCount := 0
		_UIASW_TestSpawnCount := 0
		Assert(UIASW_Start(), "a second fake worker must start for the timeout branch")
		Sleep(UIASW_START_DEADLINE_MS + 60)
		Assert(_UIASW_TestTerminateCount = 1 && !IsObject(UIASWState.handle),
			"a worker which never announces readiness must be terminated exactly once")
		Assert(UIASWState.start_failure_tick != 0,
			"startup timeout must publish a retry-backoff origin")
		Assert(!UIASW_Start() && _UIASW_TestSpawnCount = 1,
			"poll ticks inside the startup backoff must not create a process storm")

		StartUntilReady() {
			Assert(UIASW_Start(), "a fake UIA worker must enter its startup generation")
			Generation := UIASWState.worker_generation
			HasMinimalEntry := false
			for SpawnArg in _UIASW_TestSpawnArgs {
				if InStr(SpawnArg, "uia_selection_worker_entry.ahk") > 0 {
					HasMinimalEntry := true
					break
				}
			}
			Assert(_UIASW_TestSpawnCount = 1
				&& HasMinimalEntry,
				"source mode must launch the minimal worker entry instead of replaying the full driver")
			Assert(_UIASW_TestSpawnArgs.Length >= 2
				&& _UIASW_TestSpawnArgs[2] = "/ErrorStdOut",
				"source workers must route load/runtime failures to the captured subprocess stream instead of opening a hidden modal dialog")
			Assert(UIASW_WorkerSendReady(A_ScriptHwnd, Generation),
				"the fake worker must complete the same bounded WM_COPYDATA ready handshake as the real child")
			Assert(UIASW_IsReady(),
				"the WM_COPYDATA ready handler must claim the matching startup generation")
		}
	} finally {
		UIASW_Stop("canceled")
		UIASWState.handle := OldHandle
		UIASWState.worker_hwnd := OldHwnd
		UIASWState.worker_process_handle := OldProcessHandle
		UIASWState.worker_generation := OldWorkerGeneration
		UIASWState.pending := OldPending
		UIASWState.start_deadline_fn := OldDeadlineFn
		UIASWState.start_failure_tick := OldFailureTick
		UIASWState.start_diagnostic := OldStartDiagnostic
		UIASWState.spawn_fn := OldSpawn
		UIASWState.open_process_fn := OldOpenProcess
		UIASWState.terminate_process_fn := OldTerminateProcess
		UIASWState.close_process_fn := OldCloseProcess
		UIASW_START_DEADLINE_MS := OldStartDeadlineMs
		UIASW_START_BACKOFF_MS := OldStartBackoffMs
	}
}

Test("UIA worker: cold startup is bounded, warmed and backoff-protected",
	_UIASW_StartupDeadlineIsOwnedAndBackedOff)

_UIASW_RealWorkerEntryStartsAndStops() {
	OldHandle := UIASWState.handle
	OldHwnd := UIASWState.worker_hwnd
	OldProcessHandle := UIASWState.worker_process_handle
	OldWorkerGeneration := UIASWState.worker_generation
	OldPending := UIASWState.pending
	OldDeadlineFn := UIASWState.start_deadline_fn
	OldFailureTick := UIASWState.start_failure_tick
	OldStartDiagnostic := UIASWState.start_diagnostic
	OldSpawn := UIASWState.spawn_fn
	OldOpenProcess := UIASWState.open_process_fn
	OldTerminateProcess := UIASWState.terminate_process_fn
	OldCloseProcess := UIASWState.close_process_fn
	WorkerPid := 0
	try {
		UIASWState.handle := 0
		UIASWState.worker_hwnd := 0
		UIASWState.worker_process_handle := 0
		UIASWState.pending := 0
		UIASWState.start_deadline_fn := 0
		UIASWState.start_failure_tick := 0
		UIASWState.start_diagnostic := "test reset"
		UIASWState.spawn_fn := 0
		UIASWState.open_process_fn := 0
		UIASWState.terminate_process_fn := 0
		UIASWState.close_process_fn := 0
		Assert(UIASW_Start(),
			"the production ShellRunner path must start the minimal UIA worker entry")
		StartedTick := A_TickCount
		while !UIASW_IsReady() && TickElapsed(StartedTick) < UIASW_START_DEADLINE_MS + 1000
			Sleep(10)
		Assert(UIASW_IsReady(),
			"the real worker must announce its hidden-window identity before the startup deadline (" . UIASWState.start_diagnostic . ")")
		DllCall("User32\GetWindowThreadProcessId", "Ptr", UIASWState.worker_hwnd,
			"UInt*", &WorkerPid, "UInt")
		Assert(WorkerPid > 0 && ProcessExist(WorkerPid),
			"the ready HWND must belong to a live disposable worker process")
		UnexpectedHandle := UIAW_OpenVerifiedWorkerProcess(UIASWState.worker_hwnd,
			DllCall("Kernel32\GetCurrentProcessId", "UInt"), UIASW_ReleaseProcessHandle)
		try Assert(!UnexpectedHandle,
			"a real child with the correct parent must still match the exact launched root PID")
		finally {
			if UnexpectedHandle
				UIASW_ReleaseProcessHandle(UnexpectedHandle)
		}
		Assert(UIASW_Stop("canceled"),
			"the live worker must be claimed for asynchronous shutdown")
		StoppedTick := A_TickCount
		while ProcessExist(WorkerPid) && TickElapsed(StoppedTick) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		Assert(!ProcessExist(WorkerPid),
			"asynchronous tree termination must actually reap the real UIA worker")
	} finally {
		UIASW_Stop("canceled")
		UIASWState.handle := OldHandle
		UIASWState.worker_hwnd := OldHwnd
		UIASWState.worker_process_handle := OldProcessHandle
		UIASWState.worker_generation := OldWorkerGeneration
		UIASWState.pending := OldPending
		UIASWState.start_deadline_fn := OldDeadlineFn
		UIASWState.start_failure_tick := OldFailureTick
		UIASWState.start_diagnostic := OldStartDiagnostic
		UIASWState.spawn_fn := OldSpawn
		UIASWState.open_process_fn := OldOpenProcess
		UIASWState.terminate_process_fn := OldTerminateProcess
		UIASWState.close_process_fn := OldCloseProcess
	}
}

Test("UIA worker process: minimal entry reaches ready and async stop reaps it",
	_UIASW_RealWorkerEntryStartsAndStops)





; ========================================
; ========================================
; ======= 3/ Context ownership ==========
; ========================================
; ========================================

_UIASW_ResultRequiresExactContext() {
	Expected := Map("Hwnd", 100, "Control", 200, "InputEpoch", 300, "ProcName", "editor.exe")
	Observed := Map("Hwnd", 100, "Control", 200)
	Live := Map("Hwnd", 100, "Control", 200, "InputEpoch", 300)
	Assert(UIASW_ContextMatches(Expected, Observed, Live),
		"an exact window/control/input-generation triple must remain publishable")

	for Vector in [
		Map("Hwnd", 101, "Control", 200, "InputEpoch", 300),
		Map("Hwnd", 100, "Control", 201, "InputEpoch", 300),
		Map("Hwnd", 100, "Control", 200, "InputEpoch", 301)
	] {
		Assert(!UIASW_ContextMatches(Expected, Observed, Vector),
			"a changed HWND, control or input generation must reject the worker result")
	}
	Observed["Control"] := 0
	Assert(!UIASW_ContextMatches(Expected, Observed, Live),
		"an unknown focused-control token must fail closed")
}

Test("UIA worker: snapshots are bound to window, control and input generation (uia-worker-context)",
	_UIASW_ResultRequiresExactContext)

_UIASW_AuditAhk009Snapshot(InputEpoch := 400) {
	return {
		Text: "secret",
		Hwnd: 100,
		Control: 200,
		InputEpoch: InputEpoch,
		CapturedAt: 300,
		Consumed: false
	}
}

_UIASW_SelectionConsumptionRejectsEveryPhysicalInvalidator() {
	for Invalidator in [
		"mouse-down", "Left", "Right", "Home", "End", "Backspace", "Delete",
		"Ctrl+X", "Ctrl+V", "Ctrl+Z"
	] {
		Snapshot := _UIASW_AuditAhk009Snapshot()
		AssertEqual("", UIASW_ConsumeSelectionSnapshot(
			Snapshot, 100, 200, 401, 10, 750),
			Invalidator . " must invalidate text captured in the previous input epoch")
		AssertFalse(Snapshot.Consumed,
			Invalidator . " must not consume or revive the stale capability")
	}
	for Fixture in [
		["foreground window", 101, 200, 401, 10],
		["focused control", 100, 201, 401, 10],
		["capture age", 100, 200, 401, 751]
	] {
		AssertEqual("", UIASW_ConsumeSelectionSnapshot(
			_UIASW_AuditAhk009Snapshot(401),
			Fixture[2], Fixture[3], Fixture[4], Fixture[5], 750),
			"a changed " . Fixture[1] . " must invalidate the selection capability")
	}

	Fresh := _UIASW_AuditAhk009Snapshot(401)
	AssertEqual("secret", UIASW_ConsumeSelectionSnapshot(
		Fresh, 100, 200, 401, 10, 750),
		"an exact current-epoch selection must remain consumable")
	AssertEqual("", UIASW_ConsumeSelectionSnapshot(
		Fresh, 100, 200, 401, 10, 750),
		"a fresh selection capability must remain one-shot")
}

Test("UIA selection: physical epoch invalidates cached caret provenance "
	. "(audit-ahk-009)",
	_UIASW_SelectionConsumptionRejectsEveryPhysicalInvalidator)


; Replay a stop interrupting start before the native launch is admitted. The
; wrapper calls the genuine ShellRunner start after the genuine UIA stop owner.
_UIASW_StoppedReadyOwnerCannotLaunch() {
	Fields := ["handle", "worker_hwnd", "worker_process_handle", "worker_generation",
		"pending", "start_deadline_fn", "start_failure_tick", "start_diagnostic",
		"spawn_fn", "cleanup_debt", "cleanup_draining", "process_cleanup_debt",
		"process_cleanup_draining", "cleanup_retry_armed"]
	Saved := Map()
	for Name in Fields
		Saved[Name] := UIASWState.%Name%
	Receipt := {Handle: 0, OriginalStart: 0, Stopped: false, Started: false, Pid: 0}
	Spawn(Executable, Args, Done, *) {
		Handle := ShellRunner_Spawn(Executable, Args, Done)
		Receipt.Handle := Handle
		Receipt.OriginalStart := Handle.start
		Handle.start := ResumeStart
		return Handle
	}
	ResumeStart(*) {
		Receipt.Stopped := UIASW_Stop("canceled")
		Receipt.Started := Receipt.OriginalStart.Call()
		Receipt.Pid := Receipt.Handle.processId()
		return Receipt.Started
	}
	try {
		UIASWState.handle := 0
		UIASWState.worker_hwnd := 0
		UIASWState.worker_process_handle := 0
		UIASWState.pending := 0
		UIASWState.start_deadline_fn := 0
		UIASWState.start_failure_tick := 0
		UIASWState.cleanup_debt := []
		UIASWState.cleanup_draining := false
		UIASWState.process_cleanup_debt := []
		UIASWState.process_cleanup_draining := false
		UIASWState.cleanup_retry_armed := false
		UIASWState.spawn_fn := Spawn
		AssertFalse(UIASW_Start(), "the stopped generation cannot report a live admitted worker")
		AssertTrue(Receipt.Stopped, "the actual UIA owner acknowledges shutdown before native start resumes")
		AssertFalse(Receipt.Started, "the genuine native start must remain fenced after its owner's accepted stop")
		AssertEqual(0, Receipt.Pid, "retired startup cannot create an untracked native worker")
		AssertFalse(IsObject(UIASWState.handle), "the stop leaves no live primary worker owner")
		AssertFalse(IsObject(UIASWState.start_deadline_fn), "the stopped startup watchdog remains retired")
		AssertEqual(0, UIASWState.cleanup_debt.Length, "the accepted cancellation leaves no retry debt")
	} finally {
		if IsObject(Receipt.Handle) {
			; Break the test wrapper's receipt cycle before native cleanup.
			Receipt.Handle.start := Receipt.OriginalStart
			Receipt.Handle.terminate()
		}
		UIASW_Stop("canceled")
		for Name, Value in Saved
			UIASWState.%Name% := Value
	}
}
Test("UIA worker process: stopped READY owner cannot launch afterward (shellrunner-async-prestart)",
	_UIASW_StoppedReadyOwnerCannotLaunch)





; ==========================================
; ==========================================
; ======= 4/ Quiet spawn admission =========
; ==========================================
; ==========================================

; Field log of 2026-12-17 18:59:48: the selection poll created the worker on the
; thread of the keyboard hook while the PC had 98 % of its memory in use, and the
; process start held that thread 655 ms past LowLevelHooksTimeout. The poll now
; asks UIASW_StartWhenQuiet, which refuses the spawn under memory pressure or
; while the person types, and repeated failed starts back off exponentially.
_UIASW_QuietSpawnSaved() {
	Saved := Map()
	for Field in ["handle", "worker_hwnd", "worker_process_handle", "worker_generation",
			"pending", "start_deadline_fn", "start_failure_tick", "start_failures",
			"spawn_deferral_logged", "starting_generation", "start_diagnostic",
			"spawn_fn", "open_process_fn", "terminate_process_fn", "close_process_fn",
			"memory_load_fn", "idle_ms_fn"]
		Saved[Field] := UIASWState.%Field%
	return Saved
}

_UIASW_QuietSpawnReset() {
	for Field in ["handle", "worker_hwnd", "worker_process_handle", "pending",
			"start_deadline_fn", "start_failure_tick", "start_failures", "starting_generation"]
		UIASWState.%Field% := 0
	UIASWState.spawn_deferral_logged := false
	UIASWState.spawn_fn := _UIASW_TestSpawn
	UIASWState.open_process_fn := _UIASW_TestOpenProcess
	UIASWState.terminate_process_fn := _UIASW_TestTerminateProcess
	UIASWState.close_process_fn := _UIASW_TestCloseProcess
}

_UIASW_QuietSpawnRefusesPressureAndTyping() {
	global _UIASW_TestSpawnCount, UIASW_SPAWN_MAX_MEMORY_LOAD_PCT, UIASW_SPAWN_IDLE_MS
	AssertEqual(RegistryEarlyGet("adapters", "uia_worker_spawn_max_memory_load_pct"), UIASW_SPAWN_MAX_MEMORY_LOAD_PCT,
		"the spawn's memory limit is the shared timing registry's, not a driver copy")
	AssertEqual(RegistryEarlyGet("adapters", "uia_worker_spawn_idle_ms"), UIASW_SPAWN_IDLE_MS,
		"the spawn's idle wait is the shared timing registry's")
	Saved := _UIASW_QuietSpawnSaved()
	try {
		_UIASW_QuietSpawnReset()
		Load := UIASW_SPAWN_MAX_MEMORY_LOAD_PCT
		Idle := UIASW_SPAWN_IDLE_MS
		UIASWState.memory_load_fn := () => Load
		UIASWState.idle_ms_fn := () => Idle
		_UIASW_TestSpawnCount := 0
		AssertFalse(UIASW_StartWhenQuiet(),
			"a system memory load at the limit must defer the worker spawn")
		AssertFalse(UIASW_StartWhenQuiet(false),
			"the memory gate applies to a start the person asked for too")
		AssertEqual(0, _UIASW_TestSpawnCount,
			"no process may be created on the keyboard thread while memory is exhausted")
		AssertTrue(UIASWState.spawn_deferral_logged,
			"the deferral is logged once, not on every 500 ms tick")
		AssertEqual(0, UIASWState.start_failure_tick,
			"a deferral is not a failed start to back off from")

		Load := UIASW_SPAWN_MAX_MEMORY_LOAD_PCT - 1
		Idle := UIASW_SPAWN_IDLE_MS - 1
		AssertFalse(UIASW_StartWhenQuiet(),
			"the idle poll must not spawn the worker while the person is typing")
		AssertEqual(0, _UIASW_TestSpawnCount)

		Idle := UIASW_SPAWN_IDLE_MS
		AssertTrue(UIASW_StartWhenQuiet(),
			"with memory available and input paused, the poll admits the spawn")
		AssertEqual(1, _UIASW_TestSpawnCount)
		AssertFalse(UIASWState.spawn_deferral_logged,
			"admission ends the logged deferral so the next one is reported")
		AssertTrue(UIASW_StartWhenQuiet(),
			"a worker already starting is reported as admitted")
		AssertEqual(1, _UIASW_TestSpawnCount,
			"a second call must not create a second worker")
	} finally {
		UIASW_Stop("canceled")
		for Field, Value in Saved
			UIASWState.%Field% := Value
	}
}

Test("UIA worker: the spawn waits for free memory and paused input (uia-spawn-quiet)",
	_UIASW_QuietSpawnRefusesPressureAndTyping)

_UIASW_StartBackoffDoubles() {
	global UIASW_START_BACKOFF_MS, UIASW_START_BACKOFF_MAX_MS, _UIASW_TestSpawnCount
	AssertEqual(RegistryEarlyGet("adapters", "uia_worker_start_backoff_max_ms"), UIASW_START_BACKOFF_MAX_MS,
		"the backoff bound is the shared timing registry's")
	Saved := _UIASW_QuietSpawnSaved()
	try {
		_UIASW_QuietSpawnReset()
		UIASWState.memory_load_fn := () => 0
		UIASWState.idle_ms_fn := () => 1000000
		UIASW_NoteStartFailure()
		AssertEqual(UIASW_START_BACKOFF_MS, UIASW_StartBackoffMs(),
			"the first failed start keeps the base backoff")
		UIASW_NoteStartFailure()
		AssertEqual(UIASW_START_BACKOFF_MS * 2, UIASW_StartBackoffMs(),
			"a second consecutive failure doubles it")
		UIASW_NoteStartFailure()
		AssertEqual(UIASW_START_BACKOFF_MS * 4, UIASW_StartBackoffMs())
		loop 30
			UIASW_NoteStartFailure()
		AssertEqual(UIASW_START_BACKOFF_MAX_MS, UIASW_StartBackoffMs(),
			"the backoff is bounded")
		_UIASW_TestSpawnCount := 0
		AssertFalse(UIASW_StartWhenQuiet(),
			"a backed-off start is refused before any native call")
		AssertEqual(0, _UIASW_TestSpawnCount)

		; The failure is old enough: the start is admitted, and the ready
		; handshake resets the consecutive count.
		UIASWState.start_failures := 1
		UIASWState.start_failure_tick := A_TickCount - UIASW_START_BACKOFF_MS - 1
		AssertTrue(UIASW_StartWhenQuiet(), "an expired backoff admits the next start")
		Generation := UIASWState.worker_generation
		AssertTrue(UIASW_WorkerSendReady(A_ScriptHwnd, Generation),
			"the fake worker completes its ready handshake")
		AssertEqual(0, UIASWState.start_failures,
			"a ready worker resets the consecutive failure count")
	} finally {
		UIASW_Stop("canceled")
		for Field, Value in Saved
			UIASWState.%Field% := Value
	}
}

Test("UIA worker: consecutive failed starts double the backoff (uia-spawn-quiet)",
	_UIASW_StartBackoffDoubles)
