; tests/unit/gestures/adapters/test_screenshots_region_save.ahk

; ==============================================================================
; MODULE: Region Screenshot Saving (Windows)
; DESCRIPTION:
; What happens once the selected image is being saved, and the edge answers of
; the screenshot owner: publication refusals, late cancellations, debts that
; must still be retried and the keystroke that opens the selection tool.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk
#Include test_screenshots_region.ahk

; A region capture whose selected image is being saved by a fake worker.
_GShot_Saving(World, Callback := true) {
	AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", Callback))
	State := _GShot_Current()
	State["clipboard_sequence"] := CB_GetSequenceNumber()
	AssertTrue(GestureRegionCaptureStartSaveWorker(State["epoch"]))
	return State
}





; ====================================
; ====================================
; ======= 1/ Save completion =========
; ====================================
; ====================================

_GShot_RegionSaved(Callback, World) {
	_GShot_Saving(World, Callback)
	World.Deliver()
	AssertEqual(1, World.Published.Length)
	AssertEqual("C:\gshot\region.png", World.Published[1])
	AssertEqual(0, World.RolledBack.Length)
	AssertEqual(1, World.Count("Region screenshot saved: 'C:\gshot\region.png'."))
	AssertEqual(0, World.Count("completion callback failed"))
	if Callback {
		_GShot_ExpectResult(World, true, "saved")
		AssertEqual(0, World.Notes.Length, "an owner's private file is not announced")
	} else {
		AssertEqual(1, World.Notes.Length, "the user is told where the file is")
		AssertEqual(t("notify.screenshot_saved"), World.Notes[1]["message"])
		AssertEqual("C:\gshot\region.png", World.Notes[1]["title"])
	}
	_GShot_ClipboardBack()
}
for _GShot_Owned in [true, false]
	Test("screenshots region save: saved, with an owner " . _GShot_Owned,
		_GShot_Clip(_GShot_RegionSaved.Bind(_GShot_Owned)))

_GShot_RegionNotSaved(Spec, World) {
	State := _GShot_Saving(World)
	if Spec == "suspended"
		Suspend(true)
	else if Spec == "save timeout"
		State["save_timeout_ms"] := 0
	for _, Job in GestureScreenshotWorkerState.jobs
		World.Files[Job["stage"]] := Spec != "no stage"
	World.Done(1, Spec == "failed exit" ? 2 : 0, Spec == "failed exit" ? "GDI refused." : "")
	Reason := Spec == "failed exit" || Spec == "no stage" ? "save worker failed" : Spec
	_GShot_ExpectResult(World, false, Reason)
	AssertEqual(0, World.Published.Length)
	AssertEqual(0, World.Notes.Length)
	if Spec == "failed exit"
		AssertEqual(1, World.Count("save worker produced no staged image: GDI refused."))
	else if Spec == "no stage"
		AssertEqual(1, World.Count("save worker produced no staged image: exit code 0."))
	_GShot_ClipboardBack()
}
for _GShot_Loss in ["suspended", "save timeout", "failed exit", "no stage"]
	Test("screenshots region save: not saved, " . _GShot_Loss,
		_GShot_Clip(_GShot_RegionNotSaved.Bind(_GShot_Loss)))

_GShot_RegionUnpublished(Spec, World) {
	_GShot_Saving(World)
	World.PublishOk := Spec["ok"], World.PublishOwns := Spec["owns"], World.PublishCreates := Spec["creates"]
	World.Deliver()
	_GShot_ExpectResult(World, false, "save publication failed")
	AssertEqual(Spec["owns"] ? 1 : 0, World.RolledBack.Length)
	AssertEqual(1, World.Count("Region screenshot staging file could not be published."))
	AssertEqual(0, World.Count("Region screenshot saved"))
}
for _GShot_Refusal in [
		Map("ok", false, "owns", true, "creates", true),
		Map("ok", false, "owns", false, "creates", true),
		Map("ok", true, "owns", true, "creates", false)]
	Test("screenshots region save: unpublished, published " . _GShot_Refusal["ok"] . " owned "
		. _GShot_Refusal["owns"] . " present " . _GShot_Refusal["creates"],
		_GShot_Clip(_GShot_RegionUnpublished.Bind(_GShot_Refusal)))

_GShot_RegionCancelledPublish(Spec, World) {
	_GShot_Saving(World)
	World.PublishOwns := Spec["owns"]
	if Spec["how"] == "cancel"
		World.OnPublish := () => GestureScreenshotCancelAll("newer")
	else if Spec["how"] == "suspend"
		World.OnPublish := () => Suspend(true)
	else {
		Job := World.Job()
		World.OnPublish := () => Job["cancel_requested"] := true
	}
	World.Deliver()
	AssertEqual(Spec["owns"] ? 1 : 0, World.RolledBack.Length, "only an owned destination is removed")
	AssertEqual(Spec["how"] == "cancel" ? 1 : 0, World.Results.Length)
	AssertEqual(0, World.Count("Region screenshot saved"))
}
for _GShot_Way in ["cancel", "suspend", "job"]
	for _GShot_Held in [true, false]
		Test("screenshots region save: " . _GShot_Way . " during publication, owned " . _GShot_Held,
			_GShot_Clip(_GShot_RegionCancelledPublish.Bind(Map("how", _GShot_Way, "owns", _GShot_Held))))

_GShot_RegionStaleWorker(World) {
	_GShot_Saving(World)
	Job := World.Job()
	Job["cancel_requested"] := true
	GestureRegionSaveWorkerDone(_GShot_Current()["epoch"], Job["id"], Job, 0, "", "")
	GestureRegionSaveWorkerDone(_GShot_Current()["epoch"], Job["id"] + 1, Job, 0, "", "")
	AssertEqual(0, World.Published.Length, "a canceled or foreign worker publishes nothing")
	AssertEqual(0, World.Results.Length)
}
Test("screenshots region save: a stale worker is ignored", _GShot_Clip(_GShot_RegionStaleWorker))

; The end of a capture leaves no expected clipboard change behind.
_GShot_RegionNoPendingChange(World) {
	Observed := CBClipboardOwner.observer_active
	Pending := CBClipboardOwner.pending
	CBClipboardOwner.observer_active := true
	CBClipboardOwner.pending := []
	try {
		AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", false))
		Expected := _GShot_Current()["expected_change"]
		AssertTrue(GestureRegionCaptureFinish(_GShot_Current()["epoch"], "given up"))
		_GShot_ClipboardBack()
		for Change in CBClipboardOwner.pending
			AssertTrue(Change["id"] != Expected, "the selection tool is no longer expected")
		AssertEqual(0, World.Count("completion callback failed"), "no owner means no call")
	} finally {
		CBClipboardOwner.observer_active := Observed
		CBClipboardOwner.pending := Pending
	}
}
Test("screenshots region save: ending releases the expected change", _GShot_Clip(_GShot_RegionNoPendingChange))

_GShot_RegionOmittedPath(World, Root) {
	AssertTrue(GestureScreenshotRegion("save", ObjBindMethod(World, "Record"), , 0, Map("send", (*) => 0)))
	Path := _GShot_Current()["path"]
	AssertEqual(1, InStr(Path, Root . "\Pictures\screenshots\screenshot_"), Path)
}
Test("screenshots region save: an omitted destination takes a free name",
	_GShot_Clip(_GShot_InProfile.Bind(_GShot_RegionOmittedPath)))





; ================================
; ================================
; ======= 2/ Edge answers ========
; ================================
; ================================

_GShot_UnobservableFile(World, Root) {
	Path := Root . "\owned.bin"
	FileAppend("one", Path)
	Mine := _GestureScreenshotFileSnapshot(Path)
	FileDelete(Path)
	DirCreate(Path)
	AssertFalse(_GestureScreenshotDefaultDeleteFile(Path, Mine), "what cannot be observed is not settled")
}
Test("screenshots region save: an unreadable stage stays a debt", _GShot_Real(_GShot_UnobservableFile))

_GShot_UnreadableLease(World) {
	GestureScreenshotWorkerState.cleanup_stage_fn := 0
	Id := _GShot_Worker(World)
	Job := GestureScreenshotWorkerState.jobs[Id]
	Job["stage_acquired"] := true, Job["stage_lease"] := 0x7FFFFFF0
	AssertFalse(_GestureScreenshotCaptureStage(Job), "no identity, no capture")
	AssertFalse(Job.Get("stage_captured", false))
	Job["stage_lease"] := 0, Job["stage_acquired"] := false
}
Test("screenshots region save: an unreadable lease gives no identity", _GShot_With.Bind(_GShot_UnreadableLease))

_GShot_DiscardDebtRetried(World) {
	World.CleanupResult := 0
	Id := _GShot_Worker(World)
	AssertTrue(_GestureScreenshotDiscardUnstartedWorker(Id))
	AssertTrue(_GShot_Has(Id))
	Critical("Off")
	_GShot_WaitFor(() => World.Cleaned.Length >= 3)
	World.CleanupResult := 1
	_GShot_WaitFor(() => !_GShot_Has(Id))
}
Test("screenshots region save: a discarded worker's debt is retried", _GShot_With.Bind(_GShot_DiscardDebtRetried))

_GShot_SecondTerminal(World) {
	World.CleanupResult := 0
	Id := _GShot_Worker(World)
	World.Done()
	World.Done()
	World.CleanupResult := 1
	AssertTrue(_GestureScreenshotCleanupStage(GestureScreenshotWorkerState.jobs[Id]),
		"a repeated completion does not block the cleanup")
}
Test("screenshots region save: a repeated completion keeps the debt payable",
	_GShot_With.Bind(_GShot_SecondTerminal))

_GShot_PlainCancel(World) {
	World.TerminateResult := 0
	Id := _GShot_Worker(World)
	GestureScreenshotCancelWorker(Id, "canceled")
	AssertEqual(0, World.Count("debt remains"), "only a shutdown reports debt")
}
Test("screenshots region save: a normal cancellation reports no debt", _GShot_With.Bind(_GShot_PlainCancel))

_GShot_NativeAfterRun(World) {
	Seen := []
	Handle := _GestureScreenshotSpawnNative((*) => 0, (Exit, Out, Err) => Seen.Push([Exit, Out, Err]))
	Critical("Off")
	AssertTrue(Handle.start())
	_GShot_WaitFor(() => Seen.Length > 0)
	AssertEqual("", Seen[1][2], "a capture prints nothing")
	AssertEqual("", Seen[1][3])
	AssertEqual(1, Handle.requestTerminate(), "a finished capture is quiet")
}
Test("screenshots region save: a finished capture is quiet", _GShot_With.Bind(_GShot_NativeAfterRun))

_GShot_MissingPath(World) {
	AssertFalse(GestureCaptureRegion(1, 2, 30, 40, "save"))
	AssertEqual(1, World.Count("Screenshot failed: save path is empty."))
}
Test("screenshots region save: a saved capture needs a destination", _GShot_With.Bind(_GShot_MissingPath))

_GShot_SilentFailure(World) {
	GestureScreenshotComplete("Window", "save", "C:\gshot\a.png", false)
	AssertEqual(1, World.Count("Window screenshot failed: ."))
}
Test("screenshots region save: a failure without a reason adds none", _GShot_With.Bind(_GShot_SilentFailure))

; The clipboard stays ours until the copy has been reported or taken back.
_GShot_HeldUntilReported(World) {
	Held := []
	AssertTrue(GestureCaptureRegion(1, 2, 30, 40, "clipboard", "",
		(*) => Held.Push(CBClipboardOwner.active.Count)))
	World.Deliver()
	AssertEqual(1, Held.Length)
	AssertEqual(1, Held[1])
	AssertEqual(0, CBClipboardOwner.active.Count)
}
Test("screenshots region save: the clipboard is held until the copy is reported",
	_GShot_With.Bind(_GShot_HeldUntilReported))





; =====================================
; =====================================
; ======= 3/ Retained ownership =======
; =====================================
; =====================================

; A removal refused once, here by a handle that denies deletion, works later.
_GShot_DeniedThenRemoved(World, Root) {
	Stage := Root . "\stage.png"
	GestureScreenshotWorkerState.spawn_fn := ObjBindMethod(World, "Spawn")
	Id := _GestureScreenshotCreateWorker("fixture", 7, Stage,
		() => FileOpen(Stage, "w").Write("pixels"), (*) => 0)
	World.Handles[1]["capture"].Call()
	Holder := FileOpen(Stage, "r-d")
	try {
		World.Done()
		AssertTrue(GestureScreenshotWorkerState.jobs.Has(Id), "a held stage stays a debt")
	} finally Holder.Close()
	AssertTrue(_GestureScreenshotCleanupStage(GestureScreenshotWorkerState.jobs[Id]))
	AssertFalse(FileExist(Stage) != "")
}
Test("screenshots region save: a refused removal succeeds later", _GShot_Real(_GShot_DeniedThenRemoved))

; A removal that asks for itself again while it is under way.
_GShot_Reenter(Job, Answers, Stage) {
	static Inside := false
	if Inside
		return 1
	Inside := true
	try Answers.Push(_GestureScreenshotCleanupStage(Job))
	finally Inside := false
	return 1
}

_GShot_ReentrantCleanup(World) {
	Answers := []
	Id := _GShot_Worker(World)
	Job := GestureScreenshotWorkerState.jobs[Id]
	GestureScreenshotWorkerState.cleanup_stage_fn := _GShot_Reenter.Bind(Job, Answers)
	World.Done()
	AssertEqual(1, Answers.Length)
	AssertEqual(false, Answers[1], "a removal under way is not started twice")
}
Test("screenshots region save: cleanup is not reentrant", _GShot_With.Bind(_GShot_ReentrantCleanup))

_GShot_RepeatedDoneRetries(World) {
	World.CleanupResult := 0
	Id := _GShot_Worker(World)
	World.Done()
	World.CleanupResult := 1
	World.Done()
	AssertFalse(_GShot_Has(Id), "a repeated completion retries the removal at once")
}
Test("screenshots region save: a repeated completion retries", _GShot_With.Bind(_GShot_RepeatedDoneRetries))

_GShot_DiscardFencesCapture(World) {
	Ran := []
	World.TerminateResult := 0
	Id := _GShot_Worker(World, (*) => 0, "C:\gshot\stage.png", () => Ran.Push(1))
	AssertTrue(_GestureScreenshotStartWorker(Id))
	AssertTrue(_GestureScreenshotDiscardUnstartedWorker(Id))
	AssertThrows(World.Handles[1]["capture"], "a discarded worker must not capture")
	AssertEqual(0, Ran.Length)
}
Test("screenshots region save: a discarded worker captures nothing", _GShot_With.Bind(_GShot_DiscardFencesCapture))

class _GShotReleased {
	__New(Seen) => this.Seen := Seen
	Call() => 0
	__Delete() => this.Seen.Push(1)
}

_GShot_TerminatedTask(World) {
	Released := []
	Seen := []
	Handle := _GestureScreenshotSpawnNative(_GShotReleased(Released), (Exit, Out, Err) => Seen.Push(Err))
	Critical("Off")
	Handle.requestTerminate()
	AssertFalse(Handle.start(), "a terminated capture cannot start")
	Handle := _GestureScreenshotSpawnNative(_GShotReleased(Released), (Exit, Out, Err) => Seen.Push(Err))
	TestTimersHeld(() => (AssertTrue(Handle.start()), Handle.requestTerminate()))
	_GShot_WaitFor(() => Seen.Length > 0)
	AssertEqual("terminated before capture", Seen[1])
	AssertTrue(Released.Length >= 1, "a finished task keeps no hold on its capture")
}
Test("screenshots region save: a terminated task says so and lets go", _GShot_With.Bind(_GShot_TerminatedTask))

_GShot_NoCallbackNoFault(World) {
	AssertTrue(GestureCaptureRegion(1, 2, 30, 40, "save", "C:\gshot\f.png"))
	GestureScreenshotCancelAll()
	AssertEqual(0, World.Count("completion callback failed"), "no owner means no call")
}
Test("screenshots region save: a capture without owner calls nothing", _GShot_With.Bind(_GShot_NoCallbackNoFault))

_GShot_RegionExpectsTool(World) {
	Observed := CBClipboardOwner.observer_active
	Pending := CBClipboardOwner.pending
	CBClipboardOwner.observer_active := true
	CBClipboardOwner.pending := []
	Found := []
	try {
		AssertTrue(_GShot_Region(World, (*) => Found.Push(_GShot_Expected())))
		AssertEqual(1, Found.Length)
		AssertTrue(Found[1], "the tool's copy is expected, not taken for the user's")
	} finally {
		GestureScreenshotCancelAll()
		CBClipboardOwner.observer_active := Observed
		CBClipboardOwner.pending := Pending
	}
}
_GShot_Expected() {
	Expected := _GShot_Current()["expected_change"]
	for Change in CBClipboardOwner.pending
		if Change["id"] == Expected
			return true
	return false
}
Test("screenshots region save: the selection tool's copy is expected", _GShot_Clip(_GShot_RegionExpectsTool))

; A region without a save worker must not cancel whichever worker is first.
_GShot_EndKeepsOthers(World) {
	AssertTrue(_GShot_Region(World))
	Epoch := _GShot_Current()["epoch"]
	GestureScreenshotWorkerState.generation := 0
	Id := _GShot_Worker(World)
	AssertEqual(1, Id)
	AssertTrue(GestureRegionCaptureFinish(Epoch, "given up", true))
	AssertEqual(0, World.Handles[1]["kills"])
}
Test("screenshots region save: ending cancels only its own worker", _GShot_Clip(_GShot_EndKeepsOthers))

_GShot_HandsBackThreadState(World) {
	Critical("Off")
	Started := _GShot_Region(World)
	After := A_IsCritical
	Critical("On")
	AssertTrue(Started)
	AssertEqual(0, After, "the caller's thread stays interruptible")
}
Test("screenshots region save: starting leaves the thread interruptible",
	_GShot_Clip(_GShot_HandsBackThreadState))

_GShot_SequenceMessage(World) {
	try _GestureScreenshotRegionCapture("C:\gshot\s.png", -1)
	catch ValueError as Err {
		AssertContains(Err.Message, "captured clipboard sequence")
		return
	}
	Assert(false, "a sequence out of range must be refused")
}
Test("screenshots region save: a refused sequence says why", _GShot_With.Bind(_GShot_SequenceMessage))
