; tests/unit/gestures/adapters/test_screenshots_retries.ahk

; ==============================================================================
; MODULE: Screenshot Retries and First Numbers (Windows)
; DESCRIPTION:
; What a refused cleanup still owes after a cancellation, how often a finished
; worker is cleaned, what is read and written without another thread in between,
; and the number the first capture of a driver takes.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_polls.ahk
#Include ../engine/gesture_child.ahk

; The worker registry, noting whether another thread could run at each access.
class _GShotR_Jobs extends Map {
	Written := []
	Asked := []
	Copied := []
	__Item[Key] {
		get => super[Key]
		set {
			this.Written.Push(A_IsCritical)
			super[Key] := value
		}
	}
	Has(Key) {
		this.Asked.Push(A_IsCritical)
		return super.Has(Key)
	}
	Clone() {
		this.Copied.Push(A_IsCritical)
		return super.Clone()
	}
}





; =====================================
; =====================================
; ======= 1/ What is still owed =======
; =====================================
; =====================================

; The driver closes on a worker that will not stop, while another is quiet but not removed.
_GShotR_ShutdownKeepsOthers(World) {
	Quiet := _GShot_Worker(World)
	AssertTrue(GestureScreenshotCancelWorker(Quiet, "canceled"))
	World.TerminateResult := 0
	Busy := _GShot_Worker(World)
	AssertFalse(GestureScreenshotCancelWorker(Busy, "shutdown"))
	Critical("Off")
	_GShot_WaitFor(() => !_GShot_Has(Quiet))
	AssertTrue(_GShot_Has(Busy), "a worker still running keeps its stage")
}
Test("screenshots retries: closing one worker still removes the quiet ones", _GShot_With.Bind(_GShotR_ShutdownKeepsOthers))

_GShotR_BusyRetry(World) {
	Id := _GShot_Worker(World)
	Job := GestureScreenshotWorkerState.jobs[Id]
	Job["quiescent"] := true, Job["cleanup_claimed"] := true
	_GestureScreenshotRetryCleanup()
	AssertEqual(0, World.Cleaned.Length, "another thread is removing it")
	Job["cleanup_claimed"] := false
	Critical("Off")
	_GShot_WaitFor(() => !_GShot_Has(Id))
}
Test("screenshots retries: a retry refused by a busy cleanup comes back", _GShot_With.Bind(_GShotR_BusyRetry))

_GShotR_DiscardFinished(World) {
	World.CleanupResult := 0
	Id := _GShot_Worker(World)
	World.Done()
	AssertEqual(1, World.Cleaned.Length)
	AssertTrue(_GestureScreenshotDiscardUnstartedWorker(Id))
	AssertEqual(2, World.Cleaned.Length, "discarding a finished worker tries the removal once")
	AssertEqual(0, World.Handles[1]["kills"], "and asks nothing of a worker that ended")
}
Test("screenshots retries: discarding a finished worker cleans once", _GShot_With.Bind(_GShotR_DiscardFinished))

; The save worker ends while it is told to stop, and its stage resists.
_GShotR_FailedLaunch(World) {
	AssertTrue(_GShot_Region(World))
	Epoch := _GShot_Current()["epoch"]
	_GShot_Select()
	World.CleanupResult := 0
	GestureScreenshotWorkerState.spawn_fn := (Capture, Done) => {
		start: (*) => false,
		requestTerminate: (*) => (Done.Call(1, "", ""), 1)
	}
	GestureRegionCapturePoll(Epoch)
	_GShot_ExpectResult(World, false, "save launch failure")
	; Its completion, its cancellation, its discard, then the end of the capture.
	AssertEqual(4, World.Cleaned.Length, "the end of the capture tries the removal once more")
}
Test("screenshots retries: a failed launch tries the removal until the end", _GShot_Clip(_GShotR_FailedLaunch))





; ===================================
; ===================================
; ======= 2/ Late completions =======
; ===================================
; ===================================

; A completion past the deadline tells a worker still running to stop.
_GShotR_LateDirect(World) {
	global _GestureDirectCaptureEpoch, _GestureDirectCaptures
	AssertTrue(_GShot_Capture(World))
	Epoch := _GestureDirectCaptureEpoch, Job := World.Job()
	_GestureDirectCaptures[Epoch]["timeout_ms"] := 0
	GestureDirectCaptureWorkerDone(Epoch, Job["id"], Job, 0, "", "")
	_GShot_ExpectResult(World, false, "capture timeout")
	AssertEqual(1, World.Handles[1]["kills"], "a running worker is told to stop")
}
Test("screenshots retries: a late direct capture stops its worker", _GShot_With.Bind(_GShotR_LateDirect))

_GShotR_LateRegion(World) {
	State := _GShot_Saving(World)
	Job := World.Job()
	State["save_timeout_ms"] := 0
	GestureRegionSaveWorkerDone(State["epoch"], Job["id"], Job, 0, "", "")
	_GShot_ExpectResult(World, false, "save timeout")
	AssertEqual(1, World.Handles[1]["kills"], "a running worker is told to stop")
}
Test("screenshots retries: a late region save stops its worker", _GShot_Clip(_GShotR_LateRegion))

; A capture that ends inside start() needs no poll: one left behind would end this state.
_GShotR_EndedInStart(World) {
	global _GestureDirectCaptureEpoch, _GestureDirectCaptures
	GestureScreenshotWorkerState.spawn_fn := (Capture, Done) => {
		start: (*) => (Done.Call(1, "", "over"), true),
		requestTerminate: (*) => 1
	}
	AssertTrue(_GShot_Capture(World))
	Epoch := _GestureDirectCaptureEpoch
	AssertFalse(_GestureDirectCaptures.Has(Epoch), "it ended before start() answered")
	_GestureDirectCaptures[Epoch] := Map("worker_id", 0, "started_tick", A_TickCount, "timeout_ms", 0, "callback", 0)
	Critical("Off")
	_GShot_LetPollsRun()
	AssertTrue(_GestureDirectCaptures.Has(Epoch), "nothing polls a capture that is over")
	_GestureDirectCaptures.Delete(Epoch)
}
Test("screenshots retries: a capture over at once is not polled", _GShot_With.Bind(_GShotR_EndedInStart))





; =========================================
; =========================================
; ======= 3/ Uninterrupted registry =======
; =========================================
; =========================================

_GShotR_Uninterrupted(World) {
	Jobs := _GShotR_Jobs()
	GestureScreenshotWorkerState.jobs := Jobs
	Critical("Off")
	Id := _GShot_Worker(World)
	AssertEqual(1, Jobs.Written.Length)
	AssertTrue(Jobs.Written[1] != 0, "a job enters the registry uninterrupted")
	Jobs.Asked.Length := 0
	AssertTrue(_GestureScreenshotStartWorker(Id))
	AssertEqual(2, Jobs.Asked.Length, "before and after the start")
	for Index, Setting in Jobs.Asked
		AssertTrue(Setting != 0, "the registry is asked uninterrupted, time " . Index)
	GestureScreenshotCancelAll("given up")
	AssertEqual(1, Jobs.Copied.Length)
	AssertTrue(Jobs.Copied[1] != 0, "the workers to cancel are listed uninterrupted")
	AssertEqual(0, A_IsCritical, "and the caller stays interruptible")
}
Test("screenshots retries: the registry is used uninterrupted", _GShot_With.Bind(_GShotR_Uninterrupted))





; ===========================================
; ===========================================
; ======= 4/ Refusals and first names =======
; ===========================================
; ===========================================

; A receipt without its « ok » proves nothing about a file: it is refused, not an error.
_GShotR_BareReceipt(World, Root) {
	Path := Root . "\kept.bin"
	FileAppend("kept", Path)
	AssertFalse(_GestureScreenshotSnapshotMatches(Map(), Path))
	AssertFalse(_GestureScreenshotDefaultDeleteFile(Path, Map()))
	AssertFalse(_GestureScreenshotRollbackFile(Path, Map("owned", Path)))
	AssertEqual(0, World.Count("rollback threw"))
	AssertEqual("kept", FileRead(Path), "the file stays")
}
Test("screenshots retries: a bare receipt deletes nothing", _GShot_Real(_GShotR_BareReceipt))

; The focused window closed before its place was read.
_GShotR_ClosedWindow(World) {
	WMGetFocused.DefineProp("Call", { Call: (*) => Map("hwnd", 1) })
	try GestureScreenshotWindow("save")
	finally WMGetFocused.DeleteProp("Call")
	AssertEqual(1, World.Count("screenshot_window: WinGetPos failed."), "the log says why nothing is captured")
	AssertEqual(0, World.Handles.Length)
}
Test("screenshots retries: a window closed meanwhile is reported", _GShot_With.Bind(_GShotR_ClosedWindow))

; A process of its own: every other test here moves the counters.
_GShotR_FirstNumbers() {
	Lines := StrSplit(Trim(_GMNU_RunChild(_DriverProductionFileForSymbol("GestureScreenshotPath"), [
		"DriverPid := 42",
		'EnvSet("USERPROFILE", A_ScriptDir)',
		'Note(GestureScreenshotPath())',
		'Note(GestureScreenshotCancelAll("first"))',
		'GestureScreenshotWorkerState.spawn_fn := (Capture, Done) => {start: (*) => true, requestTerminate: (*) => 1}',
		'Note(GestureCaptureRegion(0, 0, 9, 9, "save", "C:\x.png"))',
		'for Id, Job in GestureScreenshotWorkerState.jobs',
		'	Note(Job["stage"])',
		"; doubles",
		"TimerSetCallback(*) => 0",
		"TimerArmOneShotMs(*) => 0",
		"LoggerError(*) => 0"
	]), "`r`n"), "`n", "`r")
	AssertEqual(4, Lines.Length, "the child notes four answers")
	AssertTrue(RegExMatch(Lines[1], "\\screenshot_.*_42_1\.png$") > 0, "the first file is number 1: " . Lines[1])
	AssertEqual("1", Lines[2], "the first cancellation opens generation 1")
	AssertEqual("1", Lines[3])
	AssertTrue(RegExMatch(Lines[4], "\\ergopti_screenshot_direct_42_1\.png$") > 0, "so is the first private stage: " . Lines[4])
}
Test("screenshots retries: a new driver numbers from one", _GShotR_FirstNumbers)
