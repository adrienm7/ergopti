; tests/unit/gestures/adapters/test_screenshots_contract.ahk

; ==============================================================================
; MODULE: Screenshot Module Answers (Windows)
; DESCRIPTION:
; What the screenshot owner answers to each of its entry points when an argument
; is left out, when a worker ends or is refused at an unusual moment, and when
; the capture ends while the module is still waiting for the selected image.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_region_save.ahk





; ====================================
; ====================================
; ======= 1/ Omitted arguments =======
; ====================================
; ====================================

_GShotC_EndKeepsWorker(World) {
	State := _GShot_Saving(World)
	AssertTrue(GestureRegionCaptureFinish(State["epoch"], "given up"))
	AssertEqual(0, World.Handles[1]["kills"], "a worker is canceled only when asked to")
}
Test("screenshots contract: ending a capture does not cancel by itself", _GShot_Clip(_GShotC_EndKeepsWorker))

_GShotC_FinishNoReason(World) {
	global _GestureDirectCaptureEpoch
	AssertTrue(_GShot_Capture(World))
	AssertTrue(GestureDirectCaptureFinish(_GestureDirectCaptureEpoch, true))
	_GShot_ExpectResult(World, true, "")
}
Test("screenshots contract: a success carries no reason", _GShot_With.Bind(_GShotC_FinishNoReason))

_GShotC_RegionKeepsSize(World, Root) {
	Stage := Root . "\selection.png"
	_GShot_Select(60, 40)
	_GestureScreenshotRegionCapture(Stage, CB_GetSequenceNumber()).Call()
	Size := _GShot_PngSize(Stage)
	AssertEqual(60, Size[1], "without a limit the selection keeps its width")
	AssertEqual(40, Size[2])
}
Test("screenshots contract: a selection is saved at its own size", _GShot_Real(_GShotC_RegionKeepsSize))

_GShotC_CopyWithoutAdmission(World, Root) {
	global GESTURE_SCREENSHOT_BMP_ENCODER
	Stage := Root . "\copy.bmp"
	_GestureScreenshotCaptureScreen(0, 0, 20, 10, GESTURE_SCREENSHOT_BMP_ENCODER, Stage, 0)
	Answer := _GestureScreenshotDefaultPublishClipboard(Stage)
	AssertTrue(Answer["published"] ? true : false, "no admission means publish at once")
	AssertTrue(Answer["sequence"] > 0)
}
Test("screenshots contract: an image is copied without an admission check",
	_GShot_Real(_GShotC_CopyWithoutAdmission))

_GShotC_TextSnapshot(World) {
	Ports := Map("save", (*) => "gshot kept text")
	AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", true, Ports),
		"only the failure marker refuses a snapshot")
	AssertTrue(GestureRegionCaptureFinish(_GShot_Current()["epoch"], "given up"))
	_GShot_WaitFor(() => A_Clipboard == "gshot kept text")
}
Test("screenshots contract: a text snapshot is restored", _GShot_Clip(_GShotC_TextSnapshot))




; A clear that could not say which clipboard generation it made.
_GShotC_UnknownGeneration(World) {
	Ports := Map("clear", (*) => Map("sequence", 0))
	AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", true, Ports))
	A_Clipboard := "gshot later copy"
	AssertTrue(GestureRegionCaptureFinish(_GShot_Current()["epoch"], "given up"))
	AssertEqual("gshot later copy", A_Clipboard, "what cannot be told apart is not overwritten")
	AssertEqual(1, World.Count("yielded to observable clipboard content."), "and the log says so")
}
Test("screenshots contract: an unknown clipboard generation yields to the newer content",
	_GShot_Clip(_GShotC_UnknownGeneration))



; =====================================
; =====================================
; ======= 2/ Workers that end =========
; =====================================
; =====================================

_GShotC_RunsOnce(World, Root) {
	Stage := Root . "\once.png"
	GestureScreenshotWorkerState.spawn_fn := ObjBindMethod(World, "Spawn")
	_GestureScreenshotCreateWorker("fixture", 7, Stage,
		() => FileOpen(Stage, "w").Write("pixels"), (*) => 0)
	World.Handles[1]["capture"].Call()
	try {
		AssertThrows(World.Handles[1]["capture"])
		try World.Handles[1]["capture"].Call()
		catch as Err
			AssertEqual("Screenshot capture ownership is no longer current.", Err.Message)
	} finally World.Done()
}
Test("screenshots contract: a capture runs once", _GShot_Real(_GShotC_RunsOnce))

_GShotC_Fail(*) {
	throw Error("")
}

_GShotC_FailedExit(World) {
	Seen := []
	Handle := _GestureScreenshotSpawnNative(_GShotC_Fail, (Exit, Out, Err) => Seen.Push(Exit))
	Critical("Off")
	AssertTrue(Handle.start())
	_GShot_WaitFor(() => Seen.Length > 0)
	AssertEqual(1, Seen[1], "a failed capture exits with 1")
}
Test("screenshots contract: a failed capture reports exit code 1", _GShot_With.Bind(_GShotC_FailedExit))

class _GShotC_Handle {
	__New(Seen) => this.Seen := Seen
	start(*) => true
	requestTerminate(*) => 1
	__Delete() => this.Seen.Push(A_IsCritical)
}

_GShotC_ReleasedUninterrupted(World) {
	Seen := []
	GestureScreenshotWorkerState.spawn_fn := (*) => _GShotC_Handle(Seen)
	Id := _GShot_Worker(World)
	Critical("Off")
	GestureScreenshotWorkerDone(Id, 0, "", "")
	AssertEqual(1, Seen.Length, "the finished worker is released")
	AssertTrue(Seen[1] != 0, "no other thread runs while its job leaves the registry")
}
Test("screenshots contract: a job leaves the registry uninterrupted",
	_GShot_With.Bind(_GShotC_ReleasedUninterrupted))

_GShotC_SuspendedRequest(World) {
	World.OnSpawn := () => Suspend(true)
	AssertFalse(_GShot_Capture(World))
	_GShot_ExpectResult(World, false, "driver suspended")
	AssertEqual(1, World.Handles[1]["kills"], "the worker is told to stop")
	AssertEqual(0, World.Handles[1]["starts"])
}
Test("screenshots contract: suspending during a request stops its worker",
	_GShot_With.Bind(_GShotC_SuspendedRequest))

_GShotC_SuspendedRegionSpawn(World) {
	AssertTrue(_GShot_Region(World))
	State := _GShot_Current()
	State["clipboard_sequence"] := 5
	World.OnSpawn := () => Suspend(true)
	AssertFalse(GestureRegionCaptureStartSaveWorker(State["epoch"]))
	AssertEqual(1, World.Handles[1]["kills"], "the save worker is told to stop")
}
Test("screenshots contract: suspending during a save request stops its worker",
	_GShot_Clip(_GShotC_SuspendedRegionSpawn))

_GShotC_SuspendedPoll(World) {
	State := _GShot_Saving(World)
	Suspend(true)
	GestureRegionCapturePoll(State["epoch"])
	_GShot_ExpectResult(World, false, "suspended")
	AssertEqual(1, World.Handles[1]["kills"], "the running save worker is told to stop")
}
Test("screenshots contract: a suspended save is canceled", _GShot_Clip(_GShotC_SuspendedPoll))

; The keystroke port starts the save worker, then the start goes wrong.
_GShotC_WorkerThen(Spec) {
	State := _GShot_Current()
	State["clipboard_sequence"] := CB_GetSequenceNumber()
	GestureRegionCaptureStartSaveWorker(State["epoch"])
	if Spec == "throws"
		_GShot_Throwing()
	Suspend(true)
}

_GShotC_LostStart(Spec, World) {
	AssertFalse(_GShot_Region(World, (*) => _GShotC_WorkerThen(Spec)))
	AssertEqual(1, World.Handles[1]["kills"], "no worker outlives a start that failed")
	_GShot_ClipboardBack()
}
for _GShotC_How in ["throws", "suspends"]
	Test("screenshots contract: a start that " . _GShotC_How . " cancels its worker",
		_GShot_Clip(_GShotC_LostStart.Bind(_GShotC_How)))





; ======================================
; ======================================
; ======= 3/ Workers that never run ====
; ======================================
; ======================================

_GShotC_NoSaveWorker(Spec, World) {
	AssertTrue(_GShot_Region(World))
	State := _GShot_Current()
	State["clipboard_sequence"] := 5
	GestureScreenshotWorkerState.spawn_fn := Spec == "suspended"
		? (*) => (Suspend(true), 0) : (*) => 0
	AssertFalse(GestureRegionCaptureStartSaveWorker(State["epoch"]))
	AssertFalse(State["save_started"], "nothing is being saved")
	AssertEqual(0, World.Results.Length, "the caller decides how the capture ends")
}
for _GShotC_Refusal in ["plain", "suspended"]
	Test("screenshots contract: a refused save worker changes nothing, " . _GShotC_Refusal,
		_GShot_Clip(_GShotC_NoSaveWorker.Bind(_GShotC_Refusal)))

_GShotC_EarlyCompletion(World) {
	AssertTrue(_GShot_Region(World))
	Job := Map("cancel_requested", false, "stage", "C:\gshot\stray.png")
	GestureRegionSaveWorkerDone(_GShot_Current()["epoch"], 99, Job, 0, "", "")
	AssertEqual(0, World.Published.Length, "a capture with no save worker ignores completions")
	AssertEqual(0, World.Results.Length)
}
Test("screenshots contract: a completion before any save worker is ignored",
	_GShot_Clip(_GShotC_EarlyCompletion))





; =======================================
; =======================================
; ======= 4/ Ended while waiting ========
; =======================================
; =======================================

; While the module waits for the image, a newer request ends this capture.
_GShotC_Supersede(*) {
	GestureScreenshotCancelAll("newer")
	_GShot_Select()
}

_GShotC_EndedWhileWaiting(World) {
	global GESTURE_REGION_CLIPWAIT_PROBE_SEC
	Probe := GESTURE_REGION_CLIPWAIT_PROBE_SEC
	AssertTrue(_GShot_Region(World))
	Epoch := _GShot_Current()["epoch"]
	try {
		; Long enough for the pending timer to run inside the wait.
		GESTURE_REGION_CLIPWAIT_PROBE_SEC := TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000
		Critical("Off")
		SetTimer(_GShotC_Supersede, -1)
		GestureRegionCapturePoll(Epoch)
	} finally GESTURE_REGION_CLIPWAIT_PROBE_SEC := Probe
	_GShot_ExpectResult(World, false, "newer")
	AssertEqual(0, World.Handles.Length, "an ended capture saves nothing")
	AssertEqual(0, World.Count("save worker could not start"), "and reports no failure")
}
Test("screenshots contract: a capture ended while waiting stays ended",
	_GShot_Clip(_GShotC_EndedWhileWaiting))
