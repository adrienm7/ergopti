; tests/unit/core/lifecycle/engine/reload/test_successor_ownership.ahk

; ==============================================================================
; MODULE: Reload Successor Ownership Tests
; DESCRIPTION:
; The command line of a successor, and what its handle still answers once it was
; closed or refused to close. The launch and the stop of a real successor are in
; test_terminal_pending.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Body threw, "" when it returned.
_RSO_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return ""
}

_RSO_TheCommandLine() {
	Ahk := "C:\Auto Hotkey\ahk.exe", Script := "D:\my driver\x.ahk"
	AssertEqual('"C:\Auto Hotkey\ahk.exe" /restart /ErrorStdOut "D:\my driver\x.ahk"', ReloadSuccessorCommand(false, Ahk, Script))
	AssertEqual('"C:\Auto Hotkey\ahk.exe" /force /ErrorStdOut "D:\my driver\x.ahk"', ReloadSuccessorCommand(false, Ahk, Script, true))
	AssertEqual('"D:\my driver\x.exe" /restart /ErrorStdOut', ReloadSuccessorCommand(true, Ahk, "D:\my driver\x.exe"))
	AssertEqual('"D:\my driver\x.exe" /force /ErrorStdOut', ReloadSuccessorCommand(true, Ahk, "D:\my driver\x.exe", true))
}
Test("reload successor: it replaces this driver or starts beside it (reload-successor-ownership)", _RSO_TheCommandLine)

_RSO_ThePort() {
	Port := ReloadSuccessorPort()
	AssertEqual(5, Port.Count)
	for Name, Expected in Map("alive", ReloadSuccessorAlive, "terminate", ReloadSuccessorTerminate,
			"close", ReloadSuccessorClose, "arm", TimerArmOneShotMs)
		AssertTrue(Port[Name] == Expected, Name)
	Before := A_TickCount
	Now := Port["now"].Call()
	AssertTrue(Now is Integer && Now >= Before && Now <= A_TickCount, "the port's clock is the system's")
}
Test("reload successor: the production port holds the five system calls (reload-successor-ownership)", _RSO_ThePort)

_RSO_AHandleIsClosedOnce() {
	Name := "Local\ReloadSuccessorOwnership." . ProcessExist() . "." . A_TickCount
	Successor := Map("pid", 5, "handle", PLC_CreateNamedManualResetEvent(Name))
	AssertEqual(1, ReloadSuccessorAlive(Successor), "a handle not signalled is a process that runs")
	AssertFalse(Successor.Has("exit_code"), "a running process has no exit code")
	AssertEqual(1, ReloadSuccessorClose(Successor))
	AssertEqual(0, Successor["handle"])
	AssertEqual(1, Successor["close_attempted"])
	AssertEqual(1, Successor["close_acknowledged"])
	AssertEqual(1, ReloadSuccessorClose(Successor), "a second close answers the first one")
	AssertEqual(0, ReloadSuccessorAlive(Successor), "what was closed is gone")
	AssertEqual("A reload successor handle cannot be used after native close was attempted.",
		_RSO_Thrown(() => ReloadSuccessorTerminate(Successor)))
}
Test("reload successor: a closed handle is never used again (reload-successor-ownership)", _RSO_AHandleIsClosedOnce)

_RSO_AFailedCloseIsKept() {
	Successor := Map("pid", 5, "handle", 0x7FFFFFF4)
	AssertEqual(0, ReloadSuccessorClose(Successor), "Windows refuses a handle that is none")
	AssertEqual(0x7FFFFFF4, Successor["handle"], "the handle keeps its owner")
	AssertEqual(1, Successor["close_attempted"])
	AssertEqual(0, Successor["close_acknowledged"])
	AssertEqual(0, ReloadSuccessorClose(Successor), "it is not tried twice")
	AssertEqual("The reload successor handle close remains unacknowledged.", _RSO_Thrown(() => ReloadSuccessorAlive(Successor)))
}
Test("reload successor: a handle that was not closed proves nothing (reload-successor-ownership)", _RSO_AFailedCloseIsKept)

_RSO_AnUnreadableHandleIsNoEnd() {
	Caught := 0
	try ReloadSuccessorAlive(Map("pid", 5, "handle", 0x7FFFFFF4))
	catch OSError as Err
		Caught := Err
	AssertTrue(IsObject(Caught), "an unreadable successor must not read as ended")
	AssertEqual(6, Caught.Number, "Windows' own reason, ERROR_INVALID_HANDLE")
	AssertEqual("WaitForSingleObject", Caught.What)
	AssertEqual("The reload successor handle could not be waited on", Caught.Extra)
}
Test("reload successor: a wait that fails is an error, not an end (reload-successor-ownership)", _RSO_AnUnreadableHandleIsNoEnd)

_RSO_AnEndIsReadOnce() {
	Name := "Local\ReloadSuccessorEnd." . ProcessExist() . "." . A_TickCount
	Successor := Map("pid", 5, "handle", PLC_CreateNamedManualResetEvent(Name), "exit_code", 7)
	try {
		PLC_SetEventHandle(Successor["handle"])
		AssertEqual(0, ReloadSuccessorAlive(Successor), "a signalled handle is a process that ended")
		AssertEqual(7, Successor["exit_code"], "the exit code already read is kept")
	} finally ReloadSuccessorClose(Successor)
}
Test("reload successor: an ended process keeps the exit code read first (reload-successor-ownership)", _RSO_AnEndIsReadOnce)
