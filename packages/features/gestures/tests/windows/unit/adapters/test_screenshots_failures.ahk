; tests/unit/gestures/adapters/test_screenshots_failures.ahk

; ==============================================================================
; MODULE: Screenshot Failure Paths (Windows)
; DESCRIPTION:
; What the user keeps when something goes missing: their newer copy, a save that
; never answers, a capture with no active window, and the reasons reported.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_admission.ahk





; =====================================
; =====================================
; ======= 1/ Waiting and ending =======
; =====================================
; =====================================

; Without proof of which clipboard content is its own, the capture yields to what
; is there: it may be a newer copy of the user.
_GShot_NewerCopyKept(World) {
	AssertTrue(_GShot_Region(World))
	State := _GShot_Current()
	State["clipboard_sequence"] := 0
	A_Clipboard := "copied meanwhile"
	AssertTrue(GestureRegionCaptureFinish(State["epoch"], "given up"))
	_GShot_WaitFor(() => CBClipboardOwner.active.Count == 0)
	AssertEqual("copied meanwhile", A_Clipboard, "a newer copy is never overwritten")
}
Test("screenshots failures: a newer copy survives the end of a capture", _GShot_Clip(_GShot_NewerCopyKept))

_GShot_HungSave(World) {
	Critical("Off")
	AssertTrue(_GShot_Region(World, (*) => _GShot_Select()))
	State := _GShot_Current()
	_GShot_WaitFor(() => State["save_started"])
	_GShot_LetPollsRun()
	State["save_timeout_ms"] := 0
	_GShot_WaitFor(() => World.Results.Length > 0)
	_GShot_ExpectResult(World, false, "save timeout")
	_GShot_ClipboardBack()
}
Test("screenshots failures: a save that never answers is given up", _GShot_Clip(_GShot_HungSave))

_GShot_PollKeepsThreadState(World) {
	Critical("Off")
	AssertTrue(_GShot_Region(World))
	Epoch := _GShot_Current()["epoch"]
	_GShot_Select()
	Critical("Off")
	GestureRegionCapturePoll(Epoch)
	After := A_IsCritical
	AssertTrue(_GShot_Current()["save_started"])
	AssertEqual(0, After, "the poll leaves its thread interruptible")
}
Test("screenshots failures: a poll restores the thread state", _GShot_Clip(_GShot_PollKeepsThreadState))

_GShot_StageInTemp(World) {
	State := _GShot_Saving(World)
	AssertEqual(1, InStr(World.Job()["stage"], A_Temp . "\ergopti_screenshot_region_"),
		"a selection is staged under its own name in the temporary folder")
}
Test("screenshots failures: a selection is staged privately", _GShot_Clip(_GShot_StageInTemp))

_GShot_DeliveringIsNotOwed(World, Id, Job) {
	Other := GestureScreenshotWorkerState.jobs[_GShot_Worker(World)]
	Other["quiescent"] := true, Other["delivery_active"] := true
	_GestureScreenshotScheduleCleanup()
}
Test("screenshots failures: a delivery under way arms no retry",
	_GShot_With.Bind(_GShot_NoStrayRetry.Bind(_GShot_DeliveringIsNotOwed)))





; ===============================
; ===============================
; ======= 2/ Refusals ===========
; ===============================
; ===============================

; The first value of the clipboard counter is a change like any other.
_GShot_FirstCopy(World) {
	World.Sequence := 0
	AssertTrue(_GShot_Capture(World, "clipboard"))
	World.Deliver()
	_GShot_ExpectResult(World, true, "")
}
Test("screenshots failures: a first clipboard change counts", _GShot_With.Bind(_GShot_FirstCopy))

_GShot_EdgeMessage(World) {
	try GestureCaptureRegion(1, 2, 30, 40, "save", "C:\gshot\a.png", "", -1)
	catch ValueError as Err {
		AssertContains(Err.Message, "longest edge")
		return
	}
	Assert(false, "a negative edge must be refused")
}
Test("screenshots failures: a refused edge says why", _GShot_With.Bind(_GShot_EdgeMessage))

; A foreground window that is not visible leaves no window to capture.
_GShot_NoActiveWindow(World) {
	Critical("Off")
	Window := Gui(, "gshot hidden")
	try {
		Window.Show("w100 h100")
		WinActivate(Window.Hwnd)
		AssertTrue(WinWaitActive(Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0)
		WinSetStyle("-0x10000000", Window.Hwnd)
		AssertEqual(0, WMGetFocused()["hwnd"], "the fixture leaves no active window")
		GestureScreenshotWindow("save")
		AssertEqual(1, World.Count("screenshot_window: no active window."))
		AssertEqual(0, World.Handles.Length, "nothing is captured")
	} finally Window.Destroy()
}
Test("screenshots failures: no active window captures nothing", _GShot_With.Bind(_GShot_NoActiveWindow))
