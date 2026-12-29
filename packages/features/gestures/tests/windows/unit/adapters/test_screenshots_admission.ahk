; tests/unit/gestures/adapters/test_screenshots_admission.ahk

; ==============================================================================
; MODULE: Screenshot Admission and Ownership Answers (Windows)
; DESCRIPTION:
; Who may still publish, restore or report once a capture was refused,
; superseded or ended, and what the selection wait accepts as an image.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_polls.ahk





; ====================================
; ====================================
; ======= 1/ Foreign workers =========
; ====================================
; ====================================

_GShot_ForeignDirect(World) {
	global _GestureDirectCaptures
	AssertTrue(_GShot_Capture(World))
	for Epoch, State in _GestureDirectCaptures {
		Number := Epoch
	}
	Job := World.Job()
	World.Files[Job["stage"]] := true
	GestureDirectCaptureWorkerDone(Number, Job["id"] + 1, Job, 0, "", "")
	Job["cancel_requested"] := true
	GestureDirectCaptureWorkerDone(Number, Job["id"], Job, 0, "", "")
	GestureDirectCaptureWorkerDone(Number + 1000, Job["id"], Job, 0, "", "")
	AssertEqual(0, World.Published.Length, "a foreign or canceled worker publishes nothing")
	AssertEqual(0, World.Results.Length)
}
Test("screenshots admission: a foreign direct completion is ignored", _GShot_With.Bind(_GShot_ForeignDirect))

_GShot_ForeignRegion(World) {
	State := _GShot_Saving(World)
	Job := World.Job()
	World.Files[Job["stage"]] := true
	GestureRegionSaveWorkerDone(State["epoch"], Job["id"] + 1, Job, 0, "", "")
	AssertEqual(0, World.Published.Length, "another worker's completion publishes nothing")
	AssertEqual(0, World.Results.Length)
}
Test("screenshots admission: a foreign region completion is ignored", _GShot_Clip(_GShot_ForeignRegion))





; ===============================================
; ===============================================
; ======= 2/ Refused and superseded ============
; ===============================================
; ===============================================

; A capture refused for want of a worker reports once and keeps nothing to cancel.
_GShot_RefusedOnce(World) {
	GestureScreenshotWorkerState.spawn_fn := (*) => 0
	AssertFalse(_GShot_Capture(World))
	GestureScreenshotCancelAll()
	AssertEqual(1, World.Results.Length, "a refused capture is reported once")
}
Test("screenshots admission: a refused capture is reported once", _GShot_With.Bind(_GShot_RefusedOnce))

_GShot_StoppedBeforeTold(World) {
	Kills := []
	AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", false))
	_GestureRegionCapture["callback"] := (*) => Kills.Push(World.Handles[1]["kills"])
	State := _GShot_Current()
	State["clipboard_sequence"] := CB_GetSequenceNumber()
	AssertTrue(GestureRegionCaptureStartSaveWorker(State["epoch"]))
	GestureScreenshotCancelAll("suspended")
	AssertEqual(1, Kills.Length)
	AssertEqual(1, Kills[1], "the owner hears of the end once its worker was told to stop")
}
Test("screenshots admission: the worker is stopped before its owner is told",
	_GShot_Clip(_GShot_StoppedBeforeTold))

; The owner of the capture being replaced starts over before the new one opens.
_GShot_ReplacedOwnerStartsOver(World) {
	Sent := []
	AssertTrue(_GShot_Region(World, 0, "C:\gshot\region.png", false))
	_GestureRegionCapture["callback"] := (*) => GestureScreenshotCancelAll("newer")
	AssertFalse(GestureScreenshotRegion("clipboard", 0, "", 0, Map("send", (*) => Sent.Push(1))))
	AssertEqual(0, Sent.Length)
	AssertEqual(0, World.Count("Region screenshot to clipboard"), "a replaced request announces nothing")
	_GShot_ClipboardBack()
}
Test("screenshots admission: a request replaced at once stays silent",
	_GShot_Clip(_GShot_ReplacedOwnerStartsOver))

; A newer region capture takes the clipboard while this one is being logged.
_GShot_NewerTakesClipboard(World) {
	Fired := false
	Newer := () => _GShot_Region(World, 0, "C:\gshot\newer.png", false)
	LoggerSetTestSink((Line) => (
		World.Log(Line),
		!Fired && InStr(Line, "to disk") ? (Fired := true, Newer.Call()) : 0))
	AssertFalse(_GShot_Region(World))
	AssertEqual("C:\gshot\newer.png", _GShot_Current()["path"])
	AssertEqual(0, World.Count("could not start"), "a replaced request is no failure")
}
Test("screenshots admission: a replaced request reports no failure", _GShot_Clip(_GShot_NewerTakesClipboard))

; Replaced before it took the clipboard: another holder keeps its transaction.
_GShot_OthersTransactionKept(World) {
	Fired := false
	LoggerSetTestSink((Line) => (
		World.Log(Line),
		!Fired && InStr(Line, "to disk") ? (Fired := true, GestureScreenshotCancelAll("newer")) : 0))
	Held := CBClipboardOwner.active.Has(1) ? CBClipboardOwner.active[1] : 0
	CBClipboardOwner.active[1] := Map("source", "gshot_other")
	try {
		AssertFalse(_GShot_Region(World))
		AssertTrue(CBClipboardOwner.active.Has(1), "nobody else's clipboard transaction is released")
	} finally {
		if Held
			CBClipboardOwner.active[1] := Held
		else if CBClipboardOwner.active.Has(1)
			CBClipboardOwner.active.Delete(1)
	}
}
Test("screenshots admission: a replaced request releases no other transaction",
	_GShot_Clip(_GShot_OthersTransactionKept))





; ======================================
; ======================================
; ======= 3/ Selection and size ========
; ======================================
; ======================================

_GShot_TextIsNoSelection(World) {
	Critical("Off")
	AssertTrue(_GShot_Region(World, (*) => A_Clipboard := "copied while selecting"))
	_GShot_LetPollsRun()
	AssertFalse(_GShot_Current()["save_started"], "copied text is not the selected image")
	AssertEqual(0, World.Handles.Length)
}
Test("screenshots admission: copied text does not end the selection", _GShot_Clip(_GShot_TextIsNoSelection))

; A poll that waited for the clipboard would cost a second each time.
_GShot_PollDoesNotWait(World) {
	AssertTrue(_GShot_Region(World))
	Epoch := _GShot_Current()["epoch"]
	Polls := 10
	Started := A_TickCount
	Loop Polls
		GestureRegionCapturePoll(Epoch)
	AssertTrue(TickElapsed(Started) < Polls * 500, "a poll never waits for the selection")
}
Test("screenshots admission: polling never holds the thread", _GShot_Clip(_GShot_PollDoesNotWait))

_GShot_LongestEdge(World, Root) {
	Path := Root . "\small.png"
	A_Clipboard := "gshot user text"
	AssertTrue(GestureScreenshotRegion("save", ObjBindMethod(World, "Record"), Path, 20,
		Map("send", (*) => _GShot_Select(60, 40))))
	_GShot_WaitFor(() => World.Results.Length > 0)
	_GShot_ExpectResult(World, true, "saved")
	Size := _GShot_PngSize(Path)
	AssertEqual(20, Size[1], "a selection is shrunk to its longest edge")
	_GShot_ClipboardBack()
}
Test("screenshots admission: a region is shrunk to its longest edge", _GShot_Real(_GShot_LongestEdge))

; A keyboard hook that notes each key in Keys and lets none reach Windows.
_GShot_SwallowingHook(Keys) {
	Hook := InputHook("L0")
	Hook.KeyOpt("{All}", "NS")
	Hook.OnKeyDown := (H, Vk, Sc) => Keys[GetKeyName(Format("vk{:x}sc{:x}", Vk, Sc))] := true
	Hook.Start()
	return Hook
}

; That a « g » reaches a window, as any program's would. Windows can believe the Windows
; key held when no key state says so: a hook that swallowed it leaves Windows' own count of
; the modifiers wrong, and « g » is then Win+G, which no window receives.
_GShot_LetterReachesAWindow() {
	Window := Gui("+AlwaysOnTop", "Ergopti private letter probe")
	Field := Window.AddEdit("w120")
	try {
		Window.Show()
		WinActivate("ahk_id " . Window.Hwnd)
		_GShot_WaitFor(() => WinActive("ahk_id " . Window.Hwnd))
		Field.Focus()
		; Any modifier makes Windows count again which ones it believes held.
		SendEvent("{LShift down}{LShift up}g")
		Started := A_TickCount
		while Field.Value == "" && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		return Field.Value
	} finally Window.Destroy()
}

; The default keystroke of a saved region, read back through a keyboard hook. The
; keys must stop there: the real selection tool keeps the foreground until someone
; closes it, and every later test that needs a window would fail. A hook started
; earlier sees only what the newer one lets through, as Windows would.
_GShot_SaveKeystroke(World) {
	Keys := Map(), Leaked := Map()
	Behind := _GShot_SwallowingHook(Leaked)
	Hook := _GShot_SwallowingHook(Keys)
	Critical("Off")
	try {
		AssertTrue(GestureScreenshotRegion("save", ObjBindMethod(World, "Record"), "C:\gshot\region.png"))
		_GShot_WaitFor(() => Keys.Has("s"))
		_GShot_LetPollsRun()
	} finally {
		Hook.Stop()
		Behind.Stop()
		; Windows still counts the swallowed Windows key as held, for every program: the
		; next « g » of any test was Win+G, and no window received it (2026-12-28).
		SendEvent("{LWin down}{" . A_MenuMaskKey . "}{LWin up}")
	}
	AssertEqual("g", _GShot_LetterReachesAWindow(), "the Windows key is given back")
	AssertTrue(Keys.Has("LWin"), "the Windows key")
	AssertTrue(Keys.Has("LShift"), "with Shift")
	AssertEqual(0, Leaked.Count, "no key opens the real tool")
}
Test("screenshots admission: a saved region opens the tool with Win+Shift+S", _GShot_Clip(_GShot_SaveKeystroke))
