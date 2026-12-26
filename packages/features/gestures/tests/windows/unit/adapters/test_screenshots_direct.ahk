; tests/unit/gestures/adapters/test_screenshots_direct.ahk

; ==============================================================================
; MODULE: Direct Screenshot Capture Behavior (Windows)
; DESCRIPTION:
; Drives the direct capture owner (window, full screen, fixed rectangle) with
; passive OS doubles and records what the user can observe: the completion, the
; notification, the log, the files and the clipboard transaction. The fixture
; class is shared with the other test_screenshots_*.ahk files.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Shared fixture ========
; ==================================
; ==================================

; Every OS boundary of the screenshot owner, recorded. Files is the fake disk.
class _GShotWorld {
	__New() {
		this.Handles := [], this.Notes := [], this.Lines := [], this.Results := []
		this.Files := Map(), this.Published := [], this.RolledBack := []
		this.Cleaned := [], this.Restored := [], this.Saves := 0
		this.Sequence := 100, this.HasImage := false, this.StartResult := true
		this.PublishOk := true, this.PublishOwns := true, this.PublishCreates := true
		this.ClipboardPublished := true, this.ClipboardBump := 1
		this.ClipboardSnapshot := "user clipboard", this.OnPublish := 0
		this.OnClipboard := 0, this.Admissions := []
		this.TerminateResult := 1, this.OnSpawn := 0, this.CleanupResult := 1
	}
	Spawn(Capture, Done) {
		Item := Map("capture", Capture, "done", Done, "starts", 0, "kills", 0)
		Handle := {}
		Handle.start := ObjBindMethod(this, "StartItem", Item)
		Handle.requestTerminate := ObjBindMethod(this, "KillItem", Item)
		this.Handles.Push(Item)
		if IsObject(this.OnSpawn)
			this.OnSpawn.Call()
		return Handle
	}
	StartItem(Item, *) {
		Item["starts"] += 1
		if this.StartResult == "throw"
			throw Error("start refused by the fixture")
		return this.StartResult
	}
	KillItem(Item, *) {
		Item["kills"] += 1
		if this.TerminateResult == "throw"
			throw Error("kill refused by the fixture")
		return this.TerminateResult
	}
	FileExists(Path) => this.Files.Get(Path, false)
	PublishFile(Stage, Destination) {
		this.Published.Push(Destination)
		if this.PublishCreates
			this.Files[Destination] := true
		Result := Map("published", this.PublishOk,
			"snapshot", this.PublishOwns ? Map("owned", Destination) : 0)
		if IsObject(this.OnPublish)
			this.OnPublish.Call()
		return Result
	}
	PublishClipboard(Stage, AdmissionFn) {
		this.Published.Push(Stage)
		this.Admissions.Push(AdmissionFn)
		Sequence := 0
		if this.ClipboardBump {
			this.Sequence += this.ClipboardBump
			Sequence := this.Sequence
			this.HasImage := true
		}
		if IsObject(this.OnClipboard)
			this.OnClipboard.Call()
		return Map("published", this.ClipboardPublished, "sequence", Sequence)
	}
	Rollback(Destination, Snapshot) {
		this.RolledBack.Push(Destination)
		if this.Files.Has(Destination)
			this.Files.Delete(Destination)
		return true
	}
	Cleanup(Stage) {
		this.Cleaned.Push(Stage)
		if this.CleanupResult == "throw"
			throw Error("cleanup refused by the fixture")
		return this.CleanupResult
	}
	ClipSequence() => this.Sequence
	ClipHasImage() => this.HasImage
	ClipSave() {
		this.Saves += 1
		return this.ClipboardSnapshot
	}
	ClipRestore(Snapshot, Sequence) {
		this.Restored.Push(Map("snapshot", Snapshot, "sequence", Sequence))
		this.HasImage := false
		return true
	}
	Record(Ok, Reason := "") => this.Results.Push(Map("ok", Ok, "reason", Reason))
	Note(Message, Title, Flag) {
		this.Notes.Push(Map("message", Message, "title", Title))
		return 1
	}
	Log(Line) => this.Lines.Push(Line)
	; Every log line holding Needle.
	Count(Needle) {
		Total := 0
		for Line in this.Lines
			Total += InStr(Line, Needle) ? 1 : 0
		return Total
	}
	Done(Index := 1, ExitCode := 0, Stderr := "") => this.Handles[Index]["done"].Call(ExitCode, "", Stderr)
	; Marks every registered stage as written, then completes the worker.
	Deliver(Index := 1) {
		for _, Job in GestureScreenshotWorkerState.jobs
			this.Files[Job["stage"]] := true
		this.Done(Index)
	}
	Job() {
		for _, Job in GestureScreenshotWorkerState.jobs
			return Job
		return 0
	}
}

_GShot_Seams() {
	return ["spawn_fn", "file_exists_fn", "publish_file_fn", "publish_clipboard_fn",
		"cleanup_stage_fn", "rollback_file_fn", "clipboard_sequence_fn",
		"clipboard_has_image_fn", "clipboard_save_fn", "clipboard_restore_fn",
		"native_probe_fn"]
}

; Runs Body(World) with every boundary replaced, or with the real OS boundaries
; when Real is true; restores the owner, sinks and suspend state afterwards.
_GShot_With(Body, Real := false) {
	global _GestureDirectCaptures, _GestureDirectCaptureEpoch
	global _GestureRegionCapture, _GestureRegionCaptureEpoch
	global _NotifierDisplaySink, _LOGGER_TEST_SINK
	World := _GShotWorld()
	Saved := Map()
	for Name in _GShot_Seams() {
		Saved[Name] := GestureScreenshotWorkerState.%Name%
		GestureScreenshotWorkerState.%Name% := 0
	}
	if !Real {
		for Name, Method in Map("spawn_fn", "Spawn", "file_exists_fn", "FileExists",
				"publish_file_fn", "PublishFile", "publish_clipboard_fn", "PublishClipboard",
				"cleanup_stage_fn", "Cleanup", "rollback_file_fn", "Rollback",
				"clipboard_sequence_fn", "ClipSequence", "clipboard_has_image_fn", "ClipHasImage",
				"clipboard_save_fn", "ClipSave", "clipboard_restore_fn", "ClipRestore")
			GestureScreenshotWorkerState.%Name% := ObjBindMethod(World, Method)
	}
	Old := [GestureScreenshotWorkerState.jobs, _GestureDirectCaptures, _GestureDirectCaptureEpoch,
		_GestureRegionCapture, _GestureRegionCaptureEpoch, _NotifierDisplaySink, _LOGGER_TEST_SINK,
		A_IsSuspended, A_IsCritical]
	; A live poll timer must not end a capture between two steps of a test.
	Critical(Real ? "Off" : "On")
	GestureScreenshotWorkerState.jobs := Map()
	_GestureDirectCaptures := Map()
	_GestureRegionCapture := false
	NotifierSetDisplaySink(ObjBindMethod(World, "Note"))
	LoggerSetTestSink(ObjBindMethod(World, "Log"))
	try Body.Call(World)
	finally {
		if _GestureRegionCapture is Map
			GestureRegionCaptureFinish(_GestureRegionCapture["epoch"], "fixture end", true)
		for Epoch, _ in _GestureDirectCaptures.Clone()
			GestureDirectCaptureFinish(Epoch, false, "fixture end", true)
		for _, Job in GestureScreenshotWorkerState.jobs.Clone()
			Job["cleanup_shutdown"] := true
		GestureScreenshotWorkerState.jobs := Old[1]
		_GestureDirectCaptures := Old[2]
		_GestureDirectCaptureEpoch := Old[3]
		_GestureRegionCapture := Old[4]
		_GestureRegionCaptureEpoch := Old[5]
		_NotifierDisplaySink := Old[6]
		_LOGGER_TEST_SINK := Old[7]
		for Name in _GShot_Seams()
			GestureScreenshotWorkerState.%Name% := Saved[Name]
		Suspend(Old[8])
		Critical(Old[9])
	}
}

; Pumps timers until Condition holds; the bound only catches a hang.
_GShot_WaitFor(Condition) {
	Started := A_TickCount
	while !Condition.Call() && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	AssertTrue(Condition.Call(), "the awaited event must happen")
}

_GShot_Capture(World, Mode := "save", Path := "C:\gshot\final.png") {
	return GestureCaptureRegion(1, 2, 30, 40, Mode, Mode == "save" ? Path : "",
		ObjBindMethod(World, "Record"))
}

; One result, with this outcome and reason.
_GShot_ExpectResult(World, Ok, Reason, Message := "") {
	AssertEqual(1, World.Results.Length, "exactly one completion " . Message)
	AssertEqual(Ok, World.Results[1]["ok"], "outcome " . Message)
	AssertEqual(Reason, World.Results[1]["reason"], "reason " . Message)
}





; ======================================
; ======================================
; ======= 2/ Refused requests ==========
; ======================================
; ======================================

_GShot_Refused(Spec, World) {
	Args := Spec["args"]
	Result := GestureCaptureRegion(1, 2, Args[1], Args[2], Args[3], Args[4],
		ObjBindMethod(World, "Record"))
	AssertFalse(Result, "a refused request reports failure to its caller")
	_GShot_ExpectResult(World, false, Spec["reason"])
	AssertEqual(0, World.Handles.Length, "a refused request starts no worker")
	AssertEqual(1, World.Count("Screenshot failed: " . Spec["reason"] . "."), "the refusal is logged once")
}

for _GShot_Case in [
		Map("args", [30, 40, "print", "C:\x.png"], "reason", "invalid capture request"),
		Map("args", [0, 40, "save", "C:\x.png"], "reason", "invalid capture request"),
		Map("args", [30, 0, "clipboard", ""], "reason", "invalid capture request"),
		Map("args", [30, -1, "clipboard", ""], "reason", "invalid capture request"),
		Map("args", [30, 40, "save", ""], "reason", "save path is empty")]
	Test("screenshots direct: " . _GShot_Case["reason"] . " " . _GShot_Case["args"][1] . "x"
		. _GShot_Case["args"][2] . " " . _GShot_Case["args"][3],
		_GShot_With.Bind(_GShot_Refused.Bind(_GShot_Case)))

_GShot_SmallestRectangle(World) {
	AssertTrue(GestureCaptureRegion(0, 0, 1, 1, "clipboard"), "one pixel is a capture")
	AssertEqual(1, World.Handles.Length)
	AssertEqual(1, World.Handles[1]["starts"])
}
Test("screenshots direct: a one pixel rectangle is captured", _GShot_With.Bind(_GShot_SmallestRectangle))

_GShot_SuspendedRefuses(World) {
	Suspend(true)
	AssertFalse(_GShot_Capture(World))
	_GShot_ExpectResult(World, false, "driver suspended")
	AssertEqual(0, World.Handles.Length)
}
Test("screenshots direct: a suspended driver captures nothing", _GShot_With.Bind(_GShot_SuspendedRefuses))

_GShot_Throwing(*) {
	throw Error("callback fault")
}

_GShot_RejectCallbackFault(World) {
	AssertFalse(GestureCaptureRegion(1, 2, 30, 40, "save", "", _GShot_Throwing))
	AssertEqual(1, World.Count("Screenshot launch-failure callback failed: callback fault."))
	AssertFalse(GestureCaptureRegion(1, 2, 30, 40, "save", ""), "no callback is fine")
}
Test("screenshots direct: a failing completion of a refusal is logged, not raised",
	_GShot_With.Bind(_GShot_RejectCallbackFault))

_GShot_BadMaxEdge(Value, World) {
	AssertThrows(() => GestureCaptureRegion(1, 2, 30, 40, "save", "C:\x.png", "", Value),
		"a longest edge must be a non-negative integer")
	AssertEqual(0, World.Handles.Length)
}
for _GShot_Edge in [-1, 1.5, "8"]
	Test("screenshots direct: longest edge " . _GShot_Edge . " is rejected",
		_GShot_With.Bind(_GShot_BadMaxEdge.Bind(_GShot_Edge)))





; ====================================
; ====================================
; ======= 3/ Admitted captures =======
; ====================================
; ====================================

_GShot_StageName(Mode, Extension, World) {
	global DriverPid, _GestureDirectCaptureEpoch
	AssertTrue(_GShot_Capture(World, Mode))
	Job := World.Job()
	AssertEqual(A_Temp . "\ergopti_screenshot_direct_" . DriverPid . "_"
		. _GestureDirectCaptureEpoch . "." . Extension, Job["stage"])
	AssertEqual("direct_" . Mode, Job["kind"])
	AssertEqual(_GestureDirectCaptureEpoch, Job["owner_epoch"])
}
Test("screenshots direct: a saved capture stages a private PNG", _GShot_With.Bind(_GShot_StageName.Bind("save", "png")))
Test("screenshots direct: a clipboard capture stages a private BMP",
	_GShot_With.Bind(_GShot_StageName.Bind("clipboard", "bmp")))

_GShot_Supersedes(World) {
	AssertTrue(_GShot_Capture(World))
	AssertTrue(_GShot_Capture(World))
	_GShot_ExpectResult(World, false, "superseded")
	AssertEqual(1, World.Handles[1]["kills"])
	AssertEqual(0, World.Handles[2]["kills"])
}
Test("screenshots direct: a new capture cancels the previous one", _GShot_With.Bind(_GShot_Supersedes))

_GShot_NoHandle(World) {
	GestureScreenshotWorkerState.spawn_fn := (*) => 0
	AssertFalse(_GShot_Capture(World))
	_GShot_ExpectResult(World, false, "worker construction failed")
	AssertEqual(0, GestureScreenshotWorkerState.jobs.Count)
	AssertEqual(1, World.Count("Screenshot worker construction returned no handle (direct_save)."))
}
Test("screenshots direct: a worker without a handle fails the capture", _GShot_With.Bind(_GShot_NoHandle))

_GShot_SpawnThrows(World) {
	GestureScreenshotWorkerState.spawn_fn := _GShot_Throwing
	AssertFalse(_GShot_Capture(World))
	_GShot_ExpectResult(World, false, "worker construction failed")
	AssertEqual(1, World.Count("Screenshot worker construction failed (direct_save): callback fault."))
}
Test("screenshots direct: a worker that cannot be built fails the capture", _GShot_With.Bind(_GShot_SpawnThrows))

_GShot_StartRefused(Value, World) {
	World.StartResult := Value
	AssertFalse(_GShot_Capture(World))
	_GShot_ExpectResult(World, false, "worker could not start")
	AssertEqual(1, World.Handles[1]["kills"], "the unstarted worker is told to stop")
	AssertEqual(0, GestureScreenshotWorkerState.jobs.Count, "and its job is released")
	AssertEqual(1, World.Cleaned.Length)
}
Test("screenshots direct: a refused start releases the worker", _GShot_With.Bind(_GShot_StartRefused.Bind(false)))
Test("screenshots direct: a throwing start releases the worker", _GShot_With.Bind(_GShot_StartRefused.Bind("throw")))

_GShot_SuspendedDuringSpawn(World) {
	World.OnSpawn := () => Suspend(true)
	AssertFalse(_GShot_Capture(World))
	_GShot_ExpectResult(World, false, "driver suspended")
	AssertEqual(0, World.Handles[1]["starts"], "a suspended driver starts no worker")
	AssertEqual(0, GestureScreenshotWorkerState.jobs.Count)
}
Test("screenshots direct: a suspend while the worker is built stops it", _GShot_With.Bind(_GShot_SuspendedDuringSpawn))

; The reaping poll runs on its own timer: an unanswered capture ends by itself.
_GShot_TimesOutAlone(World) {
	global _GestureDirectCaptures, GESTURE_DIRECT_CAPTURE_TIMEOUT_MS
	Previous := GESTURE_DIRECT_CAPTURE_TIMEOUT_MS
	GESTURE_DIRECT_CAPTURE_TIMEOUT_MS := 250
	try AssertTrue(_GShot_Capture(World))
	finally GESTURE_DIRECT_CAPTURE_TIMEOUT_MS := Previous
	Critical("Off")
	Started := A_TickCount
	_GShot_WaitFor(() => World.Results.Length > 0)
	_GShot_ExpectResult(World, false, "capture timeout")
	AssertTrue(TickElapsed(Started) >= 250, "the capture is not ended before its time")
	AssertEqual(1, World.Handles[1]["kills"])
}
Test("screenshots direct: an unanswered capture times out by itself", _GShot_With.Bind(_GShot_TimesOutAlone))

_GShot_Poll(Spec, World) {
	global _GestureDirectCaptures, _GestureDirectCaptureEpoch
	AssertTrue(_GShot_Capture(World))
	Epoch := _GestureDirectCaptureEpoch
	if Spec == "driver suspended"
		Suspend(true)
	else if Spec == "capture timeout"
		_GestureDirectCaptures[Epoch]["timeout_ms"] := 0
	else if Spec == "worker ownership disappeared"
		GestureScreenshotWorkerState.jobs.Clear()
	GestureDirectCapturePoll(Epoch + 1)
	AssertEqual(0, World.Results.Length, "another generation's poll ends nothing")
	GestureDirectCapturePoll(Epoch)
	if Spec == "running" {
		AssertEqual(0, World.Results.Length, "a live capture stays pending")
		return
	}
	_GShot_ExpectResult(World, false, Spec)
	AssertEqual(Spec == "worker ownership disappeared" ? 0 : 1, World.Handles[1]["kills"])
}
for _GShot_State in ["running", "driver suspended", "capture timeout", "worker ownership disappeared"]
	Test("screenshots direct: poll of a capture, " . _GShot_State, _GShot_With.Bind(_GShot_Poll.Bind(_GShot_State)))
