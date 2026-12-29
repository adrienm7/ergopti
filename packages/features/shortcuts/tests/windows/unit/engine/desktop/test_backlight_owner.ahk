; tests/unit/shortcuts/engine/desktop/test_backlight_owner.ahk

; ==============================================================================
; MODULE: Backlight Request Owner
; DESCRIPTION:
; What shortcuts/adapters/screen_brightness.ahk answers the caller, the log and
; the user around one request: a refused, canceled, late or suspended request
; acknowledges nothing and reports no capability, an unsupported screen is said
; once, and the polling stops with the request. The worker is a process double:
; no screen changes.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

; A short deadline so a real poll timer can be watched.
global _TBLO_POLL_MS := 10
global _TBLO_WAIT_MS := 150

class _TBLO_Worker {
	__New() {
		this.Starts := 0
		this.Retirements := 0
		this.Retired := true
		this.Started := true
		this.Done := 0
		this.OnStart := 0
		this.OnRetire := 0
	}

	Spawn(Executable, Args, Done, OnChunk?, BeforeAdopt?, MaxOutput := 0) {
		this.Args := Args
		this.Done := Done
		return this
	}

	start() {
		this.Starts++
		return IsObject(this.OnStart) ? this.OnStart.Call(this) : this.Started
	}

	requestTerminate() {
		this.Retirements++
		return IsObject(this.OnRetire) ? this.OnRetire.Call(this) : this.Retired
	}
}

; Runs Body with a fresh owner over a process double and a captured log, then
; restores the owner the suite had.
_TBLO_Run(Body) {
	global _SharedDir
	Saved := [ScreenBrightnessOwner.job, ScreenBrightnessOwner.generation,
		ScreenBrightnessOwner.spawn_fn, ScreenBrightnessOwner.notify_fn, ScreenBrightnessOwner.data]
	AssertFalse(IsObject(Saved[1]), "no native owner may be replaced")
	World := { Worker: _TBLO_Worker(), Results: [], Notices: [], Lines: [] }
	try {
		ScreenBrightnessOwner.spawn_fn := ObjBindMethod(World.Worker, "Spawn")
		ScreenBrightnessOwner.notify_fn := (Action) => World.Notices.Push(Action)
		ScreenBrightnessOwner.data := JsonParse(FileRead(_SharedDir
			. "\shortcuts\data\actions\brightness.json", "UTF-8"))
		LoggerSetTestSink((Line) => World.Lines.Push(Line))
		Body.Call(World)
	} finally {
		Suspend(false)
		World.Worker.Retired := true
		World.Worker.OnRetire := 0
		ScreenBrightnessCancel("test-cleanup")
		SetTimer(ScreenBrightnessPoll, 0)
		LoggerClearTestSink()
		ScreenBrightnessOwner.job := Saved[1], ScreenBrightnessOwner.generation := Saved[2]
		ScreenBrightnessOwner.spawn_fn := Saved[3], ScreenBrightnessOwner.notify_fn := Saved[4]
		ScreenBrightnessOwner.data := Saved[5]
	}
}

_TBLO_Request(World) {
	return ScreenBrightnessRequest("brightness_up", (Result) => World.Results.Push(Result))
}

_TBLO_Logged(World, Needle) {
	Count := 0
	for Line in World.Lines
		if InStr(Line, Needle, true)
			Count++
	return Count
}

_TBLO_Receipt(Status, Action := "brightness_up", Version := "1") {
	return '{"version":' . Version . ',"action":"' . Action . '","status":"' . Status . '","displays":[]}'
}

_TBLO_Applied() {
	return '{"version":1,"action":"brightness_up","status":"applied","displays":[{"before":40,"target":45,"after":45}]}'
}

_TBLO_Test(Name, Body) {
	Test("backlight owner: " . Name . " (backlight-owner)", _TBLO_Run.Bind(Body))
}




; ============================================
; ============================================
; ======= 2/ Acquisition =====================
; ============================================
; ============================================

_TBLO_Acquired(World) {
	Before := ScreenBrightnessOwner.generation
	Critical("Off")
	AssertTrue(_TBLO_Request(World), "an acknowledged start acquires the request")
	AssertEqual(0, A_IsCritical, "the input thread is left as it was")
	AssertEqual(Before + 1, ScreenBrightnessOwner.job["id"], "each request is a new generation")
	AssertEqual(1, _TBLO_Logged(World, "Native request acquired (brightness_up, generation " . Before + 1 . ")"))
	World.Worker.Done.Call(0, _TBLO_Applied(), "")
	AssertEqual(1, World.Results.Length)
	AssertEqual(true, World.Results[1], "every display read back its target")
	AssertEqual(0, _TBLO_Logged(World, "was not acknowledged"))
	AssertFalse(IsObject(ScreenBrightnessOwner.job))
}
_TBLO_Test("an acquired request is logged and acknowledged once", _TBLO_Acquired)

_TBLO_WorkerArguments(World) {
	global _SharedDir
	_TBLO_Request(World)
	Args := World.Worker.Args
	Expected := ["-PolicyPath", _SharedDir . "\shortcuts\data\actions\brightness.json", "-Action", "brightness_up"]
	for Index, Value in Expected
		AssertEqual(Value, Args[Args.Length - Expected.Length + Index], "worker argument " . Index)
}
_TBLO_Test("the worker is told the shared policy and the action", _TBLO_WorkerArguments)

_TBLO_UnknownAction(World) {
	Message := ""
	try ScreenBrightnessRequest("brightness_max")
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("Unknown screen brightness action.", Message)
	AssertFalse(IsObject(ScreenBrightnessOwner.job))
}
_TBLO_Test("an unknown action is refused by name", _TBLO_UnknownAction)

_TBLO_WithoutCallback(World) {
	AssertTrue(ScreenBrightnessRequest("brightness_up"), "a caller may not wait for the result")
	World.Worker.Done.Call(0, _TBLO_Applied(), "")
	AssertFalse(IsObject(ScreenBrightnessOwner.job))
}
_TBLO_Test("a request without a callback settles", _TBLO_WithoutCallback)

_TBLO_Paused(World) {
	Suspend(true)
	AssertEqual(false, _TBLO_Request(World), "a paused driver changes no screen")
	AssertEqual(0, World.Worker.Starts)
	AssertFalse(IsObject(ScreenBrightnessOwner.job))
}
_TBLO_Test("a paused driver acquires nothing", _TBLO_Paused)

_TBLO_PausedWhileAcquiring(World) {
	ScreenBrightnessOwner.spawn_fn := _TBLO_SpawnThenPause.Bind(World.Worker)
	World.Worker.Retired := false
	AssertEqual(false, _TBLO_Request(World))
	AssertEqual(0, World.Worker.Starts, "a worker acquired across a pause is not started")
	AssertEqual(1, World.Worker.Retirements)
	AssertEqual(1, _TBLO_Logged(World, "retirement refused (acquisition-canceled)"))
}
_TBLO_SpawnThenPause(Worker, Args*) {
	Suspend(true)
	return Worker
}
_TBLO_Test("a pause during acquisition retires the worker unstarted", _TBLO_PausedWhileAcquiring)

_TBLO_AcquisitionThrows(World) {
	ScreenBrightnessOwner.spawn_fn := _TBLO_Raise
	AssertEqual(false, _TBLO_Request(World))
	AssertEqual(1, _TBLO_Logged(World, "Worker acquisition failed: fixture refusal."))
	AssertFalse(IsObject(ScreenBrightnessOwner.job))
}
_TBLO_Raise(Args*) {
	throw Error("fixture refusal")
}
_TBLO_Test("a refused acquisition is logged", _TBLO_AcquisitionThrows)

; The owner another request took while this acquisition failed is not released.
_TBLO_ForeignOwnerSurvives(Throws, World) {
	Other := Map("id", -1, "handle", 0)
	ScreenBrightnessOwner.spawn_fn := _TBLO_ReplaceOwner.Bind(Other, Throws)
	AssertEqual(false, _TBLO_Request(World))
	AssertTrue(ScreenBrightnessOwner.job == Other, "a failed acquisition releases only its own reservation")
	ScreenBrightnessOwner.job := 0
}
_TBLO_ReplaceOwner(Other, Throws, Args*) {
	ScreenBrightnessOwner.job := Other
	if Throws
		throw Error("fixture refusal")
	return 0
}
_TBLO_Test("a thrown acquisition leaves a newer owner alone", _TBLO_ForeignOwnerSurvives.Bind(true))
_TBLO_Test("an empty acquisition leaves a newer owner alone", _TBLO_ForeignOwnerSurvives.Bind(false))

_TBLO_StartThrows(World) {
	World.Worker.OnStart := _TBLO_Raise
	AssertEqual(false, _TBLO_Request(World))
	AssertEqual(1, _TBLO_Logged(World, "Worker start failed: fixture refusal."))
	AssertEqual(1, World.Worker.Retirements)
	AssertEqual(false, World.Results[1])
}
_TBLO_Test("a start that raises is logged and retired", _TBLO_StartThrows)

_TBLO_StartNotTrue(World) {
	World.Worker.Started := 2
	World.Worker.Retired := false
	AssertEqual(false, _TBLO_Request(World), "only true acknowledges a start")
	AssertEqual(1, _TBLO_Logged(World, "retirement refused (start-refused)"))
}
_TBLO_Test("a start that does not answer true is refused", _TBLO_StartNotTrue)

_TBLO_SettledInsideStart(World) {
	World.Worker.OnStart := _TBLO_CompleteNow
	AssertEqual(true, _TBLO_Request(World), "a worker that already ended did start")
	AssertEqual(1, World.Results.Length)
	AssertEqual(0, _TBLO_Logged(World, "Native request acquired"), "nothing is left to poll")
}
_TBLO_CompleteNow(Worker) {
	Worker.Done.Call(0, _TBLO_Applied(), "")
	return true
}
_TBLO_Test("a worker that ends inside its start answers its start", _TBLO_SettledInsideStart)




; ============================================
; ============================================
; ======= 3/ Cancellation and polling ========
; ============================================
; ============================================

_TBLO_CancelNothing(World) {
	AssertEqual(true, ScreenBrightnessCancel(), "no request leaves no debt")
	_TBLO_Request(World)
	_TBLO_Request(World)
	World.Worker.Done.Call(0, _TBLO_Applied(), "")
	_TBLO_Request(World)
	World.Worker.Retired := false
	AssertEqual(false, ScreenBrightnessCancel())
	AssertEqual(1, _TBLO_Logged(World, "retirement refused (canceled)"))
	World.Worker.Retired := true
	AssertEqual(true, ScreenBrightnessCancel(), "the current request, whatever its generation")
}
_TBLO_Test("a cancel names its reason and takes the current request", _TBLO_CancelNothing)

_TBLO_RetirementThrows(World) {
	_TBLO_Request(World)
	World.Worker.OnRetire := _TBLO_Raise
	AssertEqual(false, ScreenBrightnessCancel("fixture"))
	AssertEqual(1, _TBLO_Logged(World, "retirement threw (fixture): fixture refusal."))
	AssertEqual(0, World.Results.Length, "the debt is kept")
}
_TBLO_Test("a retirement that raises keeps the owner", _TBLO_RetirementThrows)

_TBLO_RetirementNotTrue(World) {
	_TBLO_Request(World)
	World.Worker.Retired := 2
	AssertEqual(false, ScreenBrightnessCancel("fixture"), "only true discharges the worker")
	AssertTrue(IsObject(ScreenBrightnessOwner.job))
}
_TBLO_Test("a retirement that does not answer true keeps the owner", _TBLO_RetirementNotTrue)

_TBLO_AcquiringCancel(World) {
	ScreenBrightnessOwner.spawn_fn := _TBLO_SpawnThenCancel.Bind(World.Worker)
	AssertEqual(false, _TBLO_Request(World))
	AssertEqual(0, _TBLO_Logged(World, "retirement threw"), "a missing handle is not asked to terminate")
}
_TBLO_SpawnThenCancel(Worker, Executable, Args, Done, *) {
	ScreenBrightnessCancel("fixture-acquiring")
	Worker.Done := Done
	return Worker
}
_TBLO_Test("a cancel before the handle exists waits for it", _TBLO_AcquiringCancel)

_TBLO_SynchronousRetirement(World) {
	_TBLO_Request(World)
	World.Worker.OnRetire := _TBLO_CompleteThenRetired
	AssertEqual(true, ScreenBrightnessCancel("fixture"))
	AssertEqual(1, World.Results.Length, "the terminal is delivered once")
	AssertEqual(false, World.Results[1])
}
_TBLO_CompleteThenRetired(Worker) {
	Worker.Done.Call(1, "", "")
	return true
}
_TBLO_Test("a retirement that delivers its own terminal is not delivered twice", _TBLO_SynchronousRetirement)

; Gives the armed timers time to run.
_TBLO_Wait() {
	global _TBLO_WAIT_MS
	Critical("Off")
	Sleep(_TBLO_WAIT_MS)
}

_TBLO_QuickDeadline() {
	global _TBLO_POLL_MS
	ScreenBrightnessOwner.data["worker_poll_ms"] := _TBLO_POLL_MS
	ScreenBrightnessOwner.data["worker_timeout_ms"] := 30
}

_TBLO_PollsUntilTimeout(World) {
	_TBLO_QuickDeadline()
	_TBLO_Request(World)
	World.Worker.Retired := false
	_TBLO_Wait()
	AssertTrue(World.Worker.Retirements >= 1, "an armed request is polled to its deadline")
	AssertTrue(_TBLO_Logged(World, "retirement refused (timeout)") >= 1)
}
_TBLO_Test("an acquired request is polled and retired at its deadline", _TBLO_PollsUntilTimeout)

_TBLO_RefusalIsRetried(World) {
	global _TBLO_POLL_MS
	ScreenBrightnessOwner.data["worker_poll_ms"] := _TBLO_POLL_MS
	_TBLO_Request(World)
	SetTimer(ScreenBrightnessPoll, 0)
	World.Worker.Retired := false
	AssertEqual(false, ScreenBrightnessCancel("fixture"))
	World.Worker.Retired := true
	_TBLO_Wait()
	AssertEqual(1, World.Results.Length, "a refused retirement is retried without another call")
	AssertEqual(false, World.Results[1])
}
_TBLO_Test("a refused retirement is retried by the poll", _TBLO_RefusalIsRetried)

_TBLO_PollCurrent(World) {
	Critical("Off")
	_TBLO_Request(World)
	ScreenBrightnessPoll()
	AssertEqual(0, A_IsCritical)
	AssertEqual(0, World.Worker.Retirements, "a request within its deadline goes on")
}
_TBLO_Test("a poll leaves a current request alone", _TBLO_PollCurrent)

_TBLO_PollPaused(World) {
	_TBLO_Request(World)
	World.Worker.Retired := false
	Suspend(true)
	ScreenBrightnessPoll()
	AssertEqual(1, World.Worker.Retirements, "a pause retires the worker")
	AssertEqual(1, _TBLO_Logged(World, "retirement refused (suspended-or-canceled)"))
}
_TBLO_Test("a poll during a pause retires the request", _TBLO_PollPaused)

_TBLO_PollCutpoint(World) {
	Seen := []
	_TBLO_Request(World)
	Suspend(true)
	ScreenBrightnessPoll(() => Seen.Push(World.Worker.Retirements))
	AssertEqual(1, Seen.Length, "the cutpoint runs before the retirement")
	AssertEqual(0, Seen[1])
	AssertEqual(1, World.Worker.Retirements)
}
_TBLO_Test("a poll calls its cutpoint before it retires", _TBLO_PollCutpoint)

; A request the poll must not see any more: it would retire it.
_TBLO_Unwatched(World) {
	ScreenBrightnessOwner.job := Map("id", -1, "canceled", true, "handle", World.Worker,
		"started", A_TickCount, "data", ScreenBrightnessOwner.data, "action", "brightness_up", "done", 0)
	_TBLO_Wait()
	AssertEqual(0, World.Worker.Retirements, "the polling stopped with the last request")
	ScreenBrightnessOwner.job := 0
}

_TBLO_IdlePollStops(World) {
	global _TBLO_POLL_MS
	SetTimer(ScreenBrightnessPoll, _TBLO_POLL_MS)
	_TBLO_Wait()
	_TBLO_Unwatched(World)
}
_TBLO_Test("a poll with no request stops polling", _TBLO_IdlePollStops)

_TBLO_CompletionStopsPolling(World) {
	global _TBLO_POLL_MS
	ScreenBrightnessOwner.data["worker_poll_ms"] := _TBLO_POLL_MS
	_TBLO_Request(World)
	World.Worker.Done.Call(0, _TBLO_Applied(), "")
	_TBLO_Unwatched(World)
}
_TBLO_Test("a settled request stops the polling", _TBLO_CompletionStopsPolling)




; ============================================
; ============================================
; ======= 4/ Receipts and notices ============
; ============================================
; ============================================

; One request answered by ExitCode and Stdout.
_TBLO_Answer(World, ExitCode, Stdout) {
	AssertTrue(_TBLO_Request(World))
	World.Worker.Done.Call(ExitCode, Stdout, "")
	return World.Results[World.Results.Length]
}

_TBLO_ExitAndSize(World) {
	Limit := ScreenBrightnessOwner.data["max_receipt_bytes"]
	Padded := _TBLO_Applied()
	while StrLen(Padded) < Limit
		Padded .= " "
	AssertEqual(true, _TBLO_Answer(World, 0, Padded), "a receipt of exactly the bound is read")
	AssertEqual(false, _TBLO_Answer(World, 0, Padded . " "), "a longer one is not")
	AssertEqual(false, _TBLO_Answer(World, 1, _TBLO_Applied()), "a failed worker acknowledges nothing")
	AssertEqual(2, _TBLO_Logged(World, "[WARNING] [ScreenBrightness] Native request was not acknowledged (brightness_up)"))
}
_TBLO_Test("only a zero exit and a bounded receipt are read", _TBLO_ExitAndSize)

_TBLO_PausedReceipt(World) {
	_TBLO_Request(World)
	Suspend(true)
	World.Worker.Done.Call(0, _TBLO_Applied(), "")
	AssertEqual(false, World.Results[1], "a receipt read during a pause acknowledges nothing")
}
_TBLO_Test("a paused driver acknowledges no receipt", _TBLO_PausedReceipt)

_TBLO_CanceledReportsNothing(World) {
	_TBLO_Request(World)
	World.Worker.Retired := false
	ScreenBrightnessCancel("fixture")
	World.Worker.Done.Call(0, _TBLO_Receipt("unsupported"), "")
	AssertEqual(false, World.Results[1])
	AssertEqual(0, World.Notices.Length, "a canceled request reports nothing")
}
_TBLO_Test("a canceled request reports no capability", _TBLO_CanceledReportsNothing)

_TBLO_UnsupportedOnce(World) {
	for Payload in [_TBLO_Receipt("unsupported", "brightness_up", '"1"'), _TBLO_Receipt("unsupported", "brightness_up", "2"),
			_TBLO_Receipt("unsupported", "Brightness_Up"), _TBLO_Receipt("unsupported", "brightness_down"),
			_TBLO_Receipt("Unsupported"), _TBLO_Receipt("refused"), '[1]', 'not json',
			'{"version":1,"action":1,"status":"unsupported"}', '{"version":1,"action":"brightness_up","status":1}']
		AssertEqual(false, _TBLO_Answer(World, 0, Payload))
	AssertEqual(0, World.Notices.Length, "none of these says the screen is unsupported")
	_TBLO_Answer(World, 0, _TBLO_Receipt("unsupported"))
	World.Worker.Done.Call(0, _TBLO_Receipt("unsupported"), "")
	AssertEqual(1, World.Notices.Length, "an unsupported screen is said once")
	AssertEqual("brightness_up", World.Notices[1])
}
_TBLO_Test("an unsupported screen is said once, on its own receipt only", _TBLO_UnsupportedOnce)

_TBLO_NoticeFails(World) {
	ScreenBrightnessOwner.notify_fn := _TBLO_Raise
	_TBLO_Answer(World, 0, _TBLO_Receipt("unsupported"))
	AssertEqual(1, _TBLO_Logged(World, "Unsupported notice failed: fixture refusal."))
}
_TBLO_Test("a failed notice is logged", _TBLO_NoticeFails)

_TBLO_DefaultNotice(World) {
	global _NotifierDisplaySink
	Shown := []
	SavedSink := _NotifierDisplaySink
	ScreenBrightnessOwner.notify_fn := 0
	try {
		_NotifierDisplaySink := (Message, Title, Flag) => (Shown.Push([Message, Title, Flag]), 1)
		_TBLO_Answer(World, 0, _TBLO_Receipt("unsupported"))
		AssertTrue(_ScreenBrightnessNotifyUnsupported("brightness_down"), "the notifier's answer is the answer")
	} finally _NotifierDisplaySink := SavedSink
	AssertEqual(2, Shown.Length)
	for Index, Action in ["brightness_up", "brightness_down"] {
		AssertEqual(t("healthcheck.probe.unsupported"), Shown[Index][1])
		AssertEqual(t("sg_actions." . Action), Shown[Index][2], "the notice is titled by the action")
		; The warning icon (2), muted (0x10).
		AssertEqual(18, Shown[Index][3])
	}
}
_TBLO_Test("the driver's own notice is a muted warning titled by the action", _TBLO_DefaultNotice)
