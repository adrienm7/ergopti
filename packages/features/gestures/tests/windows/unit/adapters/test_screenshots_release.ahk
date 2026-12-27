; tests/unit/gestures/adapters/test_screenshots_release.ahk

; ==============================================================================
; MODULE: Screenshot Release and Refusal (Windows)
; DESCRIPTION:
; What a closing driver removes, what a failed or refused capture lets go of,
; and what it leaves to others.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_failures.ahk





; =================================
; =================================
; ======= 1/ Letting go ===========
; =================================
; =================================

; The driver closes after the pixels were written and before the report.
_GShot_ShutdownRemovesStage(World, Root) {
	Stage := Root . "\stage.png"
	GestureScreenshotWorkerState.spawn_fn := ObjBindMethod(World, "Spawn")
	Id := _GestureScreenshotCreateWorker("fixture", 7, Stage,
		() => FileOpen(Stage, "w").Write("pixels"), (*) => 0)
	World.Handles[1]["capture"].Call()
	AssertTrue(FileExist(Stage) != "", "the fixture stage is written")
	GestureScreenshotCancelWorker(Id, "shutdown")
	AssertFalse(FileExist(Stage) != "", "a closing driver leaves no private stage")
	AssertFalse(GestureScreenshotWorkerState.jobs.Has(Id))
}
Test("screenshots release: shutdown removes a written stage", _GShot_Real(_GShot_ShutdownRemovesStage))

_GShot_DiscardReleasesOwner(World) {
	World.CleanupResult := 0
	Released := []
	Id := _GShot_Worker(World, _GShotOwnerDone(Released))
	AssertTrue(_GestureScreenshotDiscardUnstartedWorker(Id))
	AssertTrue(_GShot_Has(Id), "the removal is still owed")
	AssertEqual(1, Released.Length, "a discarded owner is not kept by a pending removal")
	World.CleanupResult := 1
}
Test("screenshots release: a discarded owner is let go", _GShot_With.Bind(_GShot_DiscardReleasesOwner))

_GShot_DirectStoppedBeforeTold(World) {
	Kills := []
	AssertTrue(GestureCaptureRegion(1, 2, 30, 40, "save", "C:\gshot\a.png",
		(*) => Kills.Push(World.Handles[1]["kills"])))
	GestureScreenshotCancelAll("suspended")
	AssertEqual(1, Kills.Length)
	AssertEqual(1, Kills[1], "the owner hears of the end once its worker was told to stop")
}
Test("screenshots release: a direct worker is stopped before its owner is told",
	_GShot_With.Bind(_GShot_DirectStoppedBeforeTold))





; ====================================
; ====================================
; ======= 2/ Refusals ================
; ====================================
; ====================================

_GShot_RefusalWithoutOwner(World) {
	AssertFalse(GestureCaptureRegion(1, 2, 0, 40, "clipboard"))
	AssertEqual(0, World.Count("callback failed"), "no owner means no call")
}
Test("screenshots release: a refusal without owner calls nothing", _GShot_With.Bind(_GShot_RefusalWithoutOwner))

; A start that fails before expecting any clipboard change withdraws none.
_GShot_OtherExpectationKept(World) {
	Pending := CBClipboardOwner.pending
	CBClipboardOwner.pending := [Map("id", 1)]
	try {
		AssertFalse(_GShot_Region(World, 0, "C:\gshot\region.png", true,
			Map("save", (*) => "__CB_SAVE_ERROR__")))
		Kept := 0
		for Change in CBClipboardOwner.pending
			Kept += Change["id"] == 1 ? 1 : 0
		AssertEqual(1, Kept, "another producer's expected change stays")
	} finally CBClipboardOwner.pending := Pending
}
Test("screenshots release: a failed start withdraws no other expectation",
	_GShot_Clip(_GShot_OtherExpectationKept))





; =================================
; =================================
; ======= 3/ OS contracts =========
; =================================
; =================================

_GShot_RegionStageName(World) {
	global DriverPid
	State := _GShot_Saving(World)
	AssertEqual(A_Temp . "\ergopti_screenshot_region_" . DriverPid . "_" . State["epoch"] . ".png",
		World.Job()["stage"], "the process and the capture are told apart in the name")
}
Test("screenshots release: a region stage is named for its process and capture",
	_GShot_Clip(_GShot_RegionStageName))

; The test desktop's screen starts at 0,0, where a wrong index reads alike: the
; full screen on several monitors rests on the documented Win32 metric indices.
_GShot_ScreenMetrics(*) {
	AssertEqual(76, GESTURE_SM_XVIRTUALSCREEN, "SM_XVIRTUALSCREEN")
	AssertEqual(77, GESTURE_SM_YVIRTUALSCREEN, "SM_YVIRTUALSCREEN")
	AssertEqual(78, GESTURE_SM_CXVIRTUALSCREEN, "SM_CXVIRTUALSCREEN")
	AssertEqual(79, GESTURE_SM_CYVIRTUALSCREEN, "SM_CYVIRTUALSCREEN")
}
Test("screenshots release: the full screen reads the virtual screen metrics", _GShot_ScreenMetrics)

_GShot_StaleCaptureSaysWhy(World) {
	Id := _GShot_Worker(World)
	GestureScreenshotCancelWorker(Id, "canceled")
	try World.Handles[1]["capture"].Call()
	catch as Err {
		AssertContains(Err.Message, "no longer current")
		return
	}
	Assert(false, "a canceled worker must refuse to capture")
}
Test("screenshots release: a canceled worker says why it captures nothing",
	_GShot_With.Bind(_GShot_StaleCaptureSaysWhy))

_GShot_UnsavedIsLogged(World) {
	State := _GShot_Saving(World)
	State["save_timeout_ms"] := 0
	GestureRegionCapturePoll(State["epoch"])
	AssertEqual(1, World.Count("Region screenshot: clipboard image was not saved."))
}
Test("screenshots release: a selection that was not saved is logged", _GShot_Clip(_GShot_UnsavedIsLogged))

_GShot_ThirtySeconds(World) {
	AssertTrue(_GShot_Region(World))
	AssertEqual(30000, _GShot_Current()["selection_timeout_ms"],
		"the user has thirty seconds to make a selection")
}
Test("screenshots release: a selection is waited for thirty seconds", _GShot_Clip(_GShot_ThirtySeconds))
