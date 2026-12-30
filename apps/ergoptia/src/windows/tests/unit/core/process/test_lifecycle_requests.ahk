; tests/unit/core/process/test_lifecycle_requests.ahk

; ==============================================================================
; MODULE: ProcessLifecycle Request Tests
; DESCRIPTION:
; What the driver asks Windows for when it opens, signals, starts or ends
; something, and what it answers when Windows refuses. The rights asked for are
; the smallest that work, and a refusal never reads as a handle.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_record.ahk
#Include %A_LineFile%\..\test_lifecycle_handles.ahk

; What a driver that has just started knows, read as this file loads.
global _PLCQ_AtStart := [PLC_LastProcessTick, PLC_Running, PLC_LastProcesses is Map]
global _PLCQ_TextsAtStart := [PLC_LastAppId, PLC_LastWindowTitle]

_PLCQ_Joined(Calls) {
	Text := ""
	for Call in Calls
		Text .= (A_Index == 1 ? "" : "|") . Call
	return Text
}

_PLCQ_Raise(*) {
	throw Error("no such function")
}

_PLCQ_Start() {
	for Value in _PLCQ_AtStart
		AssertEqual(0, Value, "fact " . A_Index)
	for Text in _PLCQ_TextsAtStart
		AssertEqual("", Text, "text " . A_Index)
	for Name in ["onFocusChange", "onAppLaunch", "onAppQuit", "getForegroundApp", "start", "stop"]
		AssertTrue(HasMethod(ADAPTER_PROCESS_LIFECYCLE.Get(Name, 0), "Call"), Name)
}
Test("ProcessLifecycle: a driver that has just started has seen nothing", _PLCQ_Start)

_PLCQ_SlowPoll() {
	Armed := [], Spans := []
	_PLCF_With(Check, [[SetTimer, (Fn, Period) => Armed.Push(Fn)], [_HotPathRunTimerSpan, (Label, *) => Spans.Push(Label)]])
	Check(Front) {
		PLC_Start()
		Armed[1].Call()
		PLC_Stop()
	}
	AssertEqual("Process.FocusPoll", Spans[1], "a slow poll is named in the stall alarm")
}
Test("ProcessLifecycle: a slow poll is named", _PLCQ_SlowPoll)





; ================================
; ================================
; ======= 1/ Named Objects =======
; ================================
; ================================

_PLCQ_Event() {
	Signal(Handle, Set := 1) => NativeRecord_Of(Map("kernel32\OpenEventW", Handle, "kernel32\SetEvent", Set, "kernel32\CloseHandle", 1),
		() => PLC_SignalNamedEvent("Local\e") ? true : false)
	Calls := Signal(41)
	AssertEqual("OpenEventW UInt 2 Int 0 Str Local\e Ptr|SetEvent Ptr 41 Int|CloseHandle Ptr 41", _PLCQ_Joined(Calls))
	AssertEqual(true, Calls.Result)
	AssertEqual(false, Signal(41, 0).Result, "a refused signal is not one")
	AssertEqual(1, Signal(0).Length, "without an event nothing is set nor closed")
	Calls := Signal(_PLCQ_Raise)
	AssertEqual(1, Calls.Length)
	AssertEqual(false, Calls.Result, "a failure is no signal")
	for Bad in ["", 5, {}]
		AssertEqual(0, NativeRecord_Of(Map("kernel32\OpenEventW", 0), PLC_SignalNamedEvent.Bind(Bad)).Length, "no name, no request")
	Calls := NativeRecord_Of(Map("kernel32\OpenEventW", 0), () => PLC_OpenNamedEvent("Local\e"))
	AssertEqual("OpenEventW UInt 1048576 Int 0 Str Local\e Ptr", Calls[1], "waiting needs that right alone")
	AssertEqual(0, NativeRecord_Of(Map("kernel32\SetEvent", 1), () => PLC_SetEventHandle(0)).Length)
	Calls := NativeRecord_Of(Map("kernel32\OpenMutexW", 0), () => PLC_NamedMutexHeld("Local\m"))
	AssertEqual("OpenMutexW UInt 1048576 Int 0 Str Local\m Ptr", Calls[1])
	for Code, Held in Map(2, false, 3, true, 5, true)
		AssertEqual(Held, NativeRecord_Of(Map("kernel32\OpenMutexW", NativeCalls_Refusal(Code)), () => PLC_NamedMutexHeld("Local\m")).Result,
			"Windows' reason " . Code)
}
Test("ProcessLifecycle: a named object is asked for with the least rights", _PLCQ_Event)

; 0x44 with 0x406 is how a reloading AutoHotkey asks its former copy to leave.
_PLCQ_ReloadClose() {
	for Posted in [0, 1] {
		Calls := NativeRecord_Of(Map("user32\PostMessageW", Posted), () => PLC_AskReloadClose(77))
		AssertEqual("PostMessageW Ptr 77 UInt 68 UPtr 1030 Ptr 0 Int", Calls[1])
		AssertEqual(Posted, Calls.Result)
	}
}
Test("ProcessLifecycle: a former copy is asked to leave as a reload does", _PLCQ_ReloadClose)





; ============================
; ============================
; ======= 2/ Processes =======
; ============================
; ============================

_PLCQ_Exit() {
	Said := []
	Leave(Args*) => UpdaterDoubles_With([[FileAppend, (Args*) => Said.Push(Args)]],
		() => NativeRecord_Of(Map("kernel32\ExitProcess", 0), () => PLC_ExitProcessNow(Args*)))
	AssertEqual("ExitProcess UInt 7", _PLCQ_Joined(Leave(7)))
	AssertEqual(0, Said.Length, "without a message nothing is written")
	AssertEqual("ExitProcess UInt 3", _PLCQ_Joined(Leave(3, "stuck")))
	AssertEqual("stuck`n", Said[1][1])
	AssertEqual("**", Said[1][2], "the message goes to the error output")
}
Test("ProcessLifecycle: a stuck process ends at once with its reason", _PLCQ_Exit)

_PLCQ_EndSelf() {
	for Ended in [0, 1] {
		Calls := NativeRecord_Of(Map("kernel32\GetCurrentProcess", 55, "kernel32\TerminateProcess", Ended),
			() => PLC_TerminateThisProcess(7))
		AssertEqual("GetCurrentProcess Ptr|TerminateProcess Ptr 55 UInt 7 Int", _PLCQ_Joined(Calls))
		AssertEqual(Ended, Calls.Result)
	}
}
Test("ProcessLifecycle: this process ends without its libraries (exit-process-end)", _PLCQ_EndSelf)

_PLCQ_DeadlineCaller() {
	try
		PLC_ArmProcessDeadline("text", 10)
	catch ValueError as Refusal
		SplitPath(Refusal.File, &Name)
	AssertEqual("test_lifecycle_requests.ahk", Name, "the error points at the caller")
	AssertEqual("PLC_ArmProcessDeadline", Refusal.What)
}
Test("ProcessLifecycle: a wrong deadline points at its caller", _PLCQ_DeadlineCaller)

_PLCQ_Self() {
	Own(Id, Fn) => NativeRecord_Of(Map("kernel32\GetCurrentProcessId", Id, "kernel32\OpenProcess", 55), Fn)
	AssertEqual("Error: The current process identifier is invalid.", Own(0, () => _PLCH_Refusal(PLC_CurrentProcessIdStrict)).Result)
	AssertEqual(1, Own(1, PLC_CurrentProcessIdStrict).Result)
	AssertEqual(0, Own(_PLCQ_Raise, PLC_CurrentProcessId).Result, "a failure is no process")
	AssertEqual("GetCurrentProcessId UInt|OpenProcess UInt 5 Int 1 UInt 9 Ptr", _PLCQ_Joined(Own(9, () => PLC_OpenCurrentProcessHandle(5))))
	AssertEqual(1, Own(0, () => PLC_OpenCurrentProcessHandle(5)).Length, "a process without a number is not opened")
	AssertEqual(1, Own(9, () => PLC_OpenCurrentProcessHandle("all")).Length)
	Calls := Own(0, () => PLC_OpenCurrentProcessHandle(5))
	AssertEqual(0, Calls.Result)
	Broken := NativeRecord_Of(Map("kernel32\OpenProcess", _PLCQ_Raise),
		() => [PLC_OpenCurrentProcessHandle(5), PLC_OpenProcessHandle(8, 5)]).Result
	AssertEqual(0, Broken[1])
	AssertEqual(0, Broken[2])
	Other(Args*) => NativeRecord_Of(Map("kernel32\OpenProcess", 55), () => PLC_OpenProcessHandle(Args*))
	AssertEqual("OpenProcess UInt 5 Int 0 UInt 1 Ptr", _PLCQ_Joined(Other(1, 5)), "the first process of all may be opened")
	for Bad in [["7", 5], [0, 5], [-1, 5], [8, "all"], ["7", "all"], [1.5, 5]]
		AssertEqual(0, Other(Bad*).Length, "request " . A_Index . " is not one")
}
Test("ProcessLifecycle: only a process with a number is opened", _PLCQ_Self)

_PLCQ_Ends() {
	Read() {
		try
			PLC_ProcessExitCode(61)
		catch OSError as Refusal
			return Refusal.Number . " " . Refusal.What . ": " . Refusal.Extra
	}
	Calls := NativeRecord_Of(Map("kernel32\GetExitCodeProcess", NativeCalls_Refusal(6)), Read)
	AssertEqual("GetExitCodeProcess Ptr 61 UInt* & Int", Calls[1])
	AssertEqual("6 GetExitCodeProcess: The process exit code could not be read", Calls.Result)
	AssertEqual("TerminateProcess Ptr 61 UInt 1 Int",
		NativeRecord_Of(Map("kernel32\TerminateProcess", 1), () => PLC_TerminateProcessHandle(61))[1], "a process ended by force did not succeed")
	AssertEqual("WaitForSingleObject Ptr 61 UInt 0 UInt", NativeRecord_Of(Map("kernel32\WaitForSingleObject", 0), () => PLC_WaitHandle(61))[1])
	Raised := NativeRecord_Of(Map("kernel32\ResumeThread", (*) => (A_LastError := 7, _PLCQ_Raise())), () => PLC_ResumeThreadHandle(61)).Result
	AssertEqual("3 4294967295 7 no such function", Raised.Count . " " . Raised["Value"] . " " . Raised["Error"] . " " . Raised["Exception"])
}
Test("ProcessLifecycle: what a refused end says", _PLCQ_Ends)

; 0x400 tells Windows that the environment is written in UTF-16.
_PLCQ_Create() {
	Room := Buffer(8, 0), Startup := Buffer(8, 0), Info := Buffer(8, 0), Block := Buffer(8, 0), Folder := ""
	Answer(Args*) {
		Folder := Args[16] ? StrGet(Args[16], "UTF-16") : "none"
		return 1
	}
	Asked(Args*) => NativeRecord_Of(Map("kernel32\CreateProcessW", Answer),
		() => PLC_CreateProcessWithInheritedHandles("C:\a.exe", Room, 4, Startup, Info, Args*))[1]
	Expected(Flags, Env) => "CreateProcessW Str C:\a.exe Ptr " . Room.Ptr . " Ptr 0 Ptr 0 Int 1 UInt " . Flags . " Ptr " . Env . " Ptr "
	AssertEqual(Expected(4, 0) . "0 Ptr " . Startup.Ptr . " Ptr " . Info.Ptr . " Int", Asked())
	AssertEqual("none", Folder, "a child starts where the driver runs")
	AssertContains(Asked(Block, "C:\work"), Expected(4 | 0x400, Block.Ptr))
	AssertEqual("C:\work", Folder)
}
Test("ProcessLifecycle: a child gets its own environment and folder", _PLCQ_Create)





; ============================
; ============================
; ======= 3/ The Waits =======
; ============================
; ============================

; Windows answers with the place of the handle, or the place after the last one for
; a message.
_PLCQ_Serving() {
	Slept := [], Left := []
	Wait(TimeoutMs, Reply) {
		Slept := [], Left := []
		Answer(Args*) {
			if Left.Length == 200
				throw Error("the wait never ends")
			Left.Push(Args[8])
			return Reply(Left.Length)
		}
		return UpdaterDoubles_With([[Sleep, (Period) => Slept.Push(Period)]],
			() => NativeRecord_Of(Map("user32\MsgWaitForMultipleObjects", Answer), () => PLC_WaitServing([5, 6], TimeoutMs)))
	}
	Calls := Wait(5000, (Number) => Number == 3 ? 1 : 2)
	AssertEqual("MsgWaitForMultipleObjects UInt 2 Ptr [" . 2 * A_PtrSize . "] Int 0 UInt " . Left[1] . " UInt 1279 UInt", Calls[1])
	AssertEqual(1, Calls.Result)
	AssertEqual("3 -1 -1 -1", Slept.Length . " " . Slept[1] . " " . Slept[2] . " " . Slept[3], "messages are served before each wait")
	AssertEqual(0, Wait(5000, (*) => 0).Result)
	Calls := Wait(0, (*) => 2)
	AssertEqual(0x102, Calls.Result, "the time is over")
	AssertEqual("1 0", Calls.Length . " " . Left[1])
	; A message every 20 ms does not make the wait longer.
	Pause(*) => (DllCall("Kernel32\Sleep", "UInt", 20), 2)
	AssertEqual(0x102, Wait(70, Pause).Result)
	AssertEqual(0, Left[Left.Length])
	AssertTrue(Left[2] <= Left[1] - 15 && Left.Length <= 6, "what is left shrinks")
}
Test("ProcessLifecycle: a wait ends on time whatever is served", _PLCQ_Serving)





; ===================================
; ===================================
; ======= 4/ What Is Observed =======
; ===================================
; ===================================

; Windows ends the list with the error 18; its records take 568 bytes, the name at 44.
_PLCQ_Snapshot() {
	Names := [], Code := 18, Sizes := []
	Next(PtrType, Snapshot, EntryType, Entry, *) {
		Sizes.Push(NumGet(Entry, "UInt"))
		if Names.Length == 0 {
			A_LastError := Code
			return 0
		}
		StrPut(Names.RemoveAt(1), Entry.Ptr + 44, "UTF-16")
		return 1
	}
	Listed(Handle, LastCode, Found*) {
		Names := Found, Code := LastCode
		return NativeRecord_Of(Map("kernel32\CreateToolhelp32Snapshot", Handle, "kernel32\Process32FirstW", Next,
			"kernel32\Process32NextW", Next, "kernel32\CloseHandle", 1), _PLC_ProcessSnapshot)
	}
	Calls := Listed(71, 18, "a.exe", "B.exe")
	AssertEqual("CreateToolhelp32Snapshot UInt 2 UInt 0 Ptr|Process32FirstW Ptr 71 Ptr [568] Int|Process32NextW Ptr 71 Ptr [568] Int"
		. "|Process32NextW Ptr 71 Ptr [568] Int|CloseHandle Ptr 71", _PLCQ_Joined(Calls))
	AssertEqual(568, Sizes[1])
	AssertTrue(Calls.Result.Count == 2 && Calls.Result.Has("a.exe") && Calls.Result.Has("b.EXE"))
	for Handle in [-1, 0] {
		Calls := Listed(Handle, 18, "a.exe")
		AssertEqual(1, Calls.Length, "a refused list is not read")
		AssertEqual(0, Calls.Result)
	}
	AssertEqual(0, Listed(71, 5, "a.exe").Result, "half a list is none")
	AssertEqual(0, Listed(71, 18).Result, "a machine without a program is a refusal")
}
Test("ProcessLifecycle: a cut list of programs is not a list", _PLCQ_Snapshot)

_PLCQ_Identity() {
	Times(HandleType, Process, T1, Created, T2, Ended, T3, Kernel, T4, User, *) {
		NumPut("Int64", 111, Created)
		AssertEqual("8 16 24", (Ended - Created.Ptr) . " " . (Kernel - Created.Ptr) . " " . (User - Created.Ptr))
		return 1
	}
	AssertEqual(111, NativeRecord_Of(Map("kernel32\GetProcessTimes", Times), PLC_CurrentProcessIdentity).Result["created_filetime"])
	Read() {
		try
			PLC_CurrentProcessIdentity()
		catch OSError as Refusal
			return Refusal.Number . " " . Refusal.What . ": " . Refusal.Extra
	}
	AssertEqual("5 GetProcessTimes: Diagnostic host identity could not be observed.",
		NativeRecord_Of(Map("kernel32\GetProcessTimes", NativeCalls_Refusal(5)), Read).Result)
	AssertEqual("CoCreateGuid Ptr [16] Int", NativeRecord_Of(Map("ole32\CoCreateGuid", 0), () => PLC_CreateGuid(Buffer(16)))[1])
}
Test("ProcessLifecycle: a process is named by its number and its birth", _PLCQ_Identity)

_PLCQ_Library() {
	global _VendorDir
	Saved := _VendorDir
	Rows := [0, 0, Map("values", Map()), Map("values", Map())]
	State := Map("_LLM_NavEventOwnerStarted", true, "_LLM_NavEventOwnerModule", 4040, "_LLM_TerminalOutputRecords", Map(),
		"_LLM_TerminalOutputUnknown", 0, "_HSE_TerminalOwner", Map("Id", 31), "_HSE_TerminalReplayPending", 0, "_LLM_NavEventOwnerPort", 0)
	for Key in _NDG_Busy()
		State[Key] := false
	Path := "C:\driver\vendor\ergopti_nav_owner.dll"
	Former := _NDG_Put(State)
	try {
		_VendorDir := "C:/driver/vendor"
		Calls := NativeRecord_Of(Map("kernel32\GetModuleFileNameW", (T1, M, T2, Room, *) => (StrPut(Path, Room, "UTF-16"), StrLen(Path)),
			"kernel32\GetProcAddress", (T1, M, T2, Name, *) => Name == "ErgoptiNav_CanStop" ? 0x7F000201 : 0x7F000202),
			() => NativeCalls_With([[0x7F000201, _PLCQ_LibraryAsked.Bind("UChar* Int")], [0x7F000202, _PLCQ_LibraryAsked.Bind("UInt64 Ptr Int")]],
				() => _DiagSnapshot_ResidentNativeReads(Rows)))
	} finally
		_VendorDir := Saved, _NDG_Put(Former)
	AssertEqual("GetModuleFileNameW Ptr 4040 Ptr [65536] UInt 32768 UInt|GetProcAddress Ptr 4040 AStr ErgoptiNav_CanStop Ptr"
		. "|GetProcAddress Ptr 4040 AStr ErgoptiNav_GetTerminalCapture Ptr", _PLCQ_Joined(Calls))
	AssertEqual("7 7", Rows[4]["values"]["native_status"] . " " . Rows[3]["values"]["native_status"], "both questions reach the library")
}
; The types a question to the library was asked with; its answer 7 is a refusal.
_PLCQ_LibraryAsked(Expected, Args*) {
	Types := Args[1]
	if Args.Length == 5
		Types .= " " . Args[3]
	AssertEqual(Expected, Types . " " . Args[Args.Length])
	return 7
}
Test("native diagnostic: the library is asked by its full path and exact types", _PLCQ_Library)
