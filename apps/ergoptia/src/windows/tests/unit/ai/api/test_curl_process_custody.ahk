; tests/unit/ai/api/test_curl_process_custody.ahk

; ==============================================================================
; MODULE: Curl Process Custody Tests
; DESCRIPTION:
; One curl child is identified by the kernel handle its creation returned, and
; never by its recyclable process id. These tests follow that handle from the
; launch to its close through a recording kernel boundary: every native call is
; answered by the test, so no process is started, opened or terminated.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Recording Kernel Boundary ==========
; ===============================================
; ===============================================

; The address a literal native name is resolved to when the script loads.
_LCPC_Address(Name) {
	return DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandleW", "Str", "Kernel32", "Ptr"),
		"AStr", RegExReplace(Name, "^Kernel32\\"), "Ptr")
}

; Answers the kernel functions named in Answers and records their arguments. Any
; other native call is refused: nothing may reach the system through this stand-in.
_LCPC_Kernel(World, Answers, Addresses, Self, Target, Args*) {
	Name := Addresses.Get(Target, Target)
	if !Answers.Has(Name)
		throw Error("a native call the test did not expect: " . Name)
	World["steps"].Push(RegExReplace(Name, "^Kernel32\\"))
	World["native"].Push(Args)
	Answer := Answers[Name]
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

_LCPC_PatchKernel(World, Answers) {
	World["native"] := [], World["steps"] := []
	Addresses := Map()
	for Name in Answers {
		Address := _LCPC_Address(Name)
		AssertTrue(Address != 0, "the kernel exports " . Name)
		Addresses[Address] := Name
	}
	_LRL_Patch(World, DllCall, _LCPC_Kernel.Bind(World, Answers, Addresses))
}

_LCPC_RestoreKernel() {
	DllCall.DeleteProp("Call")
}

_LCPC_AssertNative(World, Index, Expected, Label) {
	Args := World["native"][Index]
	AssertEqual(Expected.Length, Args.Length, Label . " argument count")
	for Position, Value in Expected
		AssertEqual(Value, Args[Position], Label . " argument " . Position)
}

_LCPC_ExactCalls(World) {
	for Row in [
		[_LLM_CurlOpenProcessExact, "Kernel32\OpenProcess", 4242, 0x9101, 0x9101,
			["UInt", 0x00100001, "Int", false, "UInt", 4242, "Ptr"]],
		[_LLM_CurlTerminateProcessExact, "Kernel32\TerminateProcess", 0x9101, 1, true,
			["Ptr", 0x9101, "UInt", 1, "Int"]],
		[_LLM_CurlTerminateProcessExact, "Kernel32\TerminateProcess", 0x9101, 0, false,
			["Ptr", 0x9101, "UInt", 1, "Int"]],
		[_LLM_CurlWaitProcessExact, "Kernel32\WaitForSingleObject", 0x9101, 258, 258,
			["Ptr", 0x9101, "UInt", 0, "UInt"]],
		[_LLM_CurlCloseProcessExact, "Kernel32\CloseHandle", 0x9101, 1, true, ["Ptr", 0x9101, "Int"]],
		[_LLM_CurlCloseProcessExact, "Kernel32\CloseHandle", 0x9101, 0, false, ["Ptr", 0x9101, "Int"]]
	] {
		_LCPC_PatchKernel(World, Map(Row[2], Row[4]))
		try Result := Row[1].Call(Row[3])
		finally _LCPC_RestoreKernel()
		AssertEqual(Row[5], Result, Row[2] . " answering " . Row[4])
		AssertEqual(1, World["native"].Length)
		_LCPC_AssertNative(World, 1, Row[6], Row[2])
	}
}
Test("curl process: every native step names one exact handle", _LRL_With.Bind(_LCPC_ExactCalls))




; ===============================================
; ===============================================
; ======= 2/ Direct Launch ======================
; ===============================================
; ===============================================

; Plays CreateProcessW: records what it was given, then fills the caller's receipt.
_LCPC_Create(World, Reply, Args*) {
	Startup := Args[18], Info := Args[20], OtherBytes := 0
	loop 100
		OtherBytes += NumGet(Startup, A_Index + 3, "UChar")
	loop 24
		OtherBytes += NumGet(Info, A_Index - 1, "UChar")
	World["created"] := Map("command", StrGet(Args[4], "UTF-16"), "startup_size", NumGet(Startup, 0, "UInt"),
		"other_bytes", OtherBytes, "directory", Args[16] ? StrGet(Args[16], "UTF-16") : "")
	if Reply is Integer
		return Reply
	NumPut("Ptr", Reply[1], "Ptr", Reply[2], "UInt", Reply[3], Info)
	return 1
}

_LCPC_Launch(World, Reply, Command := 'curl "é"', Directory := "") {
	Pid := 0, Owner := 0, World["created"] := 0
	_LCPC_PatchKernel(World, Map("Kernel32\CreateProcessW", _LCPC_Create.Bind(World, Reply),
		"Kernel32\CloseHandle", 1, "Kernel32\TerminateProcess", 1))
	try Err := _LRL_Thrown(() => _LLM_CurlArtifactRun(Command, Directory, "Hide", &Pid, &Owner))
	finally _LCPC_RestoreKernel()
	return Map("error", Err, "pid", Pid, "owner", Owner)
}

_LCPC_DirectLaunch(World) {
	Result := _LCPC_Launch(World, [0x9101, 0x9102, 4242])
	AssertEqual(0, Result["error"])
	AssertEqual("CreateProcessW,CloseHandle", _LRL_Joined(World["steps"]))
	Args := World["native"][1]
	for Position, Value in Map(1, "Ptr", 2, 0, 3, "Ptr", 5, "Ptr", 6, 0, 7, "Ptr", 8, 0, 9, "Int", 10, false,
		11, "UInt", 12, 0x08000000, 13, "Ptr", 14, 0, 15, "Ptr", 16, 0, 17, "Ptr", 19, "Ptr", 21, "Int")
		AssertEqual(Value, Args[Position], "CreateProcessW argument " . Position)
	AssertEqual('curl "é"', World["created"]["command"])
	AssertEqual(104, World["created"]["startup_size"], "a 64-bit STARTUPINFOW is 104 bytes")
	AssertEqual(0, World["created"]["other_bytes"], "both structures start empty")
	_LCPC_AssertNative(World, 2, ["Ptr", 0x9102], "the thread handle is closed")
	Owner := Result["owner"]
	AssertEqual(4242, Result["pid"])
	Fields := Map("pid", 4242, "handle", 0x9101, "released", false, "releasing", false, "cleanup_debt_id", 0)
	AssertEqual(Fields.Count, Owner.Count)
	for Key, Value in Fields
		AssertEqual(Value, Owner[Key], "process owner field " . Key)

	AssertEqual(0, _LCPC_Launch(World, [0x9101, 0, 1], "curl", "C:\work")["error"], "one is a process id")
	AssertEqual("C:\work", World["created"]["directory"])
	AssertEqual("CreateProcessW", _LRL_Joined(World["steps"]), "no thread handle, nothing to close")
}
Test("curl process: a direct launch keeps the handle its creation returned", _LRL_With.Bind(_LCPC_DirectLaunch))

_LCPC_DirectLaunchRefusals(World) {
	Result := _LCPC_Launch(World, 0)
	AssertEqual("Error", Type(Result["error"]))
	AssertTrue(RegExMatch(Result["error"].Message, "^CreateProcessW failed \(Win32 \d+\)\.$"),
		"the refusal carries the system's own code: " . Result["error"].Message)
	AssertEqual("CreateProcessW", _LRL_Joined(World["steps"]), "a refused creation owns nothing")
	AssertEqual(0, Result["owner"])

	Result := _LCPC_Launch(World, [0x9101, 0x9102, 0])
	AssertEqual("CreateProcessW returned an invalid curl owner receipt.", Result["error"].Message)
	AssertEqual("CreateProcessW,CloseHandle,TerminateProcess,CloseHandle", _LRL_Joined(World["steps"]),
		"a child without an identity is ended through its own handle")
	_LCPC_AssertNative(World, 2, ["Ptr", 0x9102], "the thread handle")
	_LCPC_AssertNative(World, 3, ["Ptr", 0x9101, "UInt", 1], "the termination")
	_LCPC_AssertNative(World, 4, ["Ptr", 0x9101], "the process handle")
	AssertEqual(0, Result["owner"])

	Result := _LCPC_Launch(World, [0, 0x9102, 4242])
	AssertEqual("CreateProcessW returned an invalid curl owner receipt.", Result["error"].Message)
	AssertEqual("CreateProcessW,CloseHandle", _LRL_Joined(World["steps"]))

	for Command in ["", 0, []] {
		Result := _LCPC_Launch(World, [0x9101, 0x9102, 4242], Command)
		AssertEqual("TypeError", Type(Result["error"]))
		AssertEqual("A curl launch requires a nonempty command string.", Result["error"].Message)
		AssertEqual(0, World["steps"].Length)
	}
}
Test("curl process: a refused creation leaves neither handle nor child", _LRL_With.Bind(_LCPC_DirectLaunchRefusals))

_LCPC_RunRecord(Record, Seen) {
	Pid := 0, Owner := 0
	_LLM_CurlArtifactRun(Record, "C:\work", "Hide", &Pid, &Owner, _LTC_Factory.Bind(Seen, _LTC_Task()))
	return [Pid, Owner]
}

_LCPC_WrappedLaunch(World) {
	Seen := Map()
	Record := Map("command_line", "cmd line", "environment", Map("_ERGOPTI_CURL_STATUS", "C:\a.status"))
	Launched := _LCPC_RunRecord(Record, Seen)
	AssertEqual("cmd line", Seen["arguments"][2])
	AssertEqual("C:\a.status", _LTC_ReadEnvironment(Seen["arguments"][3])["_ERGOPTI_CURL_STATUS"])
	AssertEqual("C:\work", Seen["arguments"][4])
	AssertEqual(4242, Launched[1])
	AssertEqual(4242, Launched[2]["pid"])
	for Missing in ["command_line", "environment"] {
		Partial := Record.Clone(), Partial.Delete(Missing)
		_LRL_AssertRefused("TypeError", "requires a command and environment",
			_LCPC_RunRecord.Bind(Partial, Seen), "a launch record without " . Missing)
	}
}
Test("curl process: a launch record starts a wrapped tree", _LRL_With.Bind(_LCPC_WrappedLaunch))




; ===============================================
; ===============================================
; ======= 3/ Owned Launch =======================
; ===============================================
; ===============================================

_LCPC_Port(World, Waits := 0, Closes := true) {
	return Map("terminate_process", _LRL_Does(World, "terminate"), "wait_process", _LRL_Does(World, "wait", Waits),
		"close_process", _LRL_Does(World, "close", Closes))
}

_LCPC_Owner(Handle := 9101) {
	return Map("pid", 4242, "handle", Handle, "released", false, "releasing", false, "cleanup_debt_id", 0)
}

_LCPC_Runner(World, NativePid, Receipt, Failure, Command, WorkingDir, Options, &Pid, &ProcessOwner) {
	World["launch"] := [Command, WorkingDir, Options, ProcessOwner]
	Pid := NativePid
	if !(Receipt is String && Receipt == "none")
		ProcessOwner := Receipt
	if Failure
		throw Failure
}

_LCPC_RunOwned(World, Receipt, NativePid := 4242, Failure := 0) {
	Pid := 0
	Owner := _LLM_CurlRunOwned(_LCPC_Runner.Bind(World, NativePid, Receipt, Failure),
		"curl", "C:\work", "Hide", &Pid, _LCPC_Port(World))
	AssertEqual(NativePid, Pid)
	return Owner
}

_LCPC_OwnedLaunch(World) {
	Owner := _LCPC_Owner()
	AssertTrue(_LCPC_RunOwned(World, Owner) == Owner)
	AssertEqual("curl,C:\work,Hide,0", _LRL_Joined(World["launch"]), "the launcher starts without a receipt")
	Tree := _LRL_TreeOwner(World)
	AssertTrue(_LCPC_RunOwned(World, Tree) == Tree, "a tree owner needs no process handle")
	Tree.Delete("handle")
	AssertTrue(_LCPC_RunOwned(World, Tree) == Tree)
	AssertEqual(0, World["steps"].Length)

	Released := _LCPC_Owner(), Released["released"] := true
	Unmarked := _LCPC_Owner(), Unmarked.Delete("released")
	Bare := _LCPC_Owner(), Bare.Delete("handle")
	for Receipt in ["none", 0, "owner", Released, Unmarked, Bare, _LCPC_Owner(0)]
		_LRL_AssertRefused("Error", "without an exact process owner", _LCPC_RunOwned.Bind(World, Receipt),
			"a launch without a usable owner")
	AssertEqual(0, World["steps"].Length)
}
Test("curl process: a launcher must return a live exact owner", _LRL_With.Bind(_LCPC_OwnedLaunch))

_LCPC_OwnedLaunchFailures(World) {
	Owner := _LCPC_Owner()
	_LRL_AssertRefused("Error", "mismatched process ownership", _LCPC_RunOwned.Bind(World, Owner, 4243),
		"an owner of another process")
	AssertEqual("terminate,wait,close", _LRL_Joined(World["steps"]), "the child it did start is ended")
	AssertEqual(true, Owner["released"])
	Anonymous := _LCPC_Owner(), Anonymous.Delete("pid")
	_LRL_AssertRefused("Error", "mismatched process ownership", _LCPC_RunOwned.Bind(World, Anonymous, 1),
		"an owner without an identity")

	World["steps"] := []
	Failure := ValueError("controlled launch failure"), Owner := _LCPC_Owner()
	AssertTrue(_LRL_Thrown(_LCPC_RunOwned.Bind(World, Owner, 4242, Failure)) == Failure)
	AssertEqual("terminate,wait,close", _LRL_Joined(World["steps"]), "a launch that failed late is ended")
	World["steps"] := []
	AssertTrue(_LRL_Thrown(_LCPC_RunOwned.Bind(World, "none", 0, Failure)) == Failure)
	AssertEqual(0, World["steps"].Length)
}
Test("curl process: a failed launch ends the child it owns", _LRL_With.Bind(_LCPC_OwnedLaunchFailures))




; ===============================================
; ===============================================
; ======= 4/ Adoption ===========================
; ===============================================
; ===============================================

_LCPC_Adoption(World) {
	Owner := _LLM_CurlAdoptProcess(4242, Map("open_process", (Pid) => Pid + 5000))
	Fields := Map("pid", 4242, "handle", 9242, "released", false, "releasing", false, "cleanup_debt_id", 0)
	AssertEqual(Fields.Count, Owner.Count)
	for Key, Value in Fields
		AssertEqual(Value, Owner[Key], "adopted owner field " . Key)
	AssertEqual(1, _LLM_CurlAdoptProcess(1, Map("open_process", (*) => 9101))["pid"])

	_LCPC_PatchKernel(World, Map("Kernel32\OpenProcess", 0x9103))
	try Native := _LLM_CurlAdoptProcess(4242)
	finally _LCPC_RestoreKernel()
	AssertEqual(0x9103, Native["handle"], "without a port the kernel opens it")

	for Invalid in [0, -1, "curl", 1.5] {
		Err := _LRL_AssertRefused("ValueError", "Cannot adopt curl without a positive process id.",
			_LLM_CurlAdoptProcess.Bind(Invalid, Map("open_process", (*) => 9101)), "process id " . Invalid)
		AssertEqual("_LLM_CurlAdoptProcess", Err.What)
		AssertEqual(String(Invalid), String(Err.Extra))
	}
	for Failure in [0, Error("controlled open failure")] {
		World["errors"] := []
		Err := _LRL_AssertRefused("Error", "Failed to retain the exact curl process handle for PID 4242.",
			_LLM_CurlAdoptProcess.Bind(4242, Map("open_process", _LRL_Does(World, "open", Failure))),
			"a process that cannot be opened")
		AssertEqual("_LLM_CurlAdoptProcess", Err.What)
		if Failure
			AssertEqual("controlled open failure", Err.Extra)
		else
			AssertTrue(RegExMatch(Err.Extra, "^win32=\d+$"), "the refusal carries the system's code: " . Err.Extra)
		AssertEqual(1, World["errors"].Length)
		AssertContains(World["errors"][1][2], "Failed to retain the exact curl process handle")
		AssertEqual(4242, World["errors"][1][3])
	}
}
Test("curl process: an adopted process is held by one handle or refused", _LRL_With.Bind(_LCPC_Adoption))




; ===============================================
; ===============================================
; ======= 5/ Release ============================
; ===============================================
; ===============================================

_LCPC_ReleaseAttempt(World) {
	for Absent in [0, ""]
		AssertEqual(true, _LLM_CurlTryReleaseProcess(Absent), "nothing owned is nothing to release")
	Owner := _LCPC_Owner()
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, false, _LCPC_Port(World)))
	AssertEqual("close", _LRL_Joined(World["steps"]), "an ended process is only closed")
	AssertEqual(0, Owner["handle"])
	AssertEqual(true, Owner["released"])
	AssertEqual(false, Owner["releasing"])
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, true, _LCPC_Port(World)))
	AssertEqual(1, World["steps"].Length, "a released handle is never closed again")

	World["steps"] := []
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Map("handle", 9101), true, _LCPC_Port(World)),
		"absent marks mean idle")
	AssertEqual("terminate,wait,close", _LRL_Joined(World["steps"]))

	World["steps"] := []
	Busy := _LCPC_Owner(), Busy["releasing"] := true
	AssertEqual(false, _LLM_CurlTryReleaseProcess(Busy, true, _LCPC_Port(World)), "one release at a time")
	AssertEqual(false, _LLM_CurlTryReleaseProcess(_LCPC_Owner(0), true, _LCPC_Port(World)))
	AssertEqual(false, _LLM_CurlTryReleaseProcess(Map(), true, _LCPC_Port(World)), "no handle proves nothing")
	AssertEqual(0, World["steps"].Length)
	AssertEqual(0, A_IsCritical)
}
Test("curl process: a handle is closed once, by one release at a time", _LRL_With.Bind(_LCPC_ReleaseAttempt))

_LCPC_ReleaseRefusals(World) {
	Failure := Error("controlled native failure")
	for Row in [
		["wait", 258, "terminate,wait"], ["wait", 1, "terminate,wait"], ["wait", "0", "terminate,wait"],
		["wait", Failure, "terminate,wait"], ["close", 0, "terminate,wait,close"],
		["close", 2, "terminate,wait,close"], ["close", Failure, "terminate,wait,close"]
	] {
		World["steps"] := []
		Port := _LCPC_Port(World), Port[Row[1] . "_process"] := _LRL_Does(World, Row[1], Row[2])
		Owner := _LCPC_Owner()
		AssertEqual(false, _LLM_CurlTryReleaseProcess(Owner, true, Port), Row[1] . " did not confirm")
		AssertEqual(Row[3], _LRL_Joined(World["steps"]))
		AssertEqual(9101, Owner["handle"], "the handle stays for the retry")
		AssertEqual(false, Owner["released"])
		AssertEqual(false, Owner["releasing"], "the next retry may enter")
	}
	World["steps"] := []
	Port := _LCPC_Port(World), Port["terminate_process"] := _LRL_Does(World, "terminate", Failure)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(_LCPC_Owner(), true, Port),
		"a termination refused because the process had ended is not a failure")

	Owner := _LCPC_Owner(), Seen := []
	Port["close_process"] := (Handle) => (Seen.Push(Handle, Owner["releasing"],
		_LLM_CurlTryReleaseProcess(Owner, false, Port)), true)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, false, Port))
	AssertEqual("9101,1,0", _LRL_Joined(Seen), "a release that re-enters is refused")

	_LCPC_PatchKernel(World, Map("Kernel32\TerminateProcess", 1, "Kernel32\WaitForSingleObject", 0,
		"Kernel32\CloseHandle", 1))
	try Released := _LLM_CurlTryReleaseProcess(_LCPC_Owner(), true)
	finally _LCPC_RestoreKernel()
	AssertEqual(true, Released)
	AssertEqual("TerminateProcess,WaitForSingleObject,CloseHandle", _LRL_Joined(World["steps"]))
}
Test("curl process: an unconfirmed step keeps the handle", _LRL_With.Bind(_LCPC_ReleaseRefusals))

_LCPC_TreeRelease(World) {
	Owner := _LRL_TreeOwner(World), Task := World["task"]
	AssertEqual(false, _LLM_CurlTryReleaseProcess(Owner, false, _LCPC_Port(World)), "a running tree stays owned")
	AssertEqual(0, Task.Calls)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, true, _LCPC_Port(World)))
	AssertEqual(1, Task.Calls, "a tree is ended through its own task")
	AssertEqual(0, World["steps"].Length, "never through a process handle")
	AssertEqual(false, Owner["releasing"])
	AssertEqual(true, _LLM_CurlProcessExited(Owner))
}
Test("curl process: a wrapped tree is released by its task", _LRL_With.Bind(_LCPC_TreeRelease))

_LCPC_ReleaseWithDebt(World) {
	global _LLM_CurlCleanupDebt
	for Absent in [0, ""]
		AssertEqual(true, _LLM_CurlReleaseProcess(Absent))
	Owner := _LCPC_Owner(), Port := _LCPC_Port(World, 258)
	AssertEqual(false, _LLM_CurlReleaseProcess(Owner, true, Port))
	AssertEqual(1, Owner["cleanup_debt_id"])
	Debt := _LLM_CurlCleanupDebt[1]
	AssertTrue(Debt["owner"] == Owner && Debt["port"] == Port)
	AssertEqual(true, Debt["terminate"])
	AssertEqual(1, World["timers"].Length, "a refused release arms its retry")
	AssertEqual(1, World["warnings"].Length)
	AssertContains(World["warnings"][1][2], "Retaining an exact curl process handle")
	AssertEqual(false, _LLM_CurlReleaseProcess(Owner, true, Port))
	AssertEqual(1, World["warnings"].Length, "one debt is announced once")
	Port["wait_process"] := (*) => 0
	AssertEqual(true, _LLM_CurlReleaseProcess(Owner, true, Port))
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)
	AssertEqual(0, Owner["cleanup_debt_id"])

	Unmarked := Map("handle", 9102)
	AssertEqual(false, _LLM_CurlReleaseProcess(Unmarked, false, _LCPC_Port(World, 0, false)))
	AssertEqual(false, _LLM_CurlCleanupDebt[Unmarked["cleanup_debt_id"]]["terminate"])

	; Another thread closes the handle while this attempt is being refused.
	Raced := _LCPC_Owner(), Before := _LLM_CurlCleanupDebt.Count
	Lose(*) {
		Raced["released"] := true
		return false
	}
	AssertEqual(true, _LLM_CurlReleaseProcess(Raced, false, Map("close_process", Lose)))
	AssertEqual(Before, _LLM_CurlCleanupDebt.Count, "a release won elsewhere leaves no debt")
	AssertEqual(0, A_IsCritical)
}
Test("curl process: a refused release is owed once and retried", _LRL_With.Bind(_LCPC_ReleaseWithDebt))

_LCPC_EntryRelease(World) {
	for Absent in [0, "", Map()]
		AssertEqual(true, _LLM_CurlReleaseEntryProcess(Absent), "a request without a process is released")
	Owner := _LCPC_Owner()
	AssertEqual(true, _LLM_CurlReleaseEntryProcess(Map("process_owner", Owner), true, _LCPC_Port(World)))
	AssertEqual("terminate,wait,close", _LRL_Joined(World["steps"]))
	AssertEqual(true, Owner["released"])
	AssertEqual(false, _LLM_CurlReleaseEntryProcess(Map("process_owner", _LCPC_Owner()), true,
		_LCPC_Port(World, 258)))
}
Test("curl process: a request entry releases its own process", _LRL_With.Bind(_LCPC_EntryRelease))




; ===============================================
; ===============================================
; ======= 6/ Exit ===============================
; ===============================================
; ===============================================

_LCPC_ExitObservation(World) {
	AssertEqual(true, _LLM_CurlProcessExited(0))
	Released := _LCPC_Owner(), Released["released"] := true
	AssertEqual(true, _LLM_CurlProcessExited(Released, _LCPC_Port(World, 258)), "a released process is over")
	AssertEqual(false, _LLM_CurlProcessExited(_LCPC_Owner(0), _LCPC_Port(World)), "no handle proves nothing")
	AssertEqual(false, _LLM_CurlProcessExited(Map(), _LCPC_Port(World)))
	AssertEqual(0, World["steps"].Length, "an absent handle is never waited on")
	for Row in [[0, true], [1, false], [258, false], [0xFFFFFFFF, false], [Error("controlled wait"), false]]
		AssertEqual(Row[2], _LLM_CurlProcessExited(Map("handle", 9101), _LCPC_Port(World, Row[1])),
			"only a signaled handle has exited")
	AssertEqual(5, World["steps"].Length)

	Tree := _LRL_TreeOwner(World)
	AssertEqual(false, _LLM_CurlProcessExited(Tree, _LCPC_Port(World)), "a tree ends with its completion")
	Tree.Delete("terminal")
	AssertEqual(false, _LLM_CurlProcessExited(Tree, _LCPC_Port(World)))
	_LLM_CurlTreeCompleted(Tree, 0)
	AssertEqual(true, _LLM_CurlProcessExited(Tree, _LCPC_Port(World, 258)))
	AssertEqual(5, World["steps"].Length)
	_LCPC_PatchKernel(World, Map("Kernel32\WaitForSingleObject", 0))
	try Exited := _LLM_CurlProcessExited(_LCPC_Owner())
	finally _LCPC_RestoreKernel()
	AssertEqual(true, Exited)
}
Test("curl process: only the exact handle or tree says that it ended", _LRL_With.Bind(_LCPC_ExitObservation))

_LCPC_ExitCodeRefused(Owner, Phrase) {
	_LRL_AssertRefused("Error", Phrase, _LLM_CurlProcessExitCode.Bind(Owner), "an exit code")
	AssertEqual(0, A_IsCritical, "a refusal gives the message pump back")
}

_LCPC_WriteExitCode(Code, HandleType, Handle, CodeType, CodeRef, *) {
	%CodeRef% := Code
	return 1
}

_LCPC_ExitCodes(World) {
	Released := _LCPC_Owner(), Released["released"] := true
	Busy := _LCPC_Owner(), Busy["releasing"] := true
	for Owner in [0, Released, Busy]
		_LCPC_ExitCodeRefused(Owner, "cannot provide a terminal exit receipt")
	Tree := _LRL_TreeOwner(World)
	_LCPC_ExitCodeRefused(Tree, "has not acknowledged exit")
	for Code in [0, 7, 259, -1] {
		_LLM_CurlTreeCompleted(Tree, Code)
		AssertEqual(Code, _LLM_CurlProcessExitCode(Tree))
	}
	for Code in ["7", ""] {
		_LLM_CurlTreeCompleted(Tree, Code)
		_LCPC_ExitCodeRefused(Tree, "process tree returned an invalid exit receipt")
	}
	Tree["terminal"] := Map()
	_LCPC_ExitCodeRefused(Tree, "process tree returned an invalid exit receipt")
	Tree["terminal"] := Map("exit", 28), Tree.Delete("released"), Tree.Delete("releasing")
	AssertEqual(28, _LLM_CurlProcessExitCode(Tree), "absent marks mean a live idle owner")

	Answers := Map("Kernel32\WaitForSingleObject", 0, "Kernel32\GetExitCodeProcess", _LCPC_WriteExitCode.Bind(259))
	_LCPC_PatchKernel(World, Answers)
	try {
		AssertEqual(259, _LLM_CurlProcessExitCode(_LCPC_Owner()), "259 is an exit code once the process ended")
		AssertEqual(9101, World["native"][2][2])
		Answers["Kernel32\GetExitCodeProcess"] := 0
		_LCPC_ExitCodeRefused(_LCPC_Owner(), "GetExitCodeProcess failed (Win32 ")
		Answers["Kernel32\WaitForSingleObject"] := 258
		_LCPC_ExitCodeRefused(_LCPC_Owner(), "has not acknowledged exit")
	} finally _LCPC_RestoreKernel()
}
Test("curl process: an exit code is read only from an ended process", _LRL_With.Bind(_LCPC_ExitCodes))

_LCPC_Clock() {
	Before := A_TickCount
	Observed := _LLM_CurlArtifactTick("ignored")
	AssertTrue(Before <= Observed && Observed <= A_TickCount, "the default clock is the native tick")
}
Test("curl process: requests are dated by the native tick", _LCPC_Clock)
