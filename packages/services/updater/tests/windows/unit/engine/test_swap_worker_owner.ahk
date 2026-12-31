; tests/unit/updater/engine/test_swap_worker_owner.ahk

; ==============================================================================
; MODULE: Swap Worker Ownership Tests
; DESCRIPTION:
; The process that replaces the executable once the driver has left: how it is
; started, what it is told, and how every native handle of it is closed exactly
; once whatever fails. A handle closed twice could close another program's; one
; never closed keeps the old executable locked.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/swap_process.ahk





; ===================================
; ===================================
; ======= 1/ The command line =======
; ===================================
; ===================================

; Splits a command line as Windows does for the started program.
_TSWO_Split(Line) {
	Count := 0
	List := DllCall("shell32\CommandLineToArgvW", "WStr", Line, "Int*", &Count, "Ptr")
	Words := []
	loop Count
		Words.Push(StrGet(NumGet(List, (A_Index - 1) * A_PtrSize, "Ptr"), "UTF-16"))
	DllCall("LocalFree", "Ptr", List)
	return Words
}

_TSWO_Quoting() {
	for Text in ["plain", "C:\Users\Jo Doe\App.exe", "C:\ends\", "C:\ends twice\\", 'a "word"', 'a\"b', 'a\\"b', "\\server\x y", "", 42] {
		Words := _TSWO_Split("program " . _Updater_QuoteCreateProcessArg(Text) . " after")
		AssertEqual(3, Words.Length, "one argument stays one: " . Text)
		AssertEqual(Text . "", Words[2])
		AssertEqual("after", Words[3], "the next argument is not swallowed: " . Text)
	}
}
Test("updater swap: a path with spaces, quotes or final backslashes stays one argument", _TSWO_Quoting)

_TSWO_Started() {
	Asked := []
	; Every event is signaled below: 50 ms later the driver itself would read them as a
	; worker that answered, and leave, which ended the run on a busy host.
	SwapStand_With(Check, [[_Updater_ArmSwapHandshakePoll, (Id) => Asked.Push(Id)]])
	Check(Install, Stand) {
		global _UpdaterExitIntent, _UpdaterExitInvocation, UPDATER_SWAP_PROBATION_MS, UPDATER_SWAP_BOOT_READY_TIMEOUT_MS
		global UPDATER_SWAP_RESTORE_ATTEMPTS, UPDATER_SWAP_RESTORE_RETRY_MS
		_UpdaterExitIntent := Map("Owner", 0), _UpdaterExitInvocation := Map("Owner", 0)
		Log := UpdaterLog_Of(() => SwapStand_Started(Install))
		Owner := _UpdaterSwapOwner
		AssertContains(Log, "[INFO] [Updater] Swap worker transaction " . Owner["Id"] . " launched; awaiting readiness")
		AssertEqual(1, Asked.Length, "the worker's answer is waited for")
		AssertEqual(Owner["Id"], Asked[1])
		AssertFalse(IsObject(_UpdaterExitIntent) || IsObject(_UpdaterExitInvocation), "an older exit has no part in this swap")
		AssertEqual(0x08000004, Stand.Flags, "no console appears and nothing runs before it is owned")
		Words := _TSWO_Split(Stand.Command)
		AssertEqual(Stand.Program, Words[1])
		AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Stand.Program)
		AssertEqual("-NoProfile -NonInteractive", Words[2] . " " . Words[3], "nothing of the user's runs, nothing asks")
		File := 0
		for Index, Word in Words
			if Word == "-File"
				File := Index
		Given := []
		loop Words.Length - File
			Given.Push(Words[File + A_Index])
		Wanted := [Install.Folder . "\swap.ps1", Owner["ReadyName"], Owner["CommitName"], Owner["AckName"], Owner["FinalExitName"], 0,
			Install.Folder . "\new.exe", Install.Folder . "\App.exe", UPDATER_SWAP_PROBATION_MS, UPDATER_SWAP_BOOT_READY_TIMEOUT_MS,
			UPDATER_SWAP_RESTORE_ATTEMPTS, UPDATER_SWAP_RESTORE_RETRY_MS, Install.Folder . "\swap.ps1.log",
			10, 500, "d1"]
		AssertEqual(Wanted.Length, Given.Length)
		for Index, Value in Wanted
			if Index != 6
				AssertEqual(Value . "", Given[Index], "argument " . Index)
		AssertTrue(Integer(Given[6]) > 0, "the worker waits for this very process to end")
		Seen := Map()
		for Role in ["Ready", "Commit", "Ack", "FinalExit"] {
			AssertTrue(RegExMatch(Owner[Role . "Name"], "^Local\\[A-Za-z]+_" . ProcessExist() . "_" . Owner["Id"] . "_\d+_" . Role . "$"),
				"the event belongs to this session, driver and update")
			AssertFalse(Seen.Has(Owner[Role . "Name"]))
			Seen[Owner[Role . "Name"]] := true
			AssertTrue(PLC_SignalNamedEvent(Owner[Role . "Name"]), "the worker can open " . Role)
			AssertEqual(0, PLC_WaitHandle(Owner[Role . "Handle"], 0))
		}
		AssertEqual(Stand.Process, Owner["ProcessHandle"])
		AssertEqual("AwaitReady " . _UpdaterSelfUpdateEpoch, Owner["Phase"] . " " . Owner["Epoch"])
		AssertTrue(A_TickCount - Owner["PhaseStartedTick"] < 60000)
		AssertEqual(1, Stand.Resumed.Length)
		AssertEqual(Stand.Thread, Stand.Resumed[1])
		AssertFalse(SwapStand_Open(Stand.Thread), "the thread handle has no use once it runs")
		AssertEqual(0, Owner["ThreadHandle"] + Owner["ParentHandle"])
		Handles := [Owner["ProcessHandle"], Owner["ReadyHandle"], Owner["CommitHandle"], Owner["AckHandle"], Owner["FinalExitHandle"]]
		AssertTrue(_Updater_CloseSwapOwner(Owner, true))
		AssertEqual(1, Stand.Ended.Length, "the worker is ended once")
		for Name in ["Process", "Thread", "Parent", "Ready", "Commit", "Ack", "FinalExit"]
			AssertEqual(0, Owner[Name . "Handle"], Name . ": Windows may give its number to another object")
		for Handle in Handles
			AssertFalse(SwapStand_Open(Handle), "handle " . A_Index . " is closed")
		AssertTrue(_Updater_CloseSwapOwner(Owner, true), "closing again closes nothing")
		AssertEqual(1, Stand.Ended.Length)
	}
}
Test("updater swap: the worker is started suspended, with its files, events and delays", _TSWO_Started)

; How long the worker waits and tries: what a slow computer is given.
_TSWO_Delays() {
	global UPDATER_SWAP_READY_TIMEOUT_MS, UPDATER_SWAP_ACK_TIMEOUT_MS, UPDATER_SWAP_PROBATION_MS
	global UPDATER_SWAP_BOOT_READY_TIMEOUT_MS, UPDATER_SWAP_RESTORE_ATTEMPTS, UPDATER_SWAP_RESTORE_RETRY_MS
	global UPDATER_SWAP_EXIT_RETRY_MS, UPDATER_SWAP_MAX_EXIT_RETRIES, UPDATER_SWAP_HANDSHAKE_POLL_MS
	global UPDATER_RECOVERY_HANDOFF_RETRY_MS, UPDATER_RECOVERY_CLEANUP_INITIAL_MS, UPDATER_SWAP_CLEANUP_RETRY_MS, UPDATER_STAGING_ENV_MAX_CHARS
	AssertEqual("10000 10000", UPDATER_SWAP_READY_TIMEOUT_MS . " " . UPDATER_SWAP_ACK_TIMEOUT_MS, "ten seconds to answer")
	AssertEqual("60000 750", UPDATER_SWAP_BOOT_READY_TIMEOUT_MS . " " . UPDATER_SWAP_PROBATION_MS, "a minute to start the new version")
	AssertEqual("3 100", UPDATER_SWAP_RESTORE_ATTEMPTS . " " . UPDATER_SWAP_RESTORE_RETRY_MS, "three tries to restore the old one")
	Swap := UpdateExecutableSwapData()
	AssertEqual("10 500", Swap["replace_attempts"] . " " . Swap["replace_retry_ms"], "under five seconds for a scan to end")
	AssertEqual("50 100", UPDATER_SWAP_MAX_EXIT_RETRIES . " " . UPDATER_SWAP_EXIT_RETRY_MS, "five seconds for the driver to leave")
	AssertEqual("250 1000", UPDATER_RECOVERY_HANDOFF_RETRY_MS . " " . UPDATER_RECOVERY_CLEANUP_INITIAL_MS)
	AssertEqual(7000, UPDATER_STAGING_ENV_MAX_CHARS, "a value cmd.exe still carries whole")
	AssertEqual("50 50", UPDATER_SWAP_HANDSHAKE_POLL_MS . " " . UPDATER_SWAP_CLEANUP_RETRY_MS)
}
Test("updater swap: each side is given a bounded time", _TSWO_Delays)





; =================================
; =================================
; ======= 2/ A failed start =======
; =================================
; =================================

_TSWO_FailedStarts() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapOwner, _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		Begin() {
			_UpdaterDownloadInProgress := true
			_UpdaterDownloadArtifacts := {InstallObservation: _Updater_CaptureInstallObservation()}
			return _Updater_StartSwapTransaction("s.ps1", "n.exe", "d1", "c.exe", "v9.9.9", _UpdaterSelfUpdateEpoch)
		}
		Refused(Doubles, Words) {
			Log := UpdaterLog_Of(() => AssertFalse(UpdaterDoubles_With(Doubles, Begin)))
			AssertContains(Log, "[ERROR] [Updater] " . Words)
			AssertEqual(0, _UpdaterSwapOwner, "the next update can start")
			for Handle in Stand.Made
				AssertFalse(SwapStand_Open(Handle), "nothing of the worker stays open")
			return Log
		}
		Raises(*) {
			throw Error("refused by the test")
		}
		Suspended := "Could not create the suspended swap worker: "
		Refused([[PLC_CreateProcessWithInheritedHandles, Raises]], Suspended . "refused by the test.")
		Refused([[PLC_OpenCurrentProcessHandle, (*) => 0]], Suspended . "OpenProcess could not create")
		Refused([[PLC_CurrentProcessId, () => 0]], Suspended . "Updater event name requires the current process identity.")
		AssertEqual(0, Stand.Ended.Length, "no worker existed yet")
		Answers := Map("Value", 0xFFFFFFFF, "Error", 5, "Exception", "")
		Log := Refused([[PLC_ResumeThreadHandle, (*) => Answers]], "ResumeThread failed for swap worker transaction ")
		AssertContains(Log, "(Win32 5).")
		AssertContains(Log, "Suspended swap worker could not be resumed; update remains staged and the driver stays alive.")
		AssertEqual(1, Stand.Ended.Length, "a worker that cannot run is ended")
		Raised := Map("Value", 1, "Error", 0, "Exception", "no such call")
		Refused([[PLC_ResumeThreadHandle, (*) => Raised]], "ResumeThread threw for swap worker transaction ")
		AssertEqual(2, Stand.Ended.Length)
		_UpdaterDownloadInProgress := false
		Log := UpdaterLog_Of(() => AssertFalse(_Updater_StartSwapTransaction("s", "n", "d1", "c", "v9.9.9", _UpdaterSelfUpdateEpoch)))
		AssertContains(Log, "[ERROR] [Updater] Could not reserve current-epoch ownership for swap transaction ")
	}
}
Test("updater swap: a worker that cannot start leaves nothing open", _TSWO_FailedStarts)

; The driver leaves, or the update is canceled, while the worker is created.
_TSWO_CancelledCreation() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapOwner, _UpdaterExitIntent
		Create(Id, Before := (*) => 0) => _Updater_CreateSuspendedSwapOwner("s.ps1", "n.exe", "d1", "c.exe", Id, 0, _UpdaterSwapOwner, Before)
		Said(Fn) {
			try Fn()
			catch as Failure
				return Failure.Message
			return ""
		}
		_Updater_ReserveSwapOwner(5)
		AssertContains(Said(() => Create(6)), "does not match its transaction")
		Reserved := _UpdaterSwapOwner
		Lost(*) => _UpdaterSwapOwner := 0
		Early := Said(() => UpdaterDoubles_With([[PLC_OpenCurrentProcessHandle, (*) => (Lost(), SwapStand_Event())]], () => Create(5)))
		AssertContains(Early, "canceled before CreateProcessW")
		AssertEqual(0, Stand.Created, "a canceled update creates no process")
		_UpdaterSwapOwner := 0
		Reserved := _Updater_ReserveSwapOwner(7)
		AssertContains(Said(() => Create(7, Lost)), "canceled while CreateProcessW was in flight")
		AssertEqual(1, Stand.Ended.Length, "the worker nobody waits for is ended once")
		; An exit during the creation claims the very handles Windows just wrote.
		Reserved := _Updater_ReserveSwapOwner(8)
		Leave(*) {
			Claimed := _Updater_ClaimSwapOwner(8)
			AssertTrue(_Updater_CloseSwapOwner(Claimed, true))
		}
		AssertContains(Said(() => Create(8, Leave)), "canceled while CreateProcessW was in flight")
		AssertEqual(2, Stand.Ended.Length, "and never twice")
		for Handle in Stand.Made
			AssertFalse(SwapStand_Open(Handle))
	}
}
Test("updater swap: a canceled creation ends its worker exactly once", _TSWO_CancelledCreation)

_TSWO_Reservations() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapOwner, _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		Epoch := _UpdaterSelfUpdateEpoch
		AssertEqual(0, _Updater_ReserveSwapOwner(1, Epoch), "no download runs")
		_UpdaterDownloadInProgress := true
		AssertEqual(0, _Updater_ReserveSwapOwner(1, Epoch), "a download without its window's record is refused")
		_UpdaterDownloadArtifacts := {InstallObservation: {Observer: 0, Epoch: 3}}
		AssertEqual(0, _Updater_ReserveSwapOwner(1, Epoch + 1), "another download runs")
		First := _Updater_ReserveSwapOwner(1, Epoch)
		AssertEqual(3, First["InstallObservation"].Epoch, "the swap answers to the window that asked")
		AssertEqual("Starting", First["Phase"])
		AssertEqual(0, _Updater_ReserveSwapOwner(2, Epoch), "one swap at a time")
		AssertEqual(0, _Updater_CurrentSwapOwner(2))
		AssertEqual(ObjPtr(First), ObjPtr(_Updater_CurrentSwapOwner(1)))
		AssertEqual(0, _Updater_ClaimSwapOwner(2), "another transaction claims nothing")
		AssertEqual(ObjPtr(First), ObjPtr(_UpdaterSwapOwner))
		AssertEqual(ObjPtr(First), ObjPtr(_Updater_ClaimSwapOwner(1)))
		AssertEqual(0, _Updater_ClaimSwapOwner(1), "an owner is claimed once")
		AssertTrue(_Updater_ReserveSwapOwner(3) is Map)
		_UpdaterSwapOwner := 0
	}
}
Test("updater swap: one transaction owns the swap at a time", _TSWO_Reservations)





; =======================================
; =======================================
; ======= 3/ Handles kept in debt =======
; =======================================
; =======================================

_TSWO_CleanupDebt() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapCleanupDebt, _UpdaterSwapCleanupRetryTimer
		AssertTrue(_Updater_ReleaseSwapHandle(0), "no handle, nothing to do")
		Armed := 0
		UpdaterDoubles_With([[SetTimer, (*) => Armed += 1]], () => AssertTrue(_Updater_RetrySwapCleanupDebt()))
		AssertEqual(0, Armed, "nothing is kept, nothing is tried again")
		AssertFalse(HasMethod(_UpdaterSwapCleanupRetryTimer, "Call"))
		Closed := SwapStand_Event()
		AssertTrue(_Updater_ReleaseSwapHandle(Closed))
		AssertFalse(SwapStand_Open(Closed))
		AssertEqual(0, Stand.Ended.Length, "an event is closed, not ended")
		; A worker Windows refuses to end keeps its handle, and is tried again.
		Stand.CanEnd := false
		Worker := SwapStand_Event()
		Log := UpdaterLog_Of(() => AssertFalse(_Updater_ReleaseSwapHandle(Worker, true)))
		AssertEqual("[WARNING] [Updater] Retaining updater swap handle " . Worker . " after native cleanup refusal.`n", Log)
		AssertTrue(SwapStand_Open(Worker))
		AssertEqual(1, _UpdaterSwapCleanupDebt.Count)
		Tries := Stand.Ended.Length
		SwapStand_Until(() => Stand.Ended.Length > Tries, "the end of the worker is asked again")
		AssertFalse(_Updater_ReleaseSwapHandle(Worker, false))
		AssertEqual(1, _UpdaterSwapCleanupDebt.Count, "one handle is one debt")
		Log := UpdaterLog_Of(() => AssertFalse(_Updater_RetrySwapCleanupDebt()))
		AssertEqual("", Log, "a debt is reported once")
		SwapStand_End(Worker)
		AssertTrue(_Updater_RetrySwapCleanupDebt(), "a worker that ended by itself is closed")
		AssertFalse(SwapStand_Open(Worker))
		; A handle first closed without an end is ended once someone asks for it.
		Late := SwapStand_Event()
		Stand.CanEnd := true
		UpdaterDoubles_With([[PLC_CloseNativeHandle, (*) => false]], () => AssertFalse(_Updater_ReleaseSwapHandle(Late)))
		Count := Stand.Ended.Length
		AssertTrue(_Updater_ReleaseSwapHandle(Late, true))
		AssertEqual(Count + 1, Stand.Ended.Length)
		SetTimer(_UpdaterSwapCleanupRetryTimer ? _UpdaterSwapCleanupRetryTimer : (*) => 0, 0)
		_UpdaterSwapCleanupRetryTimer := 0
	}
}
Test("updater swap: a handle Windows keeps is retried until it is closed", _TSWO_CleanupDebt)

; Closing a handle may let another thread close the same one.
_TSWO_CleanupReentry() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapCleanupDebt, _UpdaterSwapCleanupRetryTimer
		Worker := SwapStand_Event(), Inner := []
		Close(Handle) {
			PLC_CloseNativeHandle.DeleteProp("Call")
			Inner.Push(_Updater_ReleaseSwapHandle(Handle))
			return PLC_CloseNativeHandle(Handle)
		}
		Outer := UpdaterDoubles_With([[PLC_CloseNativeHandle, Close]], () => _Updater_ReleaseSwapHandle(Worker))
		AssertTrue(Outer)
		AssertFalse(Inner[1], "the handle being closed is not closed twice")
		AssertTrue(_Updater_DrainSwapCleanupRecord(-1), "a debt already paid is no debt")
		Refuse(*) {
			throw Error("no timer left")
		}
		Kept := SwapStand_Event()
		if HasMethod(_UpdaterSwapCleanupRetryTimer, "Call")
			SetTimer(_UpdaterSwapCleanupRetryTimer, 0)
		_UpdaterSwapCleanupRetryTimer := 0
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[SetTimer, Refuse], [PLC_CloseNativeHandle, (*) => false]],
			() => AssertFalse(_Updater_ReleaseSwapHandle(Kept))))
		AssertContains(Log, "[ERROR] [Updater] Could not schedule updater swap cleanup retry: no timer left.`n")
		AssertEqual(0, _UpdaterSwapCleanupRetryTimer, "a later debt may try the timer again")
		AssertTrue(_Updater_RetrySwapCleanupDebt())
	}
}
Test("updater swap: a handle being closed is never closed twice", _TSWO_CleanupReentry)
