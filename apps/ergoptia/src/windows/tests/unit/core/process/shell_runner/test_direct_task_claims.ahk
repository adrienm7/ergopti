; tests/unit/core/process/shell_runner/test_direct_task_claims.ahk

; ==============================================================================
; MODULE: Direct Task Claim Tests
; DESCRIPTION:
; The end of a child started without a job, from both sides: its result, taken
; once by one reader, and its handles and folder, given back once. An end that
; stops halfway is taken up again; one that is over is left in peace.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_direct_task_steps.ahk

_SRA_Test(Name, Fn) => Test("direct task claim: " . Name, () => ScriptedProcesses_With(Fn))

; The end of a task without a child, ready to give its result.
_SRA_Claim(OnDone := 0) {
	State := _SRS_State(OnDone)
	_SR_LegacyPublishStart(State, 4242)
	return _SR_LegacyClaimCompletion(State["TaskId"], State)
}





; =============================
; =============================
; ======= 1/ The reader =======
; =============================
; =============================

_SRA_Reader(World) {
	Reader := (*) => 0
	Take(Claim) {
		Given := "old"
		Taken := _SR_CompletionClaimCallback(Claim, &Given)
		return Taken . " " . (Given == Reader ? "reader" : Given)
	}
	Claim := _SRA_Claim(Reader)
	AssertEqual("0 0", Take(Claim), "a task that is not over has no result to give")
	AssertEqual("0 0", Take(0))
	Claim["Finished"] := true
	AssertEqual("0 0", _SRS_Read(Claim["CallbackToken"], "Detached", "DispatchClaimed"))
	for Reason in ["Detached", "DispatchClaimed"] {
		Claim["CallbackToken"][Reason] := true
		AssertEqual("0 0", Take(Claim), Reason . ": its reader is not called")
		Claim["CallbackToken"][Reason] := false
	}
	AssertEqual("1 reader", Take(Claim))
	AssertEqual("0 1", _SRS_Read(Claim["CallbackToken"], "Callback", "DispatchClaimed"), "the reader is let go once called")
	AssertEqual("0 0", Take(Claim), "a result is given once")
	Claim := _SRA_Claim()
	Claim["Finished"] := true
	AssertEqual("0 0", Take(Claim))
	AssertEqual("1 0", _SRS_Read(Claim["CallbackToken"], "Detached", "DispatchClaimed"), "without a reader the result is dropped")
}
_SRA_Test("a result has one reader, once", _SRA_Reader)

_SRA_Dispatch(World) {
	Results := []
	Waiting(OnDone := (Code, *) => Results.Push(Code)) {
		Claim := _SRA_Claim(OnDone)
		Claim["Finished"] := true, Claim["CompletionResult"] := [7, "", ""]
		_SR_PendingCallbacks[ObjPtr(Claim)] := Claim
		return Claim
	}
	Claim := Waiting()
	Was := A_IsSuspended
	Suspend(true)
	try
		AssertEqual(false, _SR_CompletionDispatch(Claim), "nothing is given during a pause")
	finally
		Suspend(Was)
	AssertEqual("0 1", Results.Length . " " . _SR_PendingCallbacks.Count)
	AssertEqual(true, _SR_CompletionDispatch(Claim))
	AssertEqual("7 0", Results[1] . " " . _SR_PendingCallbacks.Count)
	AssertEqual(false, _SR_CompletionDispatch(Claim))
	Claim := Waiting(0)
	AssertEqual(false, _SR_CompletionDispatch(Claim))
	AssertEqual("0 0", _SR_PendingCallbacks.Count . " " . Claim["CompletionResult"], "a result nobody reads does not wait")
	for Reason in ["Detached", "DispatchClaimed"] {
		Claim := Waiting()
		Claim["CallbackToken"][Reason] := true
		AssertEqual(false, _SR_CompletionDispatch(Claim))
		AssertEqual("1 0", Results.Length . " " . _SR_PendingCallbacks.Count, Reason . ": nor does one given up")
	}
}
_SRA_Test("a waiting result is given once or dropped", _SRA_Dispatch)

; The timer that would give the result again runs before the task is over.
_SRA_NotYet(World) {
	Results := [], Early := "none"
	Claim := _SRA_Claim((Code, *) => Results.Push(Code))
	Meanwhile(*) {
		_SR_CompletionDrain()
		Early := Results.Length . " " . _SR_PendingCallbacks.Count
	}
	AssertEqual(true, UpdaterDoubles_With([[SetTimer, Meanwhile]], () => _SR_LegacyFinishCompletion(Claim, 7)))
	AssertEqual("0 1", Early, "a task still busy gives nothing")
	AssertEqual("7", _SRQ_Joined(Results), "its result comes once")
}
_SRA_Test("a result waits for the end of its task", _SRA_NotYet)

_SRA_Unnamed(World) {
	Results := [], Measured := 0
	Claim := _SRA_Claim((Code, Output, Errors) => Results.Push(Code . "/" . Output . "/" . Errors))
	Log := _SRS_Log(() => UpdaterDoubles_With([[PhaseStats_AddMs, (*) => Measured += 1]], () => _SR_LegacyFinishCompletion(Claim, 3)))
	AssertEqual("", Log, "a task without a file has nothing to read")
	AssertEqual("3//", Results[1])
	AssertEqual(0, Measured, "nor a program to measure")
}
_SRA_Test("a task without a file or a program ends in silence", _SRA_Unnamed)





; ==================================
; ==================================
; ======= 2/ The other start =======
; ==================================
; ==================================

_SRA_WhileReading(World) {
	Task := _SRS_Started()
	World.Exited := true
	Path := World.Created[1].Capture
	Seen := "none"
	Next := ShellRunner_Spawn("C:\tools\other.exe", [])
	Read(*) {
		Seen := Next.start() . " " . (FileExist(Path) != "" ? "kept" : "gone")
		return "text"
	}
	AssertEqual("", _SRS_Log(() => UpdaterDoubles_With([[FileRead, Read]], _SR_Poll)))
	AssertEqual("1 kept", Seen, "another task starts, and leaves the file being read alone")
	AssertEqual("0/text/", Task.Results[1])
	AssertEqual(true, Next.terminate())
	AssertEqual(0, World.Held())
}
_SRA_Test("another task starts while a result is read", _SRA_WhileReading)

_SRA_BeforeReading(World) {
	Task := _SRS_Started()
	FileAppend("text", World.Created[1].Capture)
	World.Exited := true
	Claim := _SR_LegacyObserveCompletion(Task.Id, Task.State)
	Next := ShellRunner_Spawn("C:\tools\other.exe", [])
	AssertEqual("", _SRS_Log(() => AssertEqual(true, Next.start(), "a result to come stops nobody")))
	AssertTrue(FileExist(World.Created[1].Capture) != "", "what is still to be read is kept")
	AssertEqual(true, _SR_LegacyFinishCompletion(Claim, 0))
	AssertEqual("0/text/", Task.Results[1])
	AssertEqual(true, Next.terminate())
	; Its handle is asked back before its result, and refused once.
	Task := _SRS_Started()
	World.Exited := true
	Claim := _SR_LegacyObserveCompletion(Task.Id, Task.State)
	World.Refuse("close process", 6)
	_SRS_Log(() => AssertEqual(false, _SR_LegacyReleaseProcess(Claim)))
	World.Accept("close process")
	World.Calls := []
	_SR_LegacyDrainReleases()
	AssertEqual("close process", World.Asked, "a handle is tried again before the result is read")
	AssertEqual(true, _SR_LegacyFinishCompletion(Claim, 0))
	AssertEqual("1 0", Task.Results.Length . " " . World.Held())
}
_SRA_Test("another task starts before a result is read", _SRA_BeforeReading)





; ==================================
; ==================================
; ======= 3/ The giving back =======
; ==================================
; ==================================

_SRA_NotCreated(World) {
	World.CreateError := "no such program"
	Log := _SRS_Log(() => AssertEqual(false, ShellRunner_Spawn("C:\a.exe", []).start()))
	AssertEqual("[ERROR] spawn.start() failed for 'C:\a.exe': no such program`n", Log, "a child that never was is not ended")
	AssertEqual("", World.Periods(_SR_Poll), "and nobody comes back for it")
	World.CreateError := ""
	World.Refuse("resume thread", 8)
	_SRS_Log(() => AssertEqual(false, ShellRunner_Spawn("C:\a.exe", []).start()))
	AssertEqual("0 ", World.Held() . " " . World.Periods(_SR_Poll), "nor for one that is gone")
	World.ObeysEnd := false
	_SRS_Log(() => AssertEqual(false, ShellRunner_Spawn("C:\a.exe", []).start()))
	AssertEqual("1 100", World.Held() . " " . World.Periods(_SR_Poll), "one that resists is come back for")
	World.Exited := true
	_SR_Poll()
	AssertEqual(0, World.Held())
}
_SRA_Test("only a child that is left is come back for", _SRA_NotCreated)

_SRA_Nested(World) {
	Task := _SRS_Started()
	Claim := _SR_LegacyClaimTerminate(Task.State)
	World.ObeysEnd := false
	Asked := 0, Nested := "none"
	End(Id) {
		if ++Asked == 1
			Nested := _SR_LegacyTerminateClaim(Claim, false, End, End)
		return 1
	}
	AssertEqual(false, _SR_LegacyTerminateClaim(Claim, false, End, End))
	AssertEqual("0 1", Nested . " " . Asked, "an end under way is not doubled")
	World.Exited := true
	_SR_Poll()
	AssertEqual(true, _SR_LegacyTerminateClaim(Claim, false, End, End))
	AssertEqual("0 0 1", _SRS_Read(Claim, "TreeKillFn", "DirectKillFn", "TeardownComplete"), "nothing is left of how it was ended")
	AssertEqual("1 0", Asked . " " . World.Held())
	; An end that is over is not begun again.
	AssertEqual(0, NativeRecord_Of(Map("Kernel32\RemoveDirectoryW", 1), () => _SR_LegacyTerminateClaim(Claim, true)).Length)
}
_SRA_Test("an end is made once", _SRA_Nested)

_SRA_Known(World) {
	; A child known by its number alone, that nobody may end.
	State := _SRS_State((*) => 0)
	_SR_LegacyClaimTerminate(State)
	Claim := _SR_LegacyPublishStart(State, 4242)["Claim"]
	AssertEqual(0, World.Held())
	AssertContains(_SRS_Log(() => AssertEqual(false, _SR_LegacyTerminateClaim(Claim, true))), "lost its process capability")
	AssertEqual(1, World.Held(), "it stays known")
	; A result about to be read is given up by the end of its task.
	_SR_LegacyReleaseOwners.Clear()
	Task := _SRS_Started()
	World.Exited := true
	Claim := _SR_LegacyObserveCompletion(Task.Id, Task.State)
	AssertEqual(0, Claim["CallbackToken"]["Detached"])
	AssertEqual(true, _SR_LegacyTerminateClaim(Claim, true))
	AssertEqual("1 0", _SRS_Read(Claim["CallbackToken"], "Detached", "Callback"))
	AssertEqual(0, World.Held())
}
_SRA_Test("what is ended stays known until it is given back", _SRA_Known)

_SRA_ByHand(World) {
	Task := _SRS_Started()
	End(Kind, Handle, Rest*) {
		World.Exited := true
		return 1
	}
	Calls := NativeRecord_Of(Map("Kernel32\TerminateProcess", End), () => AssertEqual(true, Task.Handle.terminate()))
	AssertEqual("TerminateProcess Ptr " . ScriptedProcesses.PROCESS . " UInt 1 Int", _SRQ_Joined(Calls))
	; A refusal without a word adds nothing to the log.
	Task := _SRS_Started()
	Claim := _SR_LegacyClaimTerminate(Task.State)
	Silent(*) {
		throw Error("")
	}
	AssertEqual("", _SRS_Log(() => AssertEqual(false, _SR_LegacyTerminateClaim(Claim, false, Silent))))
	World.Exited := true
	_SR_Poll()
	AssertEqual(0, World.Held())
}
_SRA_Test("a child is ended by its handle, with the code of an end", _SRA_ByHand)

_SRA_FolderFirst(World) {
	Task := _SRS_Started()
	World.Exited := true
	World.Calls := []
	Refuse(Code) => NativeCalls_With([["Kernel32\RemoveDirectoryW", NativeCalls_Refusal(Code)]], () => _SRS_Log(() => AssertEqual(false, Task.Handle.terminate())))
	AssertContains(Refuse(5), "retains capture cleanup debt: RemoveDirectoryW failed (Win32 5).")
	AssertEqual("wait process", World.Asked, "its handle is kept while its folder is refused")
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual("close process", World.Asked)
}
_SRA_Test("a task keeps its handle until its folder is gone", _SRA_FolderFirst)

; The timer of the runner refuses to be armed the first Times it is asked.
_SRA_Finish(World, Claim, Times) {
	global _SR_PollRunning
	Asked := 0
	Arm(Fn, Period) {
		if ++Asked <= Times
			throw Error("no timer")
	}
	_SR_PollRunning := false
	_SRS_Log(() => UpdaterDoubles_With([[SetTimer, Arm]], () => _SR_LegacyFinishCompletion(Claim, 0)))
	return _SR_PollRunning . " " . Asked
}

_SRA_Armed(World) {
	Task := _SRS_Started()
	World.Exited := true
	World.Refuse("close process", 6)
	AssertEqual("1 3", _SRA_Finish(World, _SR_LegacyObserveCompletion(Task.Id, Task.State), 2), "a handle left open is come back for in the end")
	World.Accept("close process")
	_SR_Poll()
	AssertEqual("0 1", World.Held() . " " . Task.Results.Length)
	Task := _SRS_Started()
	World.Exited := true
	AssertEqual("0 1", _SRA_Finish(World, _SR_LegacyObserveCompletion(Task.Id, Task.State), 1), "nothing left, nobody comes back")
	AssertEqual("0 1", World.Held() . " " . Task.Results.Length)
}
_SRA_Test("the runner comes back only for what is left", _SRA_Armed)

_SRA_Created(World) {
	State := _SRS_State()
	Native := _SR_LegacyCreateDirect("C:\a.exe", "x", "", State)
	AssertTrue(Native == State["Native"], "the task and its starter hold the same child")
	AssertEqual(ScriptedProcesses.ID . " 0", _SRS_Read(Native, "Pid", "ThreadHandle"))
	AssertEqual(ScriptedProcesses.ID, State["Pid"])
}
_SRA_Test("a created child belongs to its task", _SRA_Created)
