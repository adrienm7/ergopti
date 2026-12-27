; tests/unit/gestures/adapters/test_screenshots_files.ahk

; ==============================================================================
; MODULE: Screenshot Files and Real Captures (Windows)
; DESCRIPTION:
; Runs the screenshot owner against the real screen, disk and clipboard of the
; test desktop: where a saved capture lands, what its image measures, what the
; clipboard holds, and which files a rollback or a cleanup may delete.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_direct.ahk

; A private profile folder, so nothing is written under the real Pictures.
_GShot_InProfile(Body, World) {
	static Nonce := 0
	Previous := EnvGet("USERPROFILE")
	Root := A_Temp . "\gshot_profile_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . "_" . ++Nonce
	DirCreate(Root . "\Pictures")
	EnvSet("USERPROFILE", Root)
	try Body.Call(World, Root)
	finally {
		EnvSet("USERPROFILE", Previous)
		try DirDelete(Root, true)
	}
}

_GShot_Real(Body) => _GShot_With.Bind(_GShot_InProfile.Bind(Body), true)

_GShot_PngSize(Path) {
	File := FileOpen(Path, "r")
	try {
		File.Pos := 16
		Bytes := Buffer(8)
		File.RawRead(Bytes, 8)
	} finally File.Close()
	Swap := (Offset) => (NumGet(Bytes, Offset, "UChar") << 24) | (NumGet(Bytes, Offset + 1, "UChar") << 16)
		| (NumGet(Bytes, Offset + 2, "UChar") << 8) | NumGet(Bytes, Offset + 3, "UChar")
	return [Swap(0), Swap(4)]
}

_GShot_ClipboardImageSize() {
	AssertTrue(DllCall("OpenClipboard", "Ptr", A_ScriptHwnd), "the clipboard must open")
	try {
		Handle := DllCall("GetClipboardData", "UInt", 8, "Ptr")
		AssertTrue(Handle != 0, "the clipboard must hold an image")
		Data := DllCall("GlobalLock", "Ptr", Handle, "Ptr")
		try return [NumGet(Data, 4, "Int"), Abs(NumGet(Data, 8, "Int"))]
		finally DllCall("GlobalUnlock", "Ptr", Handle)
	} finally DllCall("CloseClipboard")
}

_GShot_StagesLeft() {
	Count := 0
	Loop Files, A_Temp . "\ergopti_screenshot_direct_" . DllCall("GetCurrentProcessId") . "_*"
		Count += 1
	return Count
}





; ====================================
; ====================================
; ======= 1/ Folder and names ========
; ====================================
; ====================================

_GShot_Naming(World, Root) {
	global DriverPid
	Folder := Root . "\Pictures\screenshots"
	AssertEqual(Folder, GestureScreenshotsDir())
	AssertTrue(DirExist(Folder) != "", "the folder is created on first use")
	AssertEqual(Folder, GestureScreenshotsDir())
	Previous := A_IsCritical
	First := GestureScreenshotPath()
	Second := GestureScreenshotPath()
	AssertEqual(Previous, A_IsCritical)
	Pattern := "\\screenshot_\d{4}_\d\d_\d\d_\d\dh_\d\dmin_\d\ds_" . DriverPid . "_(\d+)\.png$"
	AssertEqual(1, InStr(First, Folder . "\screenshot_"))
	AssertTrue(RegExMatch(First, Pattern, &One) > 0, First)
	AssertTrue(RegExMatch(Second, Pattern, &Two) > 0, Second)
	AssertEqual(One[1] + 1, Integer(Two[1]), "two captures in one second differ")
	AssertEqual(A_YYYY, SubStr(StrSplit(First, "\screenshot_")[2], 1, 4))
}
Test("screenshots files: the folder and the free names", _GShot_Real(_GShot_Naming))





; =====================================
; =====================================
; ======= 2/ Real captures ============
; =====================================
; =====================================

_GShot_SavedFull(World, Root) {
	Before := _GShot_StagesLeft()
	GestureScreenshotFullscreen("save")
	_GShot_WaitFor(() => World.Notes.Length > 0)
	Path := World.Notes[1]["title"]
	AssertEqual(1, InStr(Path, Root . "\Pictures\screenshots\screenshot_"))
	Size := _GShot_PngSize(Path)
	AssertEqual(SysGet(78), Size[1], "the whole virtual screen is captured")
	AssertEqual(SysGet(79), Size[2])
	AssertEqual(t("notify.screenshot_saved"), World.Notes[1]["message"])
	AssertEqual(1, World.Count("Capturing fullscreen to '" . Path . "'"))
	AssertEqual(1, World.Count("Fullscreen screenshot saved: '" . Path . "'."))
	_GShot_WaitFor(() => GestureScreenshotWorkerState.jobs.Count == 0)
	AssertEqual(Before, _GShot_StagesLeft(), "no private stage is left behind")
}
Test("screenshots files: the full screen is saved and announced", _GShot_Real(_GShot_SavedFull))

_GShot_CopiedFull(World, Root) {
	A_Clipboard := "gshot user text"
	GestureScreenshotFullscreen("clipboard")
	_GShot_WaitFor(() => World.Notes.Length > 0)
	AssertEqual(t("notify.screenshot_copied"), World.Notes[1]["message"])
	Size := _GShot_ClipboardImageSize()
	AssertEqual(SysGet(78), Size[1])
	AssertEqual(SysGet(79), Size[2])
	AssertEqual(1, World.Count("Capturing fullscreen to clipboard"))
	AssertEqual(1, World.Count("Fullscreen screenshot copied to clipboard."))
	AssertFalse(DirExist(Root . "\Pictures\screenshots") != "", "a clipboard capture writes no file")
	AssertEqual(0, CBClipboardOwner.active.Count)
}
Test("screenshots files: the full screen is copied", _GShot_Real(_GShot_CopiedFull))

; The color of one pixel of a saved image, as 0xBBGGRR.
_GShot_PngPixel(Path, X, Y) {
	Bitmap := LoadPicture(Path)
	Screen := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
	try {
		Previous := DllCall("SelectObject", "Ptr", Screen, "Ptr", Bitmap, "Ptr")
		try return DllCall("GetPixel", "Ptr", Screen, "Int", X, "Int", Y, "UInt")
		finally DllCall("SelectObject", "Ptr", Screen, "Ptr", Previous)
	} finally {
		DllCall("DeleteDC", "Ptr", Screen)
		DllCall("DeleteObject", "Ptr", Bitmap)
	}
}

; One monitor at the origin reports the same number for the left and the top of
; the virtual screen, so the system is made to report a rectangle of its own:
; the one a red window covers.
_GShot_ReportedRectangle(World, Root) {
	Red := 0x0000FF
	Window := Gui("-Caption +AlwaysOnTop -DPIScale", "gshot rectangle")
	try {
		Window.BackColor := "FF0000"
		Window.Show("x40 y50 w321 h213")
		_GShot_WaitFor(() => _GShot_ScreenShows(360, 262, Red))
		Reported := Map(76, 40, 77, 50, 78, 321, 79, 213)
		SysGet.DefineProp("Call", {Call: (Self, Metric) => Reported[Metric]})
		try GestureScreenshotFullscreen("save")
		finally SysGet.DeleteProp("Call")
		_GShot_WaitFor(() => World.Notes.Length > 0)
		Path := World.Notes[1]["title"]
		Size := _GShot_PngSize(Path)
		AssertEqual(321, Size[1])
		AssertEqual(213, Size[2])
		AssertEqual(Red, _GShot_PngPixel(Path, 0, 0), "the image starts at the reported left and top")
		AssertEqual(Red, _GShot_PngPixel(Path, 320, 212), "and ends at the reported far corner")
		_GShot_WaitFor(() => GestureScreenshotWorkerState.jobs.Count == 0)
	} finally Window.Destroy()
}
Test("screenshots files: the full screen is the rectangle the system reports",
	_GShot_Real(_GShot_ReportedRectangle))

_GShot_ScreenShows(X, Y, Color) {
	Screen := DllCall("GetDC", "Ptr", 0, "Ptr")
	try return DllCall("GetPixel", "Ptr", Screen, "Int", X, "Int", Y, "UInt") = Color
	finally DllCall("ReleaseDC", "Ptr", 0, "Ptr", Screen)
}

_GShot_ActiveWindow(Mode, World, Root) {
	Window := Gui("+AlwaysOnTop -DPIScale", "gshot fixture")
	try {
		Window.Show("x40 y50 w321 h213")
		WinActivate(Window.Hwnd)
		AssertTrue(WinWaitActive(Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0, "the fixture window must be active")
		WinGetPos(, , &W, &H, Window.Hwnd)
		GestureScreenshotWindow(Mode)
		_GShot_WaitFor(() => World.Notes.Length > 0)
		Size := Mode == "save" ? _GShot_PngSize(World.Notes[1]["title"]) : _GShot_ClipboardImageSize()
		AssertEqual(W, Size[1], "the active window alone is captured")
		AssertEqual(H, Size[2])
		AssertEqual(1, World.Count("Capturing window to "))
		AssertEqual(1, World.Count(Mode == "save" ? "Window screenshot saved: '" : "Window screenshot copied to clipboard."))
		if Mode == "save"
			AssertEqual(1, InStr(World.Notes[1]["title"], Root . "\Pictures\screenshots\screenshot_"))
		else
			AssertFalse(DirExist(Root . "\Pictures\screenshots") != "")
	} finally Window.Destroy()
}
for _GShot_Mode in ["save", "clipboard"]
	Test("screenshots files: the active window, " . _GShot_Mode, _GShot_Real(_GShot_ActiveWindow.Bind(_GShot_Mode)))

_GShot_Shrunk(World, Root) {
	Path := Root . "\shrunk.png"
	AssertTrue(GestureCaptureRegion(0, 0, 200, 100, "save", Path, ObjBindMethod(World, "Record"), 50))
	_GShot_WaitFor(() => World.Results.Length > 0)
	_GShot_ExpectResult(World, true, "")
	Size := _GShot_PngSize(Path)
	AssertEqual(50, Size[1])
	AssertEqual(25, Size[2])
}
Test("screenshots files: a longest edge shrinks the saved image", _GShot_Real(_GShot_Shrunk))

_GShot_Unwritable(World, Root) {
	Path := Root . "\absent\final.png"
	Before := _GShot_StagesLeft()
	AssertTrue(GestureCaptureRegion(0, 0, 20, 20, "save", Path, ObjBindMethod(World, "Record")))
	_GShot_WaitFor(() => World.Results.Length > 0)
	AssertEqual(false, World.Results[1]["ok"])
	AssertFalse(FileExist(Path) != "", "a failed capture leaves no file")
	AssertEqual(0, World.Notes.Length, "and no success notice")
	_GShot_WaitFor(() => GestureScreenshotWorkerState.jobs.Count == 0)
	AssertEqual(Before, _GShot_StagesLeft())
}
Test("screenshots files: a capture that cannot be written leaves nothing", _GShot_Real(_GShot_Unwritable))





; ===================================
; ===================================
; ======= 3/ Delete authority =======
; ===================================
; ===================================

_GShot_Deletion(World, Root) {
	Path := Root . "\owned.bin"
	AssertFalse(_GestureScreenshotDefaultFileExists(Path))
	FileAppend("one", Path)
	AssertTrue(_GestureScreenshotDefaultFileExists(Path))
	Mine := _GestureScreenshotFileSnapshot(Path)
	AssertTrue(_GestureScreenshotSnapshotMatches(Mine, Path))
	AssertFalse(_GestureScreenshotSnapshotMatches(0, Path))
	AssertFalse(_GestureScreenshotSnapshotMatches(Map("ok", false), Path))
	AssertFalse(_GestureScreenshotSnapshotMatches(Mine, Root . "\nothing"))
	AssertTrue(_GestureScreenshotDefaultDeleteFile(Path, Map("absent", true)), "nothing was owned")
	AssertFalse(_GestureScreenshotDefaultDeleteFile(Path, 0))
	AssertFalse(_GestureScreenshotDefaultDeleteFile(Path, Map("ok", false)))
	AssertTrue(FileExist(Path) != "", "no authority, no deletion")
	FileDelete(Path)
	FileAppend("another file", Path)
	AssertFalse(_GestureScreenshotSnapshotMatches(Mine, Path))
	AssertTrue(_GestureScreenshotDefaultDeleteFile(Path, Mine), "a replaced file is not our debt")
	AssertEqual("another file", FileRead(Path), "and is never deleted")
	_GestureScreenshotDefaultRollbackFile(Path, Mine)
	AssertTrue(FileExist(Path) != "", "rollback keeps a foreign file")
	Theirs := _GestureScreenshotFileSnapshot(Path)
	AssertTrue(_GestureScreenshotDefaultDeleteFile(Path, Theirs))
	AssertFalse(FileExist(Path) != "", "the owned file is removed")
	AssertTrue(_GestureScreenshotDefaultDeleteFile(Path, Theirs), "an already removed file is settled")
	FileAppend("again", Path)
	_GestureScreenshotDefaultRollbackFile(Path, _GestureScreenshotFileSnapshot(Path))
	AssertFalse(FileExist(Path) != "", "rollback removes the published file")
}
Test("screenshots files: only the owned file is ever deleted", _GShot_Real(_GShot_Deletion))

; The worker writes a real stage and the owner removes it by its retained handle.
_GShot_Stage(World, Root) {
	Stage := Root . "\stage.png"
	Calls := []
	GestureScreenshotWorkerState.spawn_fn := ObjBindMethod(World, "Spawn")
	Id := _GestureScreenshotCreateWorker("fixture", 7, Stage,
		() => (FileOpen(Stage, "w").Write("pixels"), "captured"), (W, J, Exit, O, E) => Calls.Push([Exit, E]))
	Job := GestureScreenshotWorkerState.jobs[Id]
	AssertEqual("captured", World.Handles[1]["capture"].Call(), "the capture's answer is passed on")
	AssertTrue(Job["stage_lease"] != 0, "the stage is held while it is used")
	AssertThrows(World.Handles[1]["capture"], "a stage is acquired once")
	World.Done()
	AssertEqual(0, Calls[1][1])
	AssertFalse(FileExist(Stage) != "", "the private stage is removed")
	AssertFalse(GestureScreenshotWorkerState.jobs.Has(Id))
	AssertThrows(World.Handles[1]["capture"], "a released worker captures nothing")
}
Test("screenshots files: a stage lives and dies with its worker", _GShot_Real(_GShot_Stage))

_GShot_NoStage(Spec, World, Root) {
	Stage := Root . "\stage.png"
	Calls := []
	GestureScreenshotWorkerState.spawn_fn := ObjBindMethod(World, "Spawn")
	Id := _GestureScreenshotCreateWorker("fixture", 7, Stage, () => FileAppend("pixels", Stage),
		(W, J, Exit, O, E) => Calls.Push([Exit, E]))
	Job := GestureScreenshotWorkerState.jobs[Id]
	if Spec == "cancel"
		GestureScreenshotCancelWorker(Id, "canceled")
	else if Spec == "done"
		Job["worker_done"] := true
	else if Spec == "replaced"
		GestureScreenshotWorkerState.jobs[Id] := Job.Clone()
	if Spec != "never ran" {
		AssertThrows(World.Handles[1]["capture"], "a stale worker must not capture")
		AssertFalse(FileExist(Stage) != "", "and creates no stage")
		return
	}
	World.Done()
	AssertEqual(1, Calls[1][1], "an exit code of zero without a stage is a failure")
	AssertEqual("worker finished without an exclusively owned stage", Calls[1][2])
}
for _GShot_Stale in ["cancel", "done", "replaced", "never ran"]
	Test("screenshots files: no stage for a worker, " . _GShot_Stale, _GShot_Real(_GShot_NoStage.Bind(_GShot_Stale)))

; A file left at the stage name by an earlier process is not ours to delete.
_GShot_Leftover(World, Root) {
	Stage := Root . "\stage.png"
	FileAppend("earlier", Stage)
	GestureScreenshotWorkerState.spawn_fn := ObjBindMethod(World, "Spawn")
	Id := _GestureScreenshotCreateWorker("fixture", 7, Stage, (*) => 0, (*) => 0)
	GestureScreenshotCancelWorker(Id, "shutdown")
	AssertFalse(GestureScreenshotWorkerState.jobs.Has(Id))
	AssertEqual("earlier", FileRead(Stage))
}
Test("screenshots files: an unacquired stage is never deleted", _GShot_Real(_GShot_Leftover))
