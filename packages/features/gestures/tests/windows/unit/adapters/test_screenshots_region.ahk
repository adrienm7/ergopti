; tests/unit/gestures/adapters/test_screenshots_region.ahk

; ==============================================================================
; MODULE: Region Screenshot Behavior (Windows)
; DESCRIPTION:
; The interactive region capture from the request to its end: what opens the
; system selection tool, when the capture gives up, what is saved, and that the
; user's clipboard comes back. The real clipboard is used; only the keystroke
; that opens the selection tool is replaced.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_files.ahk

global _GSHOT_USER_TEXT := "gshot user text"

_GShot_Region(World, Send := 0, Path := "C:\gshot\region.png", Callback := true, Extra := 0) {
	Ports := Map("send", IsObject(Send) ? Send : (*) => 0)
	if IsObject(Extra)
		for Name, Port in Extra
			Ports[Name] := Port
	return GestureScreenshotRegion("save", Callback ? ObjBindMethod(World, "Record") : 0, Path, 0, Ports)
}

_GShot_Current() {
	global _GestureRegionCapture
	return _GestureRegionCapture is Map ? _GestureRegionCapture : 0
}

; What the selection tool does: it leaves an image on the clipboard.
_GShot_Select(W := 60, H := 40, *) {
	global GESTURE_SCREENSHOT_BMP_ENCODER
	Bmp := A_Temp . "\gshot_selection_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . ".bmp"
	_GestureScreenshotCaptureScreen(0, 0, W, H, GESTURE_SCREENSHOT_BMP_ENCODER, Bmp, 0)
	try AssertTrue(CB_WriteBitmapFile(Bmp) ? true : false, "the fixture image must reach the clipboard")
	finally FileDelete(Bmp)
}

; The clipboard holds the user's text again and nothing still owns it.
_GShot_ClipboardBack() {
	global _GSHOT_USER_TEXT
	_GShot_WaitFor(() => A_Clipboard == _GSHOT_USER_TEXT)
	AssertEqual(0, CBClipboardOwner.active.Count, "no clipboard transaction stays open")
}

_GShot_WithUserText(Body, World) {
	global _GSHOT_USER_TEXT
	A_Clipboard := _GSHOT_USER_TEXT
	Body.Call(World)
}

_GShot_Clip(Body) => _GShot_With.Bind(_GShot_WithUserText.Bind(Body))





; ==================================
; ==================================
; ======= 1/ Requests ==============
; ==================================
; ==================================

_GShot_RegionSuspended(World) {
	Sent := []
	Suspend(true)
	AssertFalse(_GShot_Region(World, (*) => Sent.Push(1)))
	_GShot_ExpectResult(World, false, "suspended")
	AssertFalse(GestureScreenshotRegion("save"), "no callback is fine")
	AssertEqual(0, Sent.Length)
}
Test("screenshots region: a suspended driver opens nothing", _GShot_Clip(_GShot_RegionSuspended))

_GShot_RegionClipboard(World) {
	Sent := []
	AssertTrue(_GShot_Capture(World))
	AssertTrue(GestureScreenshotRegion("clipboard", 0, "", 0, Map("send", (*) => Sent.Push(1))))
	AssertEqual(1, Sent.Length, "the selection tool is opened once")
	_GShot_ExpectResult(World, false, "superseded")
	AssertFalse(IsObject(_GShot_Current()), "nothing waits for the clipboard mode")
	AssertEqual(_GSHOT_USER_TEXT, A_Clipboard, "and the clipboard is left to the tool")
	AssertEqual(1, World.Count("Snip & Sketch invoked (clipboard mode)."))
}
Test("screenshots region: clipboard mode only opens the tool", _GShot_Clip(_GShot_RegionClipboard))

; A newer request arrives while this one is being logged.
_GShot_RegionSuperseded(Needle, World) {
	Sent := []
	Fired := false
	LoggerSetTestSink((Line) => (
		World.Log(Line),
		!Fired && InStr(Line, Needle) ? (Fired := true, GestureScreenshotCancelAll("newer")) : 0))
	AssertFalse(GestureScreenshotRegion(InStr(Needle, "clipboard") ? "clipboard" : "save",
		ObjBindMethod(World, "Record"), "C:\gshot\region.png", 0, Map("send", (*) => Sent.Push(1))))
	AssertEqual(0, Sent.Length, "a superseded request opens nothing")
	AssertFalse(IsObject(_GShot_Current()))
	_GShot_ClipboardBack()
}
for _GShot_Needle in ["to clipboard", "to disk"]
	Test("screenshots region: superseded while logging " . _GShot_Needle,
		_GShot_Clip(_GShot_RegionSuperseded.Bind(_GShot_Needle)))

_GShot_RegionBadMode(World) {
	Sent := []
	AssertFalse(GestureScreenshotRegion("print", 0, "", 0, Map("send", (*) => Sent.Push(1))))
	AssertEqual(0, Sent.Length)
	AssertEqual(1, World.Count("Region screenshot rejected invalid mode 'print'."))
}
Test("screenshots region: an unknown mode is refused", _GShot_Clip(_GShot_RegionBadMode))





; ==================================
; ==================================
; ======= 2/ Startup ===============
; ==================================
; ==================================

_GShot_RegionStarts(World) {
	global GESTURE_REGION_CAPTURE_TIMEOUT_MS, GESTURE_REGION_CAPTURE_SAVE_TIMEOUT_MS
	Seen := []
	AssertTrue(_GShot_Region(World, (*) => Seen.Push(A_Clipboard)))
	AssertEqual(1, Seen.Length)
	AssertEqual("", Seen[1], "the clipboard is empty when the tool opens")
	State := _GShot_Current()
	AssertEqual("C:\gshot\region.png", State["path"])
	AssertEqual(GESTURE_REGION_CAPTURE_TIMEOUT_MS, State["selection_timeout_ms"])
	AssertEqual(GESTURE_REGION_CAPTURE_SAVE_TIMEOUT_MS, State["save_timeout_ms"])
	AssertEqual(CB_GetSequenceNumber(), State["clipboard_sequence"])
	AssertFalse(State["save_started"])
	AssertEqual(0, World.Results.Length)
	AssertTrue(GestureRegionCaptureFinish(State["epoch"], "given up"))
	_GShot_ExpectResult(World, false, "given up")
	_GShot_ClipboardBack()
}
Test("screenshots region: the tool opens on an emptied clipboard", _GShot_Clip(_GShot_RegionStarts))

_GShot_RegionDefaultPath(World, Root) {
	AssertTrue(_GShot_Region(World, 0, ""))
	Path := _GShot_Current()["path"]
	AssertEqual(1, InStr(Path, Root . "\Pictures\screenshots\screenshot_"))
}
Test("screenshots region: without a destination it takes a free name",
	_GShot_Clip(_GShot_InProfile.Bind(_GShot_RegionDefaultPath)))

_GShot_RegionStartFails(Spec, World) {
	Sent := []
	Held := Spec == "busy" ? CB_TryBeginOwnedTransaction("gshot_fixture") : 0
	Ports := Map()
	if Spec == "unreadable"
		Ports["save"] := (*) => "__CB_SAVE_ERROR__"
	else if Spec == "clear"
		Ports["clear"] := (*) => false
	try AssertFalse(_GShot_Region(World, Spec == "send" ? _GShot_Throwing : (*) => Sent.Push(1),
		"C:\gshot\region.png", true, Ports))
	finally CB_EndOwnedTransaction(Held)
	_GShot_ExpectResult(World, false, "start failure")
	AssertEqual(0, Sent.Length)
	AssertFalse(IsObject(_GShot_Current()))
	Reason := Map("busy", "clipboard transaction busy", "unreadable", "clipboard snapshot failed",
		"clear", "clipboard clear failed", "send", "callback fault")[Spec]
	AssertEqual(1, World.Count("Region screenshot could not start: " . Reason . "."))
	_GShot_ClipboardBack()
}
for _GShot_Broken in ["busy", "unreadable", "clear", "send"]
	Test("screenshots region: startup failure, " . _GShot_Broken,
		_GShot_Clip(_GShot_RegionStartFails.Bind(_GShot_Broken)))

_GShot_RegionEndsInSend(Spec, World) {
	Send := Spec == "suspended" ? (*) => Suspend(true) : (*) => GestureScreenshotCancelAll("newer")
	AssertFalse(_GShot_Region(World, Send))
	_GShot_ExpectResult(World, false, Spec)
	AssertFalse(IsObject(_GShot_Current()))
	_GShot_ClipboardBack()
}
for _GShot_Ending in ["suspended", "newer"]
	Test("screenshots region: ended while the tool opens, " . _GShot_Ending,
		_GShot_Clip(_GShot_RegionEndsInSend.Bind(_GShot_Ending)))

_GShot_RegionFinish(World) {
	AssertFalse(GestureRegionCaptureFinish(1, "saved"), "nothing to finish")
	AssertTrue(_GShot_Region(World))
	State := _GShot_Current()
	AssertFalse(GestureRegionCaptureFinish(State["epoch"] + 1, "saved"), "nor another generation")
	AssertTrue(GestureRegionCaptureFinish(State["epoch"], "saved"))
	AssertFalse(GestureRegionCaptureFinish(State["epoch"], "saved"))
	_GShot_ExpectResult(World, true, "saved")
	_GShot_ClipboardBack()
	AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", false))
	AssertTrue(GestureRegionCaptureFinish(_GShot_Current()["epoch"], "given up"), "no owner is fine")
	World.Results := []
	AssertTrue(GestureScreenshotRegion("save", _GShot_Throwing, "C:\gshot\region.png", 0, Map("send", (*) => 0)))
	GestureScreenshotCancelAll()
	AssertEqual(1, World.Count("Region screenshot completion callback failed: callback fault."))
	_GShot_ClipboardBack()
}
Test("screenshots region: a capture ends exactly once", _GShot_Clip(_GShot_RegionFinish))

_GShot_RegionSequence(Value, World) {
	if Value == 0 || Value == 0xFFFFFFFF {
		AssertTrue(HasMethod(_GestureScreenshotRegionCapture("C:\gshot\s.png", Value), "Call"))
		return
	}
	AssertThrows(() => _GestureScreenshotRegionCapture("C:\gshot\s.png", Value))
}
for _GShot_Number in [-1, 0, 0xFFFFFFFF, 0x100000000, "7", 1.5]
	Test("screenshots region: clipboard sequence " . _GShot_Number,
		_GShot_With.Bind(_GShot_RegionSequence.Bind(_GShot_Number)))





; ==================================
; ==================================
; ======= 3/ Waiting ===============
; ==================================
; ==================================

_GShot_RegionPoll(Spec, World) {
	AssertTrue(_GShot_Region(World))
	State := _GShot_Current()
	Epoch := State["epoch"]
	if Spec == "suspended"
		Suspend(true)
	else if Spec == "selection timeout"
		State["selection_timeout_ms"] := 0
	GestureRegionCapturePoll(Epoch + 1)
	GestureRegionCapturePoll(Epoch)
	if Spec == "no image yet" {
		AssertEqual(0, World.Results.Length)
		AssertEqual(0, World.Handles.Length, "no worker before there is an image")
		return
	}
	_GShot_ExpectResult(World, false, Spec)
	_GShot_ClipboardBack()
}
for _GShot_Phase in ["no image yet", "suspended", "selection timeout"]
	Test("screenshots region: waiting for a selection, " . _GShot_Phase,
		_GShot_Clip(_GShot_RegionPoll.Bind(_GShot_Phase)))

; The poll repeats on its own until the selection is given up.
_GShot_RegionAbandoned(World) {
	AssertTrue(_GShot_Region(World))
	_GShot_Current()["selection_timeout_ms"] := 250
	Critical("Off")
	_GShot_WaitFor(() => World.Results.Length > 0)
	_GShot_ExpectResult(World, false, "selection timeout")
	AssertEqual(1, World.Count("Region screenshot: no image captured (timeout or cancel)."))
	_GShot_ClipboardBack()
}
Test("screenshots region: an abandoned selection ends by itself", _GShot_Clip(_GShot_RegionAbandoned))

_GShot_RegionImage(Spec, World) {
	AssertTrue(_GShot_Region(World))
	State := _GShot_Current()
	Epoch := State["epoch"]
	_GShot_Select()
	if Spec == "refused"
		World.StartResult := false
	GestureRegionCapturePoll(Epoch)
	if Spec == "refused" {
		_GShot_ExpectResult(World, false, "save launch failure")
		AssertEqual(1, World.Count("Region screenshot save worker could not start."))
		AssertEqual(0, GestureScreenshotWorkerState.jobs.Count)
		_GShot_ClipboardBack()
		return
	}
	AssertTrue(State["save_started"])
	AssertEqual(CB_GetSequenceNumber(), State["clipboard_sequence"], "the selected image is the one saved")
	AssertEqual(1, World.Handles.Length)
	AssertEqual(1, World.Handles[1]["starts"])
	GestureRegionCapturePoll(Epoch)
	AssertEqual(1, World.Handles.Length, "one save worker only")
	AssertEqual(0, World.Results.Length)
	if Spec == "slow"
		State["save_timeout_ms"] := 0
	else
		GestureScreenshotWorkerState.jobs.Clear()
	GestureRegionCapturePoll(Epoch)
	_GShot_ExpectResult(World, false, Spec == "slow" ? "save timeout" : "save worker ownership disappeared")
	_GShot_ClipboardBack()
}
for _GShot_Image in ["refused", "slow", "lost"]
	Test("screenshots region: a selected image, worker " . _GShot_Image,
		_GShot_Clip(_GShot_RegionImage.Bind(_GShot_Image)))

_GShot_RegionWorkerRefused(Spec, World) {
	AssertTrue(_GShot_Region(World))
	Epoch := _GShot_Current()["epoch"]
	AssertFalse(GestureRegionCaptureStartSaveWorker(Epoch + 1))
	_GShot_Current()["clipboard_sequence"] := 5
	if Spec == "no handle"
		GestureScreenshotWorkerState.spawn_fn := (*) => 0
	else
		World.OnSpawn := () => Suspend(true)
	AssertFalse(GestureRegionCaptureStartSaveWorker(Epoch))
	AssertEqual(0, GestureScreenshotWorkerState.jobs.Count)
	if Spec == "suspended" {
		_GShot_ExpectResult(World, false, "suspended")
		AssertEqual(0, World.Handles[1]["starts"])
	}
}
for _GShot_Why in ["no handle", "suspended"]
	Test("screenshots region: no save worker, " . _GShot_Why,
		_GShot_Clip(_GShot_RegionWorkerRefused.Bind(_GShot_Why)))
