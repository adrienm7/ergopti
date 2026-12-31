; tests/unit/updater/engine/test_swap_handles.ahk

; ==============================================================================
; MODULE: Swap Handle Closing Tests
; DESCRIPTION:
; Every native handle of a swap is closed once, whatever Windows answers for the
; others: a handle left open keeps the worker or its files alive, and one closed
; twice may belong to something else by then.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/swap_process.ahk

; One handle Windows keeps: the others are closed and the answer says so. The next
; try is this test's to make: the driver's own comes 50 ms later, before the checks
; on a busy host.
_TSWH_OneKept() {
	SwapStand_With(Check, [[_Updater_ScheduleSwapCleanupRetry, (*) => true]])
	Check(Install, Stand) {
		Names := ["Process", "Thread", "Parent", "Ready", "Commit", "Ack", "FinalExit"]
		for KeptName in Names
			_TSWH_CloseBut(Names, KeptName)
	}
}
Test("updater swap: a handle Windows keeps does not hold the others open", _TSWH_OneKept)

_TSWH_CloseBut(Names, KeptName) {
	Owner := _Updater_NewSwapOwner(7), Handles := Map()
	for Name in Names
		Owner[Name . "Handle"] := Handles[Name] := SwapStand_Event()
	Kept := Handles[KeptName]
	; The double answers for the kept handle and closes the others itself.
	Close(Handle) => Handle != Kept && DllCall("CloseHandle", "Ptr", Handle, "Int") != 0
	Closed := UpdaterDoubles_With([[PLC_CloseNativeHandle, Close]], () => _Updater_CloseSwapOwner(Owner, false))
	AssertEqual(false, Closed, KeptName . " is still open")
	for Name in Names
		AssertEqual(Name == KeptName, SwapStand_Open(Handles[Name]), Name . " when " . KeptName . " is kept")
	AssertTrue(_Updater_RetrySwapCleanupDebt(), "it is closed at the next try")
	AssertFalse(SwapStand_Open(Kept))
}

; An exit may come right after Windows has created the worker: its handles are
; only in the structure Windows filled, and are taken from there once.
_TSWH_Unpublished() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Owner := _Updater_NewSwapOwner(8)
		Process := SwapStand_Event(), Thread := SwapStand_Event()
		Filled := Buffer(24, 0)
		NumPut("Ptr", Process, "Ptr", Thread, Filled)
		Owner["ProcessInfo"] := Filled
		AssertTrue(_Updater_CloseSwapOwner(Owner, true))
		AssertEqual(1, Stand.Ended.Length, "the worker is ended")
		AssertEqual(Process, Stand.Ended[1])
		AssertFalse(SwapStand_Open(Process) || SwapStand_Open(Thread))
		AssertEqual(0, NumGet(Filled, 0, "Ptr") + NumGet(Filled, 8, "Ptr"), "its creator finds nothing left to close")
		AssertTrue(_Updater_CloseSwapOwner(Owner, true))
		AssertEqual(1, Stand.Ended.Length)
	}
}
Test("updater swap: an exit during the creation of the worker ends it", _TSWH_Unpublished)

; A given parent handle is the one the worker waits for.
_TSWH_GivenParent() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Parent := SwapStand_Event()
		Owner := _Updater_CreateSuspendedSwapOwner("s.ps1", "n.exe", "d1", "c.exe", 9, Parent)
		AssertEqual(Parent, Owner["ParentHandle"])
		AssertContains(Stand.Command, '"' . Parent . '"')
		AssertTrue(_Updater_CloseSwapOwner(Owner, true))
		AssertFalse(SwapStand_Open(Parent))
	}
}
Test("updater swap: the worker waits for the process it was given", _TSWH_GivenParent)

; An exit can take the worker away between its creation and its start.
_TSWH_NothingToStart() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Owner := _Updater_NewSwapOwner(10), Parent := SwapStand_Event()
		Owner["ParentHandle"] := Parent
		AssertEqual("", UpdaterLog_Of(() => AssertEqual(false, _Updater_ResumeSwapOwner(Owner))))
		AssertEqual(0, Stand.Resumed.Length, "nothing is started")
		AssertFalse(SwapStand_Open(Parent), "and nothing stays open")
	}
}
Test("updater swap: a worker taken away before its start is not started", _TSWH_NothingToStart)

; Two refusals ask for one timer, and a debt paid meanwhile asks for none.
_TSWH_Retries() {
	Armed := []
	Refuse := true
	Close(Handle) => !Refuse && DllCall("CloseHandle", "Ptr", Handle, "Int") != 0
	; Any part of the program may arm a timer meanwhile: only the retry's own is counted.
	Arm(Fn, Period) {
		global _UpdaterSwapCleanupRetryTimer
		if Fn == _UpdaterSwapCleanupRetryTimer
			Armed.Push([Fn, Period])
	}
	SwapStand_With(Check)
	Check(Install, Stand) {
		First := SwapStand_Event(), Second := SwapStand_Event()
		UpdaterDoubles_With([[SetTimer, Arm], [PLC_CloseNativeHandle, Close]], Body)
		Body() {
			SetTimer(() => 0, -1)
			for Handle in [First, Second]
				AssertEqual(false, _Updater_ReleaseSwapHandle(Handle))
			AssertEqual(1, Armed.Length, "one timer for all")
			AssertEqual(-50, Armed[1][2], "once, a moment later")
			AssertEqual(false, Armed[1][1].Call())
			AssertEqual(2, Armed.Length, "still refused, asked again")
			Refuse := false
			AssertEqual(true, Armed[2][1].Call())
			AssertEqual(2, Armed.Length, "all closed, nothing to ask")
		}
		AssertEqual(0, Stand.Ended.Length, "an event has nothing to end")
	}
}
Test("updater swap: the handles Windows keeps share one timer", _TSWH_Retries)

; The files of a download may be answered for by another call meanwhile.
_TSWH_CaptureAnsweredTwice() {
	global _UpdaterCurlCaptureDebt
	Capture := _UpdaterCurlCaptureLedger(), Calls := 0
	Retire(*) {
		Calls += 1
		if Calls == 1
			AssertEqual(true, _Updater_RetireCurlCapture(Capture))
		return true
	}
	Capture.DefineProp("Retire", {Call: Retire})
	AssertEqual(true, _Updater_RetireCurlCapture(Capture))
	AssertEqual(2, Calls)
	AssertEqual(0, _UpdaterCurlCaptureDebt.Count, "nothing holds the next install back")
}
Test("updater swap: a download removed by two calls is removed once", _TSWH_CaptureAnsweredTwice)

; Windows gives the value of a closed handle to the next object the process opens: a
; closed handle then read as open whenever another thread opened something first.
_TSWH_ValueGivenAgain() {
	static MOST := 4096
	Closed := SwapStand_Event(), Others := []
	try {
		DllCall("CloseHandle", "Ptr", Closed)
		loop MOST
			Others.Push(DllCall("CreateEventW", "Ptr", 0, "Int", true, "Int", false, "Ptr", 0, "Ptr"))
		until Others[Others.Length] == Closed
		AssertEqual(Closed, Others[Others.Length], "Windows gives the value again")
		AssertFalse(SwapStand_Open(Closed), "to another event")
	} finally {
		for Other in Others
			DllCall("CloseHandle", "Ptr", Other)
		SwapStand_Forget()
	}
}
Test("updater swap: a handle value given again is not the closed handle", _TSWH_ValueGivenAgain)
