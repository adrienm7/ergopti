; tests/unit/core/process/shell_runner/test_tail_launch.ahk

; ==============================================================================
; MODULE: Failed Launch Receipt Tests
; DESCRIPTION:
; What is left of a child whose launch failed half-way: its number, its code and
; its handles go to the task that asked for it, whatever the receiver answers,
; and every request made of Windows on the way is exact.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\native_record.ahk
#Include %A_LineFile%\..\test_native_launch.ahk

_SRTL_Test(Name, Fn) => Test("failed launch: " . Name, () => ScriptedProcesses_With(Fn, true))

; A task about to start and the receipt of its failure.
_SRTL_Carrier(AdoptFn := unset) {
	State := _SRN_NewState()
	State["Starting"] := true
	return _SR_TreeCreationFailureCarrier(State, AdoptFn?)
}

; Launches with this receipt a child that cannot join its job.
_SRTL_Fail(World, Carrier) {
	World.Refuse("give process to job")
	return _PLCH_Refusal(() => _SR_TreeCreateSuspended(A_ComSpec, "x", "", true, PLC_CreateProcessWithInheritedHandles,
		_SR_TreeCloseLaunchStream, Carrier))
}





; ===============================
; ===============================
; ======= 1/ The Requests =======
; ===============================
; ===============================

_SRTL_Requests(World) {
	Templates := [], Closed := [], Extra := 0
	Open(Args*) => (Templates.Push(Args[13] . " " . Args[14] . " " . Args[15]), World.Open(Args))
	Close(Args*) => (Closed.Push(Args[1] . " " . (World.Known(Args[2]) == "" ? Args[2] : World.Known(Args[2])) . " " . Args[3]), 1)
	Limit(Args*) {
		loop Args[8] // 4
			if A_Index != 5
				Extra += NumGet(Args[6], (A_Index - 1) * 4, "UInt")
		return 1
	}
	With(Fn) => (Closed := [], NativeCalls_With([["Kernel32\CreateFileW", Open], ["Kernel32\CloseHandle", Close], ["Kernel32\SetInformationJobObject", Limit]], Fn))
	With(() => _SR_TreeCreateSuspended(A_ComSpec, "x", ""))
	AssertEqual("Ptr 0 Ptr|Ptr 0 Ptr", Templates[1] . "|" . Templates[2], "no other file lends its attributes")
	AssertEqual(0, Extra, "the job has no other limit")
	AssertEqual("Ptr input Int|Ptr output Int", Closed[1] . "|" . Closed[2])
	AssertEqual(2, Closed.Length, "each stream is closed once")
	World.Refuse("open input")
	With(() => _PLCH_Refusal(() => _SR_TreeCreateSuspended(A_ComSpec, "x", "")))
	AssertEqual("Ptr job Int", Closed[1], "a stream that did not open is not closed")
	AssertEqual(1, Closed.Length)
	World.Accept("open input"), World.Refuse("open output")
	With(() => _PLCH_Refusal(() => _SR_TreeCreateSuspended(A_ComSpec, "x", "")))
	AssertEqual("2 Ptr input Int", Closed.Length . " " . Closed[1])
}
_SRTL_Test("each stream is opened and closed once", _SRTL_Requests)

; 0x20002 names the list of handles a child receives.
_SRTL_HandleList(World) {
	Sized := 0, Code := 122, Bytes := 48
	Size(ListType, List, T1, Count, T2, Flags, T3, &Needed, *) {
		if List
			return 1
		Needed := Bytes, A_LastError := Code
		return Sized
	}
	Asked(Update := 1) => NativeRecord_Of(Map("Kernel32\InitializeProcThreadAttributeList", Size, "Kernel32\UpdateProcThreadAttribute", Update,
		"Kernel32\DeleteProcThreadAttributeList", 0), () => _PLCH_Refusal(() => Asked.List := _SR_NewInheritedHandleList([5, 6])))
	Calls := Asked()
	AssertEqual("nothing", Calls.Result)
	List := Asked.List["List"].Ptr, Values := Asked.List["Values"]
	AssertEqual("InitializeProcThreadAttributeList Ptr 0 UInt 1 UInt 0 UPtr* & Int", Calls[1])
	AssertEqual("InitializeProcThreadAttributeList Ptr " . List . " UInt 1 UInt 0 UPtr* & Int", Calls[2])
	AssertEqual("UpdateProcThreadAttribute Ptr " . List . " UInt 0 UPtr 131074 Ptr " . Values.Ptr . " UPtr " . 2 * A_PtrSize . " Ptr 0 Ptr 0 Int", Calls[3])
	AssertEqual("5 6", NumGet(Values, "Ptr") . " " . NumGet(Values, A_PtrSize, "Ptr"))
	Calls := Asked(NativeCalls_Refusal(8))
	AssertContains(Calls.Result, "(Win32 8)")
	AssertEqual(1, RegExMatch(Calls[4], "^DeleteProcThreadAttributeList Ptr \d+$"), Calls[4])
	Unsized := "Error: InitializeProcThreadAttributeList could not size the handle list (Win32 "
	Bytes := 1
	AssertEqual("nothing", Asked().Result)
	Bytes := 0
	AssertEqual(Unsized . "122).", Asked().Result)
	Bytes := 48, Code := 5
	AssertEqual(Unsized . "5).", Asked().Result, "another refusal is not a size")
	Code := 122, Sized := 1
	AssertEqual(Unsized . "122).", Asked().Result)
}
_SRTL_Test("a list of handles is asked for exactly", _SRTL_HandleList)

; The child never wrote its file: saying that it cannot be read hides the reason.
_SRTL_OneReason(World) {
	Start() {
		Results := []
		Handle := ShellRunner_SpawnTreeOwned("no_such_program_of_these_tests.exe", ["x"], (*) => Results.Push(1))
		AssertEqual(false, Handle.start())
		AssertEqual(0, Results.Length)
	}
	AssertEqual("[ERROR] tree-owned spawn.start() failed for 'no_such_program_of_these_tests.exe': SearchPathW could not resolve executable "
		. "'no_such_program_of_these_tests.exe'.`n", _SRN_Log(Start))
	AssertEqual(0, World.Held())
	World.Refuse("give process to job")
	World.ObeysEnd := false, World.Exited := true
	Log := _SRN_Log(() => ShellRunner_SpawnTreeOwned(A_ComSpec, ["x"]).start())
	AssertEqual("[ERROR] tree-owned spawn.start() failed for '" . A_ComSpec . "': AssignProcessToJobObject failed (Win32 5).`n", Log)
}
_SRTL_Test("a launch that fails says its one reason (shell-launch-one-reason)", _SRTL_OneReason)

_SRTL_Observed(World) {
	Seen := (Fn) => NativeRecord_Of(Map("Kernel32\WaitForSingleObject", 258), Fn)
	Text := "former", Code := 9
	AssertEqual("WaitForSingleObject Ptr 70 UInt 0 UInt", Seen(() => _SR_TreeProcessHasExited(70, &Text))[1], "a look never waits")
	AssertEqual("", Text, "a former failure is not said again")
	Refused(Name, Fn) => NativeCalls_With([["Kernel32\" . Name, NativeCalls_Refusal(5)]], Fn)
	Text := "former"
	AssertEqual(false, Refused("GetExitCodeProcess", () => _SR_TreeReadExitCode(70, &Code, &Text)))
	AssertEqual("0 GetExitCodeProcess failed (Win32 5).", Code . " " . Text, "no code is invented")
	NativeCalls_With([["Kernel32\GetExitCodeProcess", (*) => 1]], () => _SR_TreeReadExitCode(70, &Code, &Text))
	AssertEqual("", Text)
	AssertEqual(-1, Refused("QueryInformationJobObject", () => _SR_TreeActiveProcessCount(70, &Text)))
	Raise(*) {
		throw Error("gone")
	}
	AssertEqual(-1, NativeCalls_With([["Kernel32\QueryInformationJobObject", Raise]], () => _SR_TreeActiveProcessCount(70, &Text)))
	AssertEqual("QueryInformationJobObject threw: gone", Text)
	NativeCalls_With([["Kernel32\QueryInformationJobObject", (*) => 1]], () => _SR_TreeActiveProcessCount(70, &Text))
	AssertEqual("", Text)
}
_SRTL_Test("a look at a child tells its own failure only", _SRTL_Observed)





; ==============================
; ==============================
; ======= 2/ The Receipt =======
; ==============================
; ==============================

_SRTL_Receipt(World) {
	Adopted := []
	Carrier := _SRTL_Carrier((Given) => (Adopted.Push(Given), 1))
	Claim := Carrier["Claim"], State := Carrier["State"]
	AssertEqual("0 0 0", Claim["Pid"] . " " . Carrier["AdoptionFailed"] . " " . Carrier["Published"])
	AssertEqual(ObjPtr(Carrier), ObjPtr(State["CreationFailureCarrier"]), "the task knows where its failure will be told")
	World.ObeysEnd := false, World.Exited := true, World.Code := 7
	AssertEqual("Error: AssignProcessToJobObject failed (Win32 5).", _SRTL_Fail(World, Carrier))
	AssertTrue(Adopted.Length == 1 && Adopted[1] == Carrier)
	AssertEqual(ScriptedProcesses.ID . " 7 0", Claim["Pid"] . " " . Claim["ExitCode"] . " " . Carrier["AdoptionFailed"])
	AssertEqual(ObjPtr(Claim), ObjPtr(State["TerminalClaim"]))
	AssertEqual("1 1 0 0 0", State["TerminalClaimed"] . " " . State["FinalizationPending"] . " " . State["Starting"] . " "
		. State["PendingTerminationCallback"] . " " . State["OnDone"], "the task cannot start again")
	Before := _SRTL_Carrier()
	World.Refuse("make job")
	_SRTL_Fail(World, Before)
	AssertEqual(0, Before["Claim"]["Pid"], "a child that was never made has no number")
}
_SRTL_Test("the task receives its child", _SRTL_Receipt)

_SRTL_Answers(World) {
	Raise(*) {
		throw Error("private")
	}
	Rival(Given) {
		Given["State"]["TerminalClaimed"] := true
		Given["State"]["TerminalClaim"] := Map()
		return 1
	}
	World.ObeysEnd := false, World.Exited := true
	for Answer in [[(*) => 1, false], [(*) => 2, true], [(*) => 0, true], [(*) => "1", true], [(*) => "", true], [Raise, true], [Rival, true]] {
		Carrier := _SRTL_Carrier(Answer[1])
		_SRTL_Fail(World, Carrier)
		AssertEqual(Answer[2], Carrier["AdoptionFailed"], "answer " . A_Index)
		if A_Index != 7
			AssertEqual(ObjPtr(Carrier["Claim"]), ObjPtr(Carrier["State"]["TerminalClaim"]), "the child is owned whatever was answered")
	}
}
_SRTL_Test("a receiver that refuses does not lose the child", _SRTL_Answers)

_SRTL_Callback(World) {
	Later := (*) => 0
	Carrier := _SRTL_Carrier()
	State := Carrier["State"], State["PendingTerminationCallback"] := Later, State["OnDone"] := Later, Carrier["Published"] := true
	_SR_TreeAttachCreationFailure(Carrier)
	AssertEqual(ObjPtr(Later), ObjPtr(Carrier["Claim"]["CallbackToken"]["Callback"]), "who asked for the end is told")
	AssertEqual("0 0", State["PendingTerminationCallback"] . " " . State["OnDone"], "once")
	Carrier := _SRTL_Carrier(), Carrier["Published"] := true
	_SR_TreeAttachCreationFailure(Carrier)
	AssertEqual(0, Carrier["Claim"]["CallbackToken"]["Callback"])
}
_SRTL_Test("who asked for the end is told of it", _SRTL_Callback)

_SRTL_Invalid(World) {
	Invalid := "TypeError: Invalid creation failure capsule"
	for Bad in [5, "x", Map(), [], 1.5]
		AssertEqual(Invalid, _PLCH_Refusal(_SR_TreeCreateSuspended.Bind(A_ComSpec, "x", "", true, PLC_CreateProcessWithInheritedHandles, _SR_TreeCloseLaunchStream, Bad)))
	AssertEqual("", World.Asked, "nothing is started without a receipt")
	for Key in ["State", "Claim", "AdoptFn", "Published"] {
		Carrier := _SRTL_Carrier()
		Carrier.Delete(Key)
		AssertEqual(Invalid, _PLCH_Refusal(_SR_TreeValidateCreationFailureCarrier.Bind(Carrier)), "without " . Key)
		if Key != "Published" {
			Carrier[Key] := 5
			AssertEqual(Invalid, _PLCH_Refusal(_SR_TreeValidateCreationFailureCarrier.Bind(Carrier)), "a wrong " . Key)
		}
	}
	Break_(Holder, Key, Value) {
		Carrier := _SRTL_Carrier()
		Carrier[Holder][Key] := Value
		AssertEqual("Error: Creation failure capsule cannot borrow native ownership",
			_PLCH_Refusal(() => _SR_TreeValidateCreationFailureCarrier(Carrier)), Holder . " " . Key)
	}
	Break_("State", "TerminalClaimed", true)
	Break_("Claim", "OwnerState", Map())
	Break_("Claim", "ClaimIdentity", 1)
	for Key in ["ProcessHandle", "ThreadHandle", "JobHandle"]
		Break_("Claim", Key, 1)
}
_SRTL_Test("a receipt that names no task is refused", _SRTL_Invalid)





; =======================================
; =======================================
; ======= 3/ The End Of The Child =======
; =======================================
; =======================================

_SRTL_Running(World) {
	Carrier := _SRTL_Carrier()
	World.ObeysEnd := false
	_SRTL_Fail(World, Carrier)
	AssertEqual(0, InStr(World.Asked, "code process"), "a child that still runs has no code to read")
	AssertEqual(1, World.Held())
	World.Exited := true, World.Code := 7
	_SR_TreePoll()
	AssertEqual("0 7", World.Held() . " " . Carrier["Claim"]["ExitCode"])
}
_SRTL_Test("a child that still runs has no code", _SRTL_Running)

_SRTL_ThreadLeft(World) {
	Carrier := _SRTL_Carrier()
	World.ObeysEnd := false, World.Exited := true, World.Code := 7
	World.Refuse("close thread")
	Log := _SRN_Log(() => _SRTL_Fail(World, Carrier))
	AssertContains(Log, "native teardown diagnostic: CloseHandle(thread) failed (Win32 5).")
	AssertEqual("1 7", World.Held() . " " . Carrier["Claim"]["ExitCode"])
	World.Accept("close thread")
	Held := []
	UpdaterDoubles_With([[_SR_TreeEnsurePoller, (*) => Held.Push(A_IsCritical)]], () => (World.Refuse("close thread"), _SR_TreePoll()))
	AssertTrue(Held.Length == 1 && Held[1] != 0, "what is left is watched before anything else runs")
	World.Accept("close thread")
	_SR_TreePoll()
	AssertEqual("0 7", World.Held() . " " . Carrier["Claim"]["ExitCode"], "the child's own code survives the retries")
}
_SRTL_Test("a thread left open is closed later and changes nothing", _SRTL_ThreadLeft)

_SRTL_EndRequest(World) {
	World.ObeysEnd := false, World.Exited := true
	Asked := []
	End(Args*) => (Asked.Push(Args[1] . " " . Args[3] . " " . Args[4] . " " . Args[5]), 1)
	NativeCalls_With([["Kernel32\TerminateProcess", End]], () => _SRTL_Fail(World, _SRTL_Carrier()))
	AssertEqual("Ptr UInt 1 Int", Asked[1])
}
_SRTL_Test("a child outside of its job is ended as a failure", _SRTL_EndRequest)
