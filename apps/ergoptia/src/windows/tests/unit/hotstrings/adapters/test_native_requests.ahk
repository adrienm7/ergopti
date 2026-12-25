; tests/unit/hotstrings/adapters/test_native_requests.ahk

; ==============================================================================
; MODULE: Requests Made To Windows
; DESCRIPTION:
; What Windows is asked when a template reads the computer, a path or a new
; identifier and when a registry key is watched: rooms of the size Windows
; expects, no right that is not needed, and an error that names its function.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Reading the computer =======
; =======================================
; =======================================

; Notes what the native function Name is asked while Body runs: a buffer by its
; size, a variable by the value it holds. Answer is what Windows answers.
_NRQ_Asked(Name, Body, Answer) {
	Said := []
	Note(Args*) {
		Text := ""
		loop Args.Length // 2 {
			Given := Args[2 * A_Index]
			Text .= (A_Index == 1 ? "" : "|") . (Given is Buffer ? "<" . Given.Size . ">" : Given is VarRef ? "&" . %Given% : Given)
		}
		Said.Push(Text)
		return IsObject(Answer) ? Answer.Call(Args*) : Answer
	}
	try _TDK_WithWindows(Map(Name, Note), Body)
	catch OSError
		Said.Push("refused")
	return _HUI_Join(Said, " / ")
}

_NRQ_Rooms() {
	AssertExact("<12>", _NRQ_Asked("kernel32\GetSystemPowerStatus", HsTplDesktopBattery, 0), "a power status")
	AssertExact("<170>|85", _NRQ_Asked("kernel32\GetUserDefaultLocaleName", HsTplDesktopLocale, 0), "the longest locale")
	AssertExact("<16> / refused", _NRQ_Asked("ole32\CoCreateGuid", HsTplDesktopUuid, 8), "an identifier")
	AssertExact("<16>|<80>|40 / refused", _NRQ_Asked("ole32\StringFromGUID2", HsTplDesktopUuid, 0), "its text")
	AssertExact("9|&0", _NRQ_Asked("combase\WindowsGetStringRawBuffer", () => AssertExact("", _HsTplDesktopHStringText(9)), Buffer(2).Ptr), "a length Windows did not say is none")
	One := HsTplDesktopUuid(), Two := HsTplDesktopUuid()
	AssertTrue(One ~= "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$" && One != Two, One . " " . Two)
}
Test("native requests: each answer of Windows has the room it needs (native-requests)", _NRQ_Rooms)

; The real calls: whatever this computer has, each is an answer.
_NRQ_Computer() {
	AssertTrue(_TDK_Text(HsTplDesktopBattery()) ~= "^(value=\d{1,3}|reason=unavailable)$")
	AssertTrue(_TDK_Text(HsTplDesktopLocale()) ~= "^value=[a-z]{2,3}(-[A-Za-z0-9]+)*$", _TDK_Text(HsTplDesktopLocale()))
}
Test("native requests: this computer has a locale, and a battery or none (native-requests)", _NRQ_Computer)

; The file is opened for its name only, shared with every other program.
_NRQ_Path() {
	Asked := []
	Open(Args*) {
		Asked.Push(_HUI_Join([Args[2], Args[4], Args[6], Args[8], Args[10], Format("{:X}", Args[12]), Args[14]]))
		return 77
	}
	Name(_Type, Handle, _OutType, Out, _UnitsType, Units, _FlagsType, Flags, *) {
		Asked.Push(Handle . "|" . (Out is Buffer ? "<" . Out.Size . ">" : Out) . "|" . Units . "|" . Flags)
		if Out is Buffer
			StrPut("D:\plain", Out, 8, "UTF-16")
		return Out is Buffer ? 8 : 9
	}
	Answer := _TDK_WithWindows(Map("kernel32\CreateFileW", Open, "kernel32\GetFinalPathNameByHandleW", Name, "kernel32\CloseHandle", (*) => 1),
		() => HsTplDesktopRealPath("C:\asked"))
	AssertExact("D:\plain", Answer["path"])
	AssertExact("C:\asked|0|7|0|3|2000000|0 / 77|0|0|0 / 77|<18>|9|0", _HUI_Join(Asked, " / "), "no right on the file, and a room of the length Windows said")
}
Test("native requests: a path is read without any right on the file (native-requests)", _NRQ_Path)





; =================================
; =================================
; ======= 2/ Watching a key =======
; =================================
; =================================

_NRQ_Watch() {
	Root := -2147483647
	AssertExact(Root . "|Software|0|16|&0", _NRQ_Asked("Advapi32\RegOpenKeyExW", () => RegistryNotifyOpenKey(Root, "Software"), 0), "told of changes, nothing else")
	AssertExact("5|1|4|6|1", _NRQ_Asked("Advapi32\RegNotifyChangeKeyValue", () => RegistryNotifyArm(5, 6, 4), 0), "below the key too, without waiting")
	AssertExact("6|0", _NRQ_Asked("kernel32\WaitForSingleObject", () => AssertTrue(RegistryNotifySignaled(6) == true), 0), "asked without waiting")
}
Test("native requests: a key is watched without waiting for it (native-requests)", _NRQ_Watch)

; The function whose call Windows refused, as its error names it.
_NRQ_Blamed(Name, Answer, Body) {
	try _TDK_WithWindows(Map(Name, (*) => Answer), Body)
	catch OSError as Err
		return Err.What
	return "no error"
}

_NRQ_Blames() {
	for Row in [["Advapi32\RegOpenKeyExW", 5, RegistryNotifyOpenKey.Bind(1, "a")], ["kernel32\CreateEventW", 0, RegistryNotifyCreateEvent],
			["Advapi32\RegNotifyChangeKeyValue", 5, RegistryNotifyArm.Bind(1, 2, 3)], ["kernel32\WaitForSingleObject", 5, RegistryNotifySignaled.Bind(1)],
			["Advapi32\RegCloseKey", 5, RegistryNotifyCloseKey.Bind(1)], ["kernel32\CloseHandle", 0, RegistryNotifyCloseEvent.Bind(1)],
			["ole32\CoCreateGuid", 5, HsTplDesktopUuid], ["ole32\StringFromGUID2", 0, HsTplDesktopUuid]] {
		Names := ["RegistryNotifyOpenKey", "RegistryNotifyCreateEvent", "RegistryNotifyArm", "RegistryNotifySignaled", "RegistryNotifyCloseKey", "RegistryNotifyCloseEvent",
			"HsTplDesktopUuid", "HsTplDesktopUuid"]
		AssertExact(Names[A_Index], _NRQ_Blamed(Row*), Row[1])
	}
}
Test("native requests: a refusal names the function that met it (native-requests)", _NRQ_Blames)





; ==========================================
; ==========================================
; ======= 3/ Programmable hotstrings =======
; ==========================================
; ==========================================

_NRQ_Foreground() {
	_TDS_WithWindow("In front", Body)
	Body(Window) {
		Hidden := DetectHiddenWindows(true)
		try AssertEqual(A_ScriptHwnd, WinExist("ahk_id " . A_ScriptHwnd), "another window was looked up last")
		finally DetectHiddenWindows(Hidden)
		AssertEqual(Window.Hwnd, UHN_ForegroundHwnd(), "the window that is typed in")
	}
}
Test("native requests: a programmable hotstring is typed in the window in front (native-requests)", _NRQ_Foreground)

; A cancelled run stays cancelled, however many times it looks.
_NRQ_Cancelled() {
	Event := UHN_CreateCancellationEvent("Local\NativeRequests." . A_TickCount . "." . Random(0, 0x7fffffff), &Problem)
	try {
		AssertTrue(UHN_SignalEvent(Event) != 0)
		AssertEqual("0 0", PLC_WaitHandle(Event, 0) . " " . PLC_WaitHandle(Event, 0))
	} finally UHN_CloseEvent(Event)
}
Test("native requests: a cancelled run stays cancelled (native-requests)", _NRQ_Cancelled)
