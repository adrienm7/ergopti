; tests/unit/platform/focus/test_window_info_native.ahk

; ==============================================================================
; MODULE: WindowInfo Native Reads
; DESCRIPTION:
; What the window adapter answers from real windows: identity maps, bounded
; captions, the focused control, the foreground snapshot and its refusals.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Fixtures ==========
; ==============================
; ==============================

; Runs Body with a shown, activated window titled Title, then destroys it.
_WIN_WithWindow(Title, Body) {
	Window := Gui("+AlwaysOnTop", Title)
	try {
		Window.Show("w260 h90")
		TestWindowInFront(Window.Hwnd)
		Body.Call(Window)
	} finally {
		Window.Destroy()
	}
}

; WinActivate takes the front seven times in a fifth of a second, then never again: a
; desktop busy for longer kept it, and the test waited a minute for nothing.
_WIN_FrontIsAskedForAgain() {
	static WM_ACTIVATE := 0x0006, WA_INACTIVE := 0, LOW_WORD := 0xFFFF, LOST_FRONTS := 10
	First := Gui("+AlwaysOnTop", "front asked for again"), Rival := Gui("+AlwaysOnTop", "rival front"), Taken := 0
	Take(State, Other, Message, Hwnd) {
		if Taken == LOST_FRONTS || Hwnd != First.Hwnd || (State & LOW_WORD) == WA_INACTIVE
			return
		Taken += 1
		WinActivate("ahk_id " . Rival.Hwnd)
	}
	First.Show("w260 h90 NoActivate"), Rival.Show("w260 h90 NoActivate")
	OnMessage(WM_ACTIVATE, Take)
	try {
		TestWindowInFront(First.Hwnd)
		AssertEqual(LOST_FRONTS, Taken, "control: the front was lost for longer than one call insists")
		AssertTrue(WinActive("ahk_id " . First.Hwnd) != 0, "and is given back")
	} finally {
		OnMessage(WM_ACTIVATE, Take, 0)
		Rival.Destroy(), First.Destroy()
	}
}
Test("window info: a test window that loses the front is brought back (test-window-front)",
	_WIN_FrontIsAskedForAgain)

_WIN_OwnName() {
	return ProcessGetName(DllCall("GetCurrentProcessId", "UInt"))
}





; =====================================
; =====================================
; ======= 2/ Window identity ==========
; =====================================
; =====================================

_WIN_EmptyShape() {
	Info := _WIInfoFromHwnd(0x7FFFFFF0)
	for _, Field in ["appId", "windowTitle", "bundleId", "executablePath"]
		AssertEqual("", Info[Field], "a vanished window reports an empty " . Field)
	AssertEqual(4, Info.Count, "the contract has exactly these fields")
}
Test("window info: a vanished window yields the four empty fields (window-info-shape)", _WIN_EmptyShape)

_WIN_ListedInAll() {
	Check(Window) {
		Found := 0
		for _, Info in WIGetAll() {
			if Info["windowTitle"] == "wiall-fixture"
				Found := Info
		}
		Assert(Found is Map, "every visible window of a process is listed")
		AssertEqual(_WIN_OwnName(), Found["appId"])
		AssertEqual("wiall-fixture", WIGetFocused()["windowTitle"])
		AssertEqual(_WIN_OwnName(), WIGetProcessName(Window.Hwnd))
		Read := WIReadWindowTitle(Window.Hwnd)
		AssertTrue(Read.ok)
		AssertEqual("wiall-fixture", Read.title)
		AssertEqual(Window.Hwnd, WIGetForegroundHwnd())
	}
	_WIN_WithWindow("wiall-fixture", Check)
}
Test("window info: the front window is named, titled and listed (window-info-identity)", _WIN_ListedInAll)





; ===================================
; ===================================
; ======= 3/ Bounded captions =======
; ===================================
; ===================================

_WIN_Captions() {
	Check(Window) {
		Bounded := _WIReadTitleBounded(Window.Hwnd, 5)
		AssertTrue(Bounded.ok, "an own window answers within the deadline")
		AssertEqual("wicap-fixture", Bounded.title)
		AssertThrows(() => _WIReadTitleBounded(Window.Hwnd, 0.2), "a deadline under one ms is refused")
		AssertThrows(() => _WIReadTitleBounded(Window.Hwnd, 0))
		AssertThrows(() => WICaptureBoundedFocusSnapshot(0.2))
		AssertThrows(() => WICaptureBoundedFocusSnapshot("x"))
		AssertTrue(WICaptureBoundedFocusSnapshot(1).ok, "one millisecond is a valid bound")
		WinSetTitle(_WIN_Repeat(WI_FOCUS_TITLE_MAX_CHARS - 2), "ahk_id " . Window.Hwnd)
		AssertTrue(_WIReadTitleBounded(Window.Hwnd, 5).ok, "the longest whole caption is read")
		AssertTrue(_WIReadForegroundTitleLocal(Window.Hwnd).ok)
		WinSetTitle(_WIN_Repeat(WI_FOCUS_TITLE_MAX_CHARS - 1), "ahk_id " . Window.Hwnd)
		AssertFalse(_WIReadTitleBounded(Window.Hwnd, 5).ok, "a caption that may be cut is refused")
		AssertFalse(_WIReadForegroundTitleLocal(Window.Hwnd).ok)
	}
	_WIN_WithWindow("wicap-fixture", Check)
}
Test("window info: captions are read whole or refused (window-info-caption)", _WIN_Captions)

_WIN_Repeat(Count) {
	Text := ""
	loop Count
		Text .= "a"
	return Text
}





; ====================================
; ====================================
; ======= 4/ Focus snapshot ==========
; ====================================
; ====================================

_WIN_AcceptedThenFocusChange() {
	Check(Window) {
		Snapshot := WICaptureBoundedFocusSnapshot()
		AssertTrue(Snapshot.ok, "snapshot refused: " . Snapshot.failure_reason)
		AssertEqual(Window.Hwnd, Snapshot.hwnd)
		AssertEqual(_WIN_OwnName(), Snapshot.process_name)
		AssertEqual("wisnap-fixture", Snapshot.title)
		AssertEqual(WinGetClass("ahk_id " . Window.Hwnd), Snapshot.class)
		Read(Self, Hwnd) {
			Window.Destroy()
			return { ok: true, title: "late", timed_out: false }
		}
		_SFDM_Stubbed([[_WIReadForegroundTitleLocal, Read]], Refused)
		Refused() {
			Snapshot := WICaptureBoundedFocusSnapshot()
			AssertFalse(Snapshot.ok, "a window that left the front mid-read is refused")
			AssertEqual("focus_changed", Snapshot.failure_reason)
			AssertEqual("", Snapshot.title)
		}
	}
	_WIN_WithWindow("wisnap-fixture", Check)
}
Test("window info: a snapshot is refused when the front window changes mid-read (window-info-snapshot)",
	_WIN_AcceptedThenFocusChange)

_WIN_FocusToken() {
	Check(Window) {
		Edit := Window.AddEdit("w200")
		Edit.Focus()
		AssertEqual(Edit.Hwnd, WIGetFocusedControlToken(), "the focused control is named")
		DllCall("User32\SetFocus", "Ptr", 0)
		AssertEqual(Window.Hwnd, WIGetFocusedControlToken(), "with no focused control, the front window")
	}
	_WIN_WithWindow("witoken-fixture", Check)
}
Test("window info: the focus token is the control, else the front window (window-info-focus-token)",
	_WIN_FocusToken)

_WIN_EventHook() {
	Seen := []
	Callback := CallbackCreate((Hook, Event, Hwnd, *) => Seen.Push(Hwnd), , 7)
	Window := Gui(, "wihook-fixture")
	Hook := 0
	try {
		Hook := WIInstallEventHook(0x800C, Callback)
		AssertTrue(Hook != 0, "the hook is installed")
		DllCall("NotifyWinEvent", "UInt", 0x800C, "Ptr", Window.Hwnd, "Int", 0, "Int", 0)
		Started := A_TickCount
		while !_WIN_Saw(Seen, Window.Hwnd) && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10) ; host-bound: the event is delivered on this thread's message queue
		AssertTrue(_WIN_Saw(Seen, Window.Hwnd), "this process's events are delivered")
		AssertTrue(WIRemoveEventHook(Hook), "the hook is removed")
		Hook := 0
	} finally {
		if Hook
			WIRemoveEventHook(Hook)
		Window.Destroy()
		CallbackFree(Callback)
	}
}
Test("window info: an installed event hook delivers and is removed (window-info-hook)", _WIN_EventHook)

_WIN_Saw(List, Value) {
	for _, Item in List {
		if Item == Value
			return true
	}
	return false
}





; ======================================
; ======================================
; ======= 5/ Process identity ==========
; ======================================
; ======================================

_WIN_WithCache(Body) {
	Saved := Map()
	for Name in ["process_id", "process_handle", "process_name", "generation",
		"cleanup_debt", "cleanup_draining", "acquire_fn", "alive_fn", "close_fn"]
		Saved[Name] := WIFocusProcessCache.%Name%
	try {
		WIFocusProcessCache.process_id := 0, WIFocusProcessCache.process_handle := 0
		WIFocusProcessCache.process_name := "", WIFocusProcessCache.cleanup_debt := []
		WIFocusProcessCache.cleanup_draining := false, WIFocusProcessCache.acquire_fn := 0
		WIFocusProcessCache.alive_fn := 0, WIFocusProcessCache.close_fn := 0
		Body.Call()
	} finally {
		for Name, Value in Saved
			WIFocusProcessCache.%Name% := Value
	}
}

_WIN_NativeHandle() {
	Identity := _WIAcquireProcessIdentity(DllCall("GetCurrentProcessId", "UInt"))
	AssertEqual(_WIN_OwnName(), Identity.name)
	AssertTrue(_WIFocusProcessHandleAlive(Identity.process_handle), "this process is alive")
	AssertTrue(_WIFocusCloseProcessHandle(Identity.process_handle), "its handle closes")
}
Test("window info: a retained process handle reports alive and closes (window-info-process)",
	_WIN_WithCache.Bind(_WIN_NativeHandle))

_WIN_SupersededAcquisition() {
	Closed := [], Errors := []
	Acquire(ProcessId) {
		_WIResetFocusProcessCache()
		return { name: "late.exe", process_id: ProcessId, process_handle: 9301 }
	}
	WIFocusProcessCache.acquire_fn := Acquire
	WIFocusProcessCache.close_fn := (Handle) => (Closed.Push(Handle), true)
	Check() {
		AssertFalse(_WIReadProcessIdentityCached(4300), "an acquisition superseded by a reset is refused")
		AssertEqual(1, Closed.Length)
		AssertEqual(9301, Closed[1], "its handle is released")
		AssertEqual(0, Errors.Length, "a clean release is not reported as a failure")
		AssertEqual(0, WIFocusProcessCache.process_handle)
	}
	_SFDM_Stubbed([[LoggerError, (Self, Args*) => Errors.Push(Args)]], Check)
}
Test("window info: a superseded acquisition is released and not cached (window-info-process)",
	_WIN_WithCache.Bind(_WIN_SupersededAcquisition))

; While one process is read, a reset and the reading of another process both end.
_WIN_OvertakenAcquisition() {
	Closed := []
	Acquire(ProcessId) {
		if (ProcessId == 4300) {
			_WIResetFocusProcessCache()
			AssertEqual("app4200.exe", _WIReadProcessIdentityCached(4200).name)
		}
		return { name: "app" . ProcessId . ".exe", process_id: ProcessId, process_handle: ProcessId + 5000 }
	}
	WIFocusProcessCache.acquire_fn := Acquire
	WIFocusProcessCache.close_fn := (Handle) => (Closed.Push(Handle), true)
	AssertFalse(_WIReadProcessIdentityCached(4300), "an older reading never replaces a newer one")
	AssertEqual(4200, WIFocusProcessCache.process_id)
	AssertEqual(1, Closed.Length)
	AssertEqual(9300, Closed[1])
}
Test("window info: a reading overtaken by another is refused (window-info-process)",
	_WIN_WithCache.Bind(_WIN_OvertakenAcquisition))
