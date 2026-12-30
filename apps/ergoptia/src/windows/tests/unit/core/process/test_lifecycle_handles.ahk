; tests/unit/core/process/test_lifecycle_handles.ahk

; ==============================================================================
; MODULE: ProcessLifecycle Native Object Tests
; DESCRIPTION:
; The events, the mutexes and the processes two copies of the driver meet over.
; Each answer is checked on a real object of this Windows: a name already taken
; is refused, a refusal is never read as success, and every handle is closed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk

_PLCH_Name() {
	static Serial := 0
	return "Local\lifecycle_test_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount . "_" . ++Serial
}

; What a refused call says.
_PLCH_Refusal(Fn) {
	try
		Fn()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "nothing"
}

; Closes every handle of a list, for finally.
_PLCH_Close(Handles*) {
	for Handle in Handles
		PLC_CloseNativeHandle(Handle)
}





; =============================
; =============================
; ======= 1/ The events =======
; =============================
; =============================

_PLCH_Events() {
	global PLC_WAIT_OBJECT_0, PLC_WAIT_TIMEOUT
	Name := _PLCH_Name(), Opened := 0
	AssertEqual(0, PLC_OpenNamedEvent(Name), "nobody made it yet")
	AssertEqual(false, PLC_SignalNamedEvent(Name) ? true : false)
	Event := PLC_CreateNamedManualResetEvent(Name)
	try {
		AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Event), "it starts unset")
		AssertEqual("Error: CreateEventW collided with existing event '" . Name . "'",
			_PLCH_Refusal(() => PLC_CreateNamedManualResetEvent(Name)), "a name is taken once")
		AssertTrue(PLC_SignalNamedEvent(Name))
		AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Event))
		AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Event), "it stays set until reset")
		DllCall("Kernel32\ResetEvent", "Ptr", Event)
		Opened := PLC_OpenNamedEvent(Name)
		AssertTrue(Opened != 0)
		AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Opened))
		AssertEqual(true, PLC_SetEventHandle(Event) ? true : false)
		AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Opened), "both handles are the same event")
	} finally
		_PLCH_Close(Event, Opened)
	AssertEqual(0, PLC_OpenNamedEvent(Name), "no handle was left open")
	for Bad in ["", 5]
		AssertEqual("TypeError: Named event requires a non-empty String", _PLCH_Refusal(PLC_CreateNamedManualResetEvent.Bind(Bad)))
	for Bad in ["", 5]
		AssertEqual(false, PLC_SignalNamedEvent(Bad))
	AssertTrue(RegExMatch(_PLCH_Refusal(() => PLC_CreateNamedManualResetEvent("Local\a\b")),
		"^Error: CreateEventW failed for 'Local\\a\\b' \(Win32 [1-9]\d*\)$") > 0, "a name Windows refuses is named with its reason")
}
Test("ProcessLifecycle: a named event is made once and signaled by its name", _PLCH_Events)

_PLCH_NoHandle() {
	AssertEqual(true, PLC_CloseNativeHandle(0), "nothing to close")
	AssertEqual(false, PLC_SetEventHandle(0))
	AssertEqual(-1, PLC_WaitHandle(0))
	AssertEqual(true, PLC_TerminateProcessHandle(0), "no process to end")
	for Fn in [PLC_CloseNativeHandle, PLC_SetEventHandle, PLC_TerminateProcessHandle]
		AssertEqual(false, Fn("not a handle") ? true : false, "what is no handle does nothing")
	AssertEqual(-1, PLC_WaitHandle("not a handle"))
}
Test("ProcessLifecycle: without a handle nothing is touched", _PLCH_NoHandle)

_PLCH_Mutex() {
	Name := _PLCH_Name()
	AssertEqual(false, PLC_NamedMutexHeld(Name))
	Mutex := DllCall("Kernel32\CreateMutexW", "Ptr", 0, "Int", 0, "Str", Name, "Ptr")
	try
		AssertEqual(true, PLC_NamedMutexHeld(Name))
	finally
		_PLCH_Close(Mutex)
	AssertEqual(false, PLC_NamedMutexHeld(Name), "the question keeps no handle of its own")
	Event := PLC_CreateNamedManualResetEvent(Name)
	try
		AssertEqual(true, PLC_NamedMutexHeld(Name), "a name Windows cannot answer for counts as held")
	finally
		_PLCH_Close(Event)
}
Test("ProcessLifecycle: only « no such mutex » means free", _PLCH_Mutex)





; ============================
; ============================
; ======= 2/ The waits =======
; ============================
; ============================

; The wait answers the messages of this thread: a timer fires during it.
_PLCH_Serving() {
	First := PLC_CreateNamedManualResetEvent(_PLCH_Name()), Second := PLC_CreateNamedManualResetEvent(_PLCH_Name())
	Fired := 0
	try {
		Before := A_TickCount
		AssertEqual(0x102, PLC_WaitServing([First, Second], 60))
		AssertTrue(A_TickCount - Before >= 45, "the whole time is waited")
		SetTimer(Signal, -20)
		Signal() {
			Fired += 1
			PLC_SetEventHandle(Second)
		}
		AssertEqual(1, PLC_WaitServing([First, Second], TEST_NATIVE_SETTLE_TIMEOUT_MS), "the second handle ended the wait")
		AssertEqual(1, Fired, "a timer due meanwhile was served")
		PLC_SetEventHandle(First)
		AssertEqual(0, PLC_WaitServing([First, Second], 0))
	} finally {
		SetTimer(Signal, 0)
		_PLCH_Close(First, Second)
	}
	AssertEqual(0xFFFFFFFF, PLC_WaitServing([First], 0), "a closed handle fails the wait")
}
Test("ProcessLifecycle: a wait serves the messages of its thread", _PLCH_Serving)

_PLCH_Deadline() {
	Fired := 0
	Ring := () => Fired += 1
	PLC_ArmProcessDeadline(Ring, 1)
	UpdaterWait_Until(() => Fired == 1, "the deadline rings")
	for Arguments in [["text", 10], [Ring, 0], [Ring, -5], [Ring, "soon"]]
		AssertEqual("ValueError: A process deadline needs a callback and a positive delay.", _PLCH_Refusal(PLC_ArmProcessDeadline.Bind(Arguments*)))
	Armed := []
	UpdaterDoubles_With([[SetTimer, (Fn, Period) => Armed.Push([Fn, Period])]], () => PLC_ArmProcessDeadline(Ring, 250))
	AssertTrue(Armed[1][1] == Ring)
	AssertEqual(-250, Armed[1][2], "it rings once")
}
Test("ProcessLifecycle: a process deadline rings once", _PLCH_Deadline)





; ================================
; ================================
; ======= 3/ The processes =======
; ================================
; ================================

_PLCH_Self() {
	global PLC_PROCESS_QUERY_LIMITED_INFORMATION, PLC_SYNCHRONIZE, PLC_WAIT_TIMEOUT
	Own := DllCall("GetCurrentProcessId", "UInt")
	AssertEqual(Own, PLC_CurrentProcessId())
	AssertEqual(Own, PLC_CurrentProcessIdStrict())
	Inherited := PLC_OpenCurrentProcessHandle(PLC_SYNCHRONIZE)
	Plain := PLC_OpenProcessHandle(Own, PLC_SYNCHRONIZE | PLC_PROCESS_QUERY_LIMITED_INFORMATION)
	try {
		AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Inherited), "this process runs")
		AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Plain))
		AssertEqual(Own, DllCall("GetProcessId", "Ptr", Plain, "UInt"))
		Flags(Handle) {
			DllCall("GetHandleInformation", "Ptr", Handle, "UInt*", &Value := 0)
			return Value & 1
		}
		AssertEqual(1, Flags(Inherited), "a child receives this one")
		AssertEqual(0, Flags(Plain), "and never that one")
		AssertEqual(259, PLC_ProcessExitCode(Plain), "a running process has no exit code yet")
		AssertThrows(() => PLC_ProcessExitCode(0))
	} finally
		_PLCH_Close(Inherited, Plain)
	AssertEqual(0, PLC_OpenCurrentProcessHandle("all"))
	for Arguments in [[0, 1], [-1, 1], ["7", 1], [Own, "all"]]
		AssertEqual(0, PLC_OpenProcessHandle(Arguments*))
	Identity := PLC_CurrentProcessIdentity()
	AssertEqual(Own, Identity["pid"])
	AssertTrue(Identity["created_filetime"] > 0 && Identity["created_filetime"] < PLC_CurrentFiletime(), "it started before now")
	Seconds := PLC_CurrentFiletime() // 10000000 - DateDiff(A_NowUTC, "16010101", "Seconds")
	AssertTrue(Abs(Seconds) <= 1, "the time counts from 1601, in UTC")
	Guid := Buffer(16, 0), Other := Buffer(16, 0)
	AssertEqual(0, PLC_CreateGuid(Guid))
	AssertEqual(0, PLC_CreateGuid(Other, "UInt"))
	AssertTrue(NumGet(Guid, 0, "Int64") != NumGet(Other, 0, "Int64"))
}
Test("ProcessLifecycle: this process is named by its own handle", _PLCH_Self)

; Starts the interpreter suspended on nothing, so it can only be resumed or ended.
_PLCH_Suspended(Environment := 0, WorkingDir := "") {
	Command := Buffer(StrPut(CommandLine := '"' . A_AhkPath . '" /ErrorStdOut *', "UTF-16"))
	StrPut(CommandLine, Command, "UTF-16")
	Startup := Buffer(A_PtrSize == 8 ? 104 : 68, 0), Info := Buffer(A_PtrSize * 2 + 8, 0)
	NumPut("UInt", Startup.Size, Startup)
	AssertEqual(true, PLC_CreateProcessWithInheritedHandles(A_AhkPath, Command, 0x4 | 0x08000000, Startup, Info, Environment, WorkingDir))
	return {Process: NumGet(Info, 0, "Ptr"), Thread: NumGet(Info, A_PtrSize, "Ptr"), Id: NumGet(Info, A_PtrSize * 2, "UInt")}
}

_PLCH_Child() {
	global PLC_WAIT_OBJECT_0, PLC_WAIT_TIMEOUT
	Block := Buffer(StrPut("LIFECYCLE_TEST=1", "UTF-16") + 2, 0)
	StrPut("LIFECYCLE_TEST=1", Block, "UTF-16")
	for Arguments in [[], [Block, A_WinDir]] {
		Child := _PLCH_Suspended(Arguments*)
		try {
			AssertTrue(Child.Id > 0 && ProcessExist(Child.Id) == Child.Id)
			AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Child.Process, 20), "a suspended child waits")
			AssertEqual(true, PLC_TerminateProcessHandle(Child.Process, 7))
			AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Child.Process, TEST_NATIVE_SETTLE_TIMEOUT_MS))
			AssertEqual(7, PLC_ProcessExitCode(Child.Process))
		} finally
			_PLCH_Close(Child.Thread, Child.Process)
	}
	Child := _PLCH_Suspended()
	try {
		Resumed := PLC_ResumeThreadHandle(Child.Thread)
		AssertEqual("1 ", Resumed["Value"] . " " . Resumed["Exception"], "it was suspended once")
		AssertEqual(0, PLC_ResumeThreadHandle(Child.Thread)["Value"], "and runs now")
	} finally {
		PLC_TerminateProcessHandle(Child.Process)
		PLC_WaitHandle(Child.Process, TEST_NATIVE_SETTLE_TIMEOUT_MS)
		AssertEqual(1, PLC_ProcessExitCode(Child.Process))
		_PLCH_Close(Child.Thread, Child.Process)
	}
	Refused := PLC_ResumeThreadHandle(0)
	AssertEqual("4294967295 6 ", Refused["Value"] . " " . Refused["Error"] . " " . Refused["Exception"], "no thread, with Windows' reason")
	Raised := PLC_ResumeThreadHandle("text")
	AssertEqual(0xFFFFFFFF, Raised["Value"])
	AssertTrue(Raised["Exception"] != "")
}
Test("ProcessLifecycle: a child starts suspended, is resumed and is ended by its handle", _PLCH_Child)

; The memory priority the system holds for a process, or "" for a system without one: Wine keeps none.
_PLCH_MemoryPriority(Handle) {
	Priority := Buffer(4, 0)
	if !DllCall("Kernel32\GetProcessInformation", "Ptr", Handle, "Int", PLC_PROCESS_MEMORY_PRIORITY_CLASS,
		"Ptr", Priority, "UInt", Priority.Size, "Int")
		return ""
	return NumGet(Priority, 0, "UInt")
}

_PLCH_LowerMemory() {
	Child := _PLCH_Suspended()
	try {
		HasPriorities := _PLCH_MemoryPriority(Child.Process) != ""
		AssertEqual(HasPriorities, PLC_LowerMemoryPriority(Child.Process), "accepted wherever the system has priorities")
		AssertEqual(HasPriorities ? PLC_MEMORY_PRIORITY_LOW : "", _PLCH_MemoryPriority(Child.Process),
			"Windows takes its pages first")
	} finally {
		PLC_TerminateProcessHandle(Child.Process)
		_PLCH_Close(Child.Thread, Child.Process)
	}
}
Test("ProcessLifecycle: Windows holds the lower memory priority (statistics-worker-memory)", _PLCH_LowerMemory)

Test("ProcessLifecycle: a memory priority Windows refuses is answered, not raised (statistics-worker-memory)",
	(*) => AssertEqual(false, PLC_LowerMemoryPriority(0)))

_PLCH_BadChild() {
	Room := Buffer(104, 0)
	Say(Arguments*) => _PLCH_Refusal(() => PLC_CreateProcessWithInheritedHandles(Arguments*))
	for Bad in ["", 5]
		AssertEqual("TypeError: CreateProcessW requires an application path", Say(Bad, Room, 0, Room, Room))
	for Index in [2, 4, 5] {
		Arguments := ["x", Room, 0, Room, Room], Arguments[Index] := 0
		AssertEqual("TypeError: CreateProcessW requires native buffers", Say(Arguments*))
	}
	for Bad in [1, "text"]
		AssertEqual("TypeError: CreateProcessW requires an inherited or private environment", Say("x", Room, 0, Room, Room, Bad))
	AssertEqual("TypeError: CreateProcessW requires a working directory string", Say("x", Room, 0, Room, Room, 0, 5))
	Startup := Buffer(A_PtrSize == 8 ? 104 : 68, 0)
	NumPut("UInt", Startup.Size, Startup)
	AssertEqual("Error: CreateProcessW failed (Win32 2)", Say(A_Temp . "\no_such_program.exe", Room, 0, Startup, Buffer(24, 0)))
}
Test("ProcessLifecycle: a child that cannot start says why", _PLCH_BadChild)
