; tests/unit/gestures/adapters/test_screenshots_polls.ahk

; ==============================================================================
; MODULE: Screenshot Polls and Retained Ownership (Windows)
; DESCRIPTION:
; A finished capture leaves no timer behind, a pending removal keeps only what it
; needs, and the defaults the user meets: the selection keystroke, the kept size
; of a region and the time after which a capture is given up.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_region_save.ahk





; =================================
; =================================
; ======= 1/ No stray timer =======
; =================================
; =================================

; Lets several 100 ms poll periods pass.
_GShot_LetPollsRun() {
	Sleep(350) ; host-bound: the absence of a poll only shows across several 100 ms periods
}

; A quiescent job nobody scheduled stays put unless a stray retry timer runs.
_GShot_NoStrayRetry(Before, World) {
	Id := _GShot_Worker(World)
	Job := GestureScreenshotWorkerState.jobs[Id]
	Before.Call(World, Id, Job)
	Critical("Off")
	_GShot_LetPollsRun()
	Cleaned := World.Cleaned.Length
	Job["quiescent"] := true
	_GShot_LetPollsRun()
	AssertEqual(Cleaned, World.Cleaned.Length, "no retry poll keeps running when nothing is owed")
	AssertTrue(_GShot_Has(Id))
}
_GShot_NothingOwed(World, Id, Job) {
	_GestureScreenshotScheduleCleanup()
}
_GShot_OwedAtShutdown(World, Id, Job) {
	World.CleanupResult := 0
	Other := _GShot_Worker(World)
	GestureScreenshotCancelWorker(Other, "shutdown")
	AssertTrue(_GShot_Has(Other))
}
Test("screenshots polls: a running worker arms no retry", _GShot_With.Bind(_GShot_NoStrayRetry.Bind(_GShot_NothingOwed)))
Test("screenshots polls: a shutdown debt arms no retry", _GShot_With.Bind(_GShot_NoStrayRetry.Bind(_GShot_OwedAtShutdown)))

; A capture reinstated under a finished epoch is only touched by a leftover poll.
_GShot_NoDirectPollLeft(World) {
	global _GestureDirectCaptures
	Critical("Off")
	AssertTrue(_GShot_Capture(World))
	for Epoch, State in _GestureDirectCaptures {
		Kept := State, Number := Epoch
	}
	_GShot_LetPollsRun()
	AssertTrue(GestureDirectCaptureFinish(Number, false, "given up"))
	_GShot_LetPollsRun()
	Kept["timeout_ms"] := 0
	_GestureDirectCaptures[Number] := Kept
	_GShot_LetPollsRun()
	AssertTrue(_GestureDirectCaptures.Has(Number), "no poll outlives its capture")
	_GestureDirectCaptures.Delete(Number)
}
Test("screenshots polls: a finished direct capture is not polled", _GShot_With.Bind(_GShot_NoDirectPollLeft))

_GShot_NoRegionPollLeft(World) {
	global _GestureRegionCapture
	Critical("Off")
	AssertTrue(_GShot_Region(World))
	State := _GShot_Current()
	_GShot_LetPollsRun()
	AssertTrue(GestureRegionCaptureFinish(State["epoch"], "given up"))
	_GShot_LetPollsRun()
	State["selection_timeout_ms"] := 0
	_GestureRegionCapture := State
	_GShot_LetPollsRun()
	Kept := IsObject(_GShot_Current())
	_GestureRegionCapture := false
	AssertTrue(Kept, "no poll outlives its capture")
}
Test("screenshots polls: a finished region capture is not polled", _GShot_Clip(_GShot_NoRegionPollLeft))

; The same while the selected image is being saved, first poll or later ones.
_GShot_NoSavePollLeft(Periods, World) {
	global _GestureRegionCapture
	Critical("Off")
	AssertTrue(_GShot_Region(World, (*) => _GShot_Select()))
	State := _GShot_Current()
	_GShot_WaitFor(() => State["save_started"])
	if Periods
		_GShot_LetPollsRun()
	AssertTrue(GestureRegionCaptureFinish(State["epoch"], "given up", true))
	_GShot_LetPollsRun()
	State["save_timeout_ms"] := 0
	_GestureRegionCapture := State
	_GShot_LetPollsRun()
	Kept := IsObject(_GShot_Current())
	_GestureRegionCapture := false
	AssertTrue(Kept, "no poll outlives its capture")
}
for _GShot_Periods in [false, true]
	Test("screenshots polls: a finished save is not polled, after periods " . _GShot_Periods,
		_GShot_Clip(_GShot_NoSavePollLeft.Bind(_GShot_Periods)))





; =======================================
; =======================================
; ======= 2/ Retained ownership =========
; =======================================
; =======================================

_GShot_DiscardedNeverStarts(World) {
	World.CleanupResult := 0
	Ran := []
	Id := _GShot_Worker(World, (*) => 0, "C:\gshot\stage.png", () => Ran.Push(1))
	AssertTrue(_GestureScreenshotDiscardUnstartedWorker(Id))
	AssertFalse(_GestureScreenshotStartWorker(Id), "a discarded worker is never started")
	AssertEqual(0, World.Handles[1]["starts"])
	AssertThrows(World.Handles[1]["capture"], "and never captures")
	AssertEqual(0, Ran.Length)
	World.CleanupResult := 1
}
Test("screenshots polls: a discarded worker stays refused", _GShot_With.Bind(_GShot_DiscardedNeverStarts))

_GShot_CanceledDebtRetried(World) {
	World.CleanupResult := 0
	Id := _GShot_Worker(World)
	GestureScreenshotCancelWorker(Id, "canceled")
	World.Done()
	Critical("Off")
	_GShot_WaitFor(() => World.Cleaned.Length >= 3)
	World.CleanupResult := 1
	_GShot_WaitFor(() => !_GShot_Has(Id))
}
Test("screenshots polls: a canceled worker's debt is retried", _GShot_With.Bind(_GShot_CanceledDebtRetried))

class _GShotOwnerDone {
	__New(Released) => this.Released := Released
	Call(*) => 0
	__Delete() => this.Released.Push(1)
}

_GShot_DebtReleasesOwner(World) {
	World.CleanupResult := 0
	Released := []
	Id := _GShot_Worker(World, _GShotOwnerDone(Released))
	World.Done()
	AssertTrue(_GShot_Has(Id), "the removal is still owed")
	AssertEqual(1, Released.Length, "a delivered owner is not kept by a pending removal")
	World.CleanupResult := 1
}
Test("screenshots polls: a pending removal keeps no owner", _GShot_With.Bind(_GShot_DebtReleasesOwner))

_GShot_FinishedTaskReleases(World) {
	Released := []
	Seen := []
	Handle := _GestureScreenshotSpawnNative(_GShotReleased(Released), (*) => Seen.Push(1))
	Critical("Off")
	AssertTrue(Handle.start())
	_GShot_WaitFor(() => Seen.Length > 0)
	AssertEqual(1, Released.Length, "a finished task holds its capture no longer")
	AssertEqual(1, Handle.requestTerminate(), "while its handle is still held")
}
Test("screenshots polls: a finished task releases its capture", _GShot_With.Bind(_GShot_FinishedTaskReleases))

; The snapshot is lost: the report names which capture could not restore it.
_GShot_LostSnapshot(World) {
	AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", false))
	State := _GShot_Current()
	Original := State["original_clipboard"]
	State["original_clipboard"] := "__CB_SAVE_ERROR__"
	GestureRegionCaptureFinish(State["epoch"], "given up")
	AssertEqual(1, World.Count("Restore debt from gesture_region_capture_given up rejected"))
	AssertEqual(1, World.Count("clipboard restore is pending after a transient failure (given up)"))
	CB_EndOwnedTransaction(State["owner_token"])
	A_Clipboard := Original
}
Test("screenshots polls: a failed restore names the capture", _GShot_Clip(_GShot_LostSnapshot))





; ==============================
; ==============================
; ======= 3/ Defaults ==========
; ==============================
; ==============================

_GShot_DefaultKeystroke(World) {
	global _AHK_SendBatch, _AHK_SendEvent
	Previous := [_AHK_SendBatch, _AHK_SendEvent]
	Sent := []
	_AHK_SendBatch := (Keys) => Sent.Push(Keys)
	_AHK_SendEvent := (Keys) => Sent.Push(Keys)
	try AssertTrue(GestureScreenshotRegion("clipboard"))
	finally {
		_AHK_SendBatch := Previous[1]
		_AHK_SendEvent := Previous[2]
	}
	AssertEqual(1, Sent.Length)
	Stroke := StrReplace(Sent[1], "{Blind}")
	AssertContains(Stroke, "#", "the Windows key")
	AssertContains(Stroke, "+", "with Shift")
	AssertContains(Stroke, "{s}", "and S open the selection tool")
}
Test("screenshots polls: the selection tool is opened with Win+Shift+S", _GShot_Clip(_GShot_DefaultKeystroke))

_GShot_KeptSize(World, Root) {
	Path := Root . "\region.png"
	A_Clipboard := "gshot user text"
	AssertTrue(GestureScreenshotRegion("save", ObjBindMethod(World, "Record"), Path, ,
		Map("send", (*) => _GShot_Select(60, 40))))
	_GShot_WaitFor(() => World.Results.Length > 0)
	_GShot_ExpectResult(World, true, "saved")
	Size := _GShot_PngSize(Path)
	AssertEqual(60, Size[1], "without a longest edge the selection keeps its size")
	AssertEqual(40, Size[2])
	_GShot_ClipboardBack()
}
Test("screenshots polls: a region keeps the selected size", _GShot_Real(_GShot_KeptSize))

_GShot_FiveSeconds(World) {
	global _GestureDirectCaptures
	AssertTrue(_GShot_Capture(World))
	for _, State in _GestureDirectCaptures
		AssertEqual(5000, State["timeout_ms"], "a capture is given up after five seconds")
	AssertTrue(_GShot_Region(World))
	AssertEqual(5000, _GShot_Current()["save_timeout_ms"], "and so is saving a selection")
}
Test("screenshots polls: a silent capture is given up after five seconds", _GShot_Clip(_GShot_FiveSeconds))
