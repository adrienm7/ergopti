; tests/unit/platform/system/test_system_control_native.ahk

; ==============================================================================
; MODULE: SystemControl Native Calls
; DESCRIPTION:
; What the Windows primitives behind the system actions really do: programs,
; messages, process capabilities, registry probes, windows, files, monitors,
; the display topology and the microphone endpoint.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Fixtures ==========
; ==============================
; ==============================

; A private folder under the long form of the temp directory, removed afterwards.
_SCN_WithFolder(Body) {
	Size := DllCall("Kernel32\GetLongPathNameW", "Str", A_Temp, "Ptr", 0, "UInt", 0, "UInt")
	Long := Buffer(Size * 2)
	DllCall("Kernel32\GetLongPathNameW", "Str", A_Temp, "Ptr", Long, "UInt", Size, "UInt")
	Root := RTrim(StrGet(Long), "\") . "\scn-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount . "-" . Random(100000, 999999)
	DirCreate(Root)
	try Body.Call(Root)
	finally DirDelete(Root, true)
}

_SCN_Wait(Predicate) {
	Started := A_TickCount
	while !Predicate.Call() && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10) ; host-bound: waits for a child process or a posted window message
	return !!Predicate.Call()
}





; ====================================================
; ====================================================
; ======= 2/ Programs, messages and processes ========
; ====================================================
; ====================================================

_SCN_Launch(Root) {
	Marker := Root . "\launched.txt"
	Pid := SystemControl().Launch('"' . A_ComSpec . '" /c echo started> "' . Marker . '"', Root, "Hide")
	AssertTrue(Pid > 0, "the launched program has a process id")
	AssertTrue(_SCN_Wait(() => FileExist(Marker) != ""), "and it really runs")
	ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
}
Test("system control: a launched program really runs (system-control-launch)", _SCN_WithFolder.Bind(_SCN_Launch))

_SCN_Messages() {
	global SYSTEM_CONTROL_BROADCAST_TIMEOUT_MS
	Closed := [], Areas := []
	Window := Gui(, "scn-messages")
	OnSetting(WParam, LParam, *) {
		Areas.Push(StrGet(LParam, "UTF-16"))
	}
	try {
		Window.Show("NA w200 h80")
		Window.OnEvent("Close", (*) => Closed.Push(1))
		AssertTrue(SystemControl().PostClose(Window.Hwnd), "a close is posted")
		AssertTrue(_SCN_Wait(() => Closed.Length > 0), "and the window handles it")
		OnMessage(0x001A, OnSetting)
		AssertTrue(SystemControl().BroadcastSettingChange("scn-area"), "the change is delivered")
		AssertTrue(_SCN_Wait(() => Areas.Length > 0))
		AssertEqual("scn-area", Areas[1], "every window reads the area that changed")
	} finally {
		OnMessage(0x001A, OnSetting, 0)
		Window.Destroy()
	}
}
Test("system control: close requests and setting changes reach windows (system-control-messages)", _SCN_Messages)

_SCN_ProcessTargets(Root) {
	Native := SystemControl()
	for _, Bad in [0, -1, "12", 0x100000000]
		AssertThrows(ObjBindMethod(Native, "AcquireProcessTarget", Bad))
	Kind := "", Extra := ""
	try Native.AcquireProcessTarget(0xFFFFFFFF)
	catch Error as Err
		Kind := Type(Err), Extra := Err.Extra
	AssertEqual("OSError", Kind, "the largest DWORD is a PID Windows refuses, not a bad argument")
	AssertEqual("OpenProcess target", Extra)
	Pid := Native.Launch('"' . A_ComSpec . '" /c pause', Root, "Hide")
	Lease := Native.AcquireProcessTarget(Pid)
	try {
		AssertEqual(Pid, Lease.Pid)
		AssertTrue(Native.ProcessTargetIsLive(Lease))
		AssertTrue(Native.TerminateProcessTarget(Lease), "the retained process is terminated")
		AssertTrue(_SCN_Wait(() => !Native.ProcessTargetIsLive(Lease)))
	} finally {
		Native.ReleaseProcessTarget(Lease)
		ProcessClose(Pid)
	}
	AssertFalse(Native.ProcessTargetIsLive(Lease), "a released capability is not live")
	AssertThrows(() => Native.TerminateProcessTarget(Lease), "and terminates nothing")
	Native.ReleaseProcessTarget(Lease)
	AssertFalse(Native.ProcessTargetIsLive(""))
	AssertThrows(() => Native.TerminateProcessTarget(""))
}
Test("system control: a process capability is validated, used and released (system-control-process)",
	_SCN_WithFolder.Bind(_SCN_ProcessTargets))

_SCN_KeyHandles() {
	Native := SystemControl()
	Count() {
		Handles := 0
		DllCall("Kernel32\GetProcessHandleCount", "Ptr", -1, "UInt*", &Handles, "Int")
		return Handles
	}
	AssertTrue(Native.CurrentUserKeyExists("Software"))
	AssertFalse(Native.CurrentUserKeyExists("Software\scn-absent-" . A_TickCount))
	Before := Count()
	if !Before
		TestNotExecuted("This host reports no process handle count; run on Windows.")
	loop 200
		Native.CurrentUserKeyExists("Software")
	AssertTrue(Count() - Before < 100, "probing a key keeps no registry handle")
}
Test("system control: a registry key probe leaves no handle behind (system-control-registry)", _SCN_KeyHandles)





; ============================
; ============================
; ======= 3/ Windows =========
; ============================
; ============================

_SCN_Windows() {
	Native := SystemControl()
	Check(Window) {
		Other := Gui(, "scn-other")
		Other.Show("NA w100 h60")
		; The thread's last found window is not the one in front.
		WinExist("ahk_id " . Other.Hwnd)
		Active := Native.ActiveWindow()
		Other.Destroy()
		AssertEqual(Window.Hwnd, Active.Hwnd)
		AssertEqual(DllCall("GetCurrentProcessId", "UInt"), Active.Pid)
		AssertEqual(WinGetClass("ahk_id " . Window.Hwnd), Active.Class)
		AssertTrue(Native.Activate(Window.Hwnd))
		AssertEqual(0, Native.FramedAppPid(Window.Hwnd), "a plain window frames no other process")
		AssertTrue(Native.MinimizeWindow(Window.Hwnd))
		AssertTrue(_SCN_Wait(() => WinGetMinMax("ahk_id " . Window.Hwnd) == -1))
	}
	_WIN_WithWindow("scn-window", Check)
	AssertFalse(Native.Activate(0x7FFFFFF0), "a vanished window cannot be activated")
}
Test("system control: the active window is read, activated and minimized (system-control-window)", _SCN_Windows)

_SCN_Placement() {
	Native := SystemControl()
	Window := Gui(, "scn-place")
	try {
		Window.Show("NA x50 y50 w200 h120")
		Placed := Native.PlaceWindow(Window.Hwnd, { X: 100, Y: 90, W: 300, H: 200 },
			{ Left: 4, Top: 2, Right: 6, Bottom: 8 })
		AssertTrue(Placed)
		Read(&X, &Y, &W, &H) => WinGetPos(&X, &Y, &W, &H, "ahk_id " . Window.Hwnd)
		AssertTrue(_SCN_Wait(() => (Read(&X, &Y, &W, &H), X == 96)), "the move is applied")
		Read(&X, &Y, &W, &H)
		AssertEqual(88, Y)
		AssertEqual(310, W, "the invisible border widens the window on both sides")
		AssertEqual(210, H)
	} finally {
		Window.Destroy()
	}
}
Test("system control: a placement includes the invisible border (system-control-place)", _SCN_Placement)

_SCN_Monitors() {
	List := SystemControl().Monitors()
	AssertEqual(MonitorGetCount(), List.Length)
	for Index, Monitor in List {
		MonitorGet(Index, &Left, &Top, &Right, &Bottom)
		AssertEqual(Left . "," . Top . "," . Right . "," . Bottom,
			Monitor.Left . "," . Monitor.Top . "," . Monitor.Right . "," . Monitor.Bottom)
	}
}
Test("system control: every monitor is listed with its bounds (system-control-monitors)", _SCN_Monitors)





; =========================
; =========================
; ======= 4/ Files ========
; =========================
; =========================

_SCN_Files(Root) {
	Native := SystemControl()
	Path := Root . "\new.txt"
	AssertEqual("created", Native.CreateNewFile(Path))
	AssertEqual("exists", Native.CreateNewFile(Path))
	AssertEqual("failed", Native.CreateNewFile(Root . "\absent-dir\new.txt"))
	AssertEqual("absent", Native.DeleteZoneIdentifier(Root . "\absent.txt"), "a missing file has no mark")
	AssertEqual("failed", Native.DeleteZoneIdentifier(Root . "\absent-dir\absent.txt"),
		"a missing folder is not an absent mark")
	AssertEqual("absent", Native.DeleteZoneIdentifier(Path), "a file without a mark")
	AssertFalse(Native.IsDirectory(Path))
	Limited := Native.EnumerateUnblockFiles(Path)
	AssertEqual(1, Limited.Failed, "a selected root that is no folder is reported")
	AssertEqual(0, Limited.Files.Length)
}
Test("system control: exclusive creation and missing files are told apart (system-control-files)",
	_SCN_WithFolder.Bind(_SCN_Files))

_SCN_ExhaustionStops(Root) {
	for _, Sub in ["a", "b"] {
		DirCreate(Root . "\" . Sub)
		FileAppend("x", Root . "\" . Sub . "\one.txt")
	}
	Result := SystemControl().EnumerateUnblockFiles(Root, 2)
	AssertEqual(1, Result.Failed, "a spent bound stops the whole walk, reported once")
	AssertEqual(0, Result.Files.Length)
}
Test("system control: a spent enumeration bound stops the walk (system-control-unblock-bound)",
	_SCN_WithFolder.Bind(_SCN_ExhaustionStops))





; ====================================
; ====================================
; ======= 5/ Display topology ========
; ====================================
; ====================================

; User32's display calls answered in process: two targets whose adapters differ
; only in the high part of their LUID, and buffer sizes Windows would enforce.
class _SCN_Display extends SystemControl {
	__New() {
		this.Modes := 3
		this.Applied := []
	}
	DisplayConfigCall(Name, Args*) {
		switch Name {
			case "GetDisplayConfigBufferSizes":
				NumPut("UInt", 2, Args[4])
				NumPut("UInt", this.Modes, Args[6])
				return 0
			case "QueryDisplayConfig":
				if NumGet(Args[8], 0, "UInt") != this.Modes
					return 122
				loop 2 {
					Row := Args[6] + (A_Index - 1) * 72
					NumPut("UInt", 7, Row + 20)
					NumPut("Int", A_Index, Row + 24)
					NumPut("UInt", 5, Row + 28)
					NumPut("UInt", 1, Row + 60)
				}
				return 0
			case "SetDisplayConfig":
				this.Applied := Args
				return 0
		}
		throw ValueError("Unexpected display call.", -1, Name)
	}
}

_SCN_DisplayReads() {
	Screen := _SCN_Display()
	AssertEqual(2, Screen.ConnectedDisplayCount(), "targets of two adapters are two displays")
	AssertEqual(0, Screen.ApplyDisplayTopology(4))
	Expected := ["UInt", 0, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt", 0x84]
	AssertEqual(Expected.Length, Screen.Applied.Length)
	for Index, Value in Expected
		AssertEqual(Value, Screen.Applied[Index], "SetDisplayConfig's signature, argument " . Index)
}
Test("system control: display targets and the applied topology follow User32's layout (system-control-display)",
	_SCN_DisplayReads)





; ====================================
; ====================================
; ======= 6/ Microphone ==============
; ====================================
; ====================================

; A COM object made of AHK callbacks: an IUnknown with the slots a caller names.
class _SCN_Com {
	__New(Methods) {
		this.Callbacks := []
		this.Table := Buffer(20 * A_PtrSize, 0)
		Slots := Methods.Clone()
		Slots[1] := [(This) => 1, 1]
		Slots[2] := [(This) => 1, 1]
		for Slot, Method in Slots {
			Callback := CallbackCreate(Method[1], "F", Method[2])
			this.Callbacks.Push(Callback)
			NumPut("Ptr", Callback, this.Table, Slot * A_PtrSize)
		}
		this.Object := Buffer(A_PtrSize, 0)
		NumPut("Ptr", this.Table.Ptr, this.Object)
		this.Ptr := this.Object.Ptr
	}
	Free() {
		for _, Callback in this.Callbacks
			CallbackFree(Callback)
	}
}

; A default microphone that changes between two reads: each activation returns a
; new endpoint, so a toggle that reads one and writes another is visible.
_SCN_Microphone() {
	State := { Endpoints: [], Muted: [], Flow: [], Context: [], Iid: [] }
	Volumes := []
	MakeVolume(Index) {
		SetMute(This, Muted, Context) {
			State.Muted.Push([Index, Muted])
			return 0
		}
		GetMute(This, Out) {
			NumPut("Int", Index == 1, Out)
			return 0
		}
		return _SCN_Com(Map(14, [SetMute, 3], 15, [GetMute, 2]))
	}
	Activate(This, Iid, Context, Params, Out) {
		State.Context.Push(Context)
		Volumes.Push(MakeVolume(Volumes.Length + 1))
		NumPut("Ptr", Volumes[Volumes.Length].Ptr, Out)
		return 0
	}
	Device := _SCN_Com(Map(3, [Activate, 5]))
	Endpoint(This, Flow, Role, Out) {
		State.Flow.Push(Flow . "," . Role)
		NumPut("Ptr", Device.Ptr, Out)
		return 0
	}
	Enumerator := _SCN_Com(Map(4, [Endpoint, 4]))
	; A class holds its own Call: deleting the stand-in would take it away, and every
	; later ComObject() of the process would build a bare ComValue.
	OwnCall := ComObject.GetOwnPropDesc("Call")
	ComObject.DefineProp("Call", { Call: (Self, *) => Enumerator.Ptr })
	try {
		Native := SystemControl()
		AssertTrue(Native.CaptureMuted(), "the first endpoint reads muted")
		Native.SetCaptureMuted(false)
		AssertEqual(1, State.Muted.Length)
		AssertEqual(1, State.Muted[1][1], "the endpoint that was read is the one written")
		AssertEqual(0, State.Muted[1][2])
		Native.SetCaptureMuted(true)
		AssertEqual(2, State.Muted[2][1], "with no read first, the current default is written")
		AssertEqual(1, State.Muted[2][2])
		AssertEqual("1,0", State.Flow[1], "the capture endpoint of the console role")
		AssertEqual(0x17, State.Context[1])
	} finally {
		ComObject.DefineProp("Call", OwnCall)
		for _, Fake in [Enumerator, Device, Volumes*]
			Fake.Free()
	}
	AssertEqual("Dictionary", ComObjType(ComObject("Scripting.Dictionary"), "Class"), "later tests still create COM objects")
}
Test("system control: a mute toggle writes the microphone it read (system-control-microphone)", _SCN_Microphone)

_SCN_Ask() {
	Seen := []
	_SFDM_Stubbed([[Ui_MsgBox, (Self, Text, Title, Options) => (Seen.Push([Text, Title, Options]), "Cancel")]], Check)
	Check() {
		AssertEqual("Cancel", SystemControl().Ask("Delete?", "Title"), "the user's answer is returned")
		AssertTrue(!!InStr(Seen[1][3], "Default2"), "with Cancel as the default button")
		AssertEqual("Delete?", Seen[1][1])
	}
}
Test("system control: a confirmation returns the answer and defaults to Cancel (system-control-ask)", _SCN_Ask)
