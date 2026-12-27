; tests/unit/gestures/adapters/test_screenshots_region_save.ahk

; ==============================================================================
; MODULE: Region Screenshot Saving (Windows)
; DESCRIPTION:
; What happens once the selected image is being saved, and the edge answers of
; the screenshot owner: publication refusals, late cancellations, debts that
; must still be retried and the keystroke that opens the selection tool.
; ==============================================================================

#Requires AutoHotkey v2.0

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
