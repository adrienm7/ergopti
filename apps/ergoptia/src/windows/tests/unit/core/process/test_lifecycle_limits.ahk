; tests/unit/core/process/test_lifecycle_limits.ahk

; ==============================================================================
; MODULE: ProcessLifecycle Limit Tests
; DESCRIPTION:
; The least and the first of each thing: a list of programs two seconds after
; the last one, a handle that may look at a process and not end it, and the
; first capture the native library ever numbers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_lifecycle_focus.ahk
#Include %A_LineFile%\..\test_lifecycle_handles.ahk
#Include %A_LineFile%\..\test_native_diagnostic.ahk

_PLCL_EveryTwoSeconds() {
	global PLC_LastProcessTick, PLC_LaunchCallbacks
	Read(Elapsed) {
		Lists := 0
		_PLCF_With(Check, [[TickElapsed, (*) => Elapsed], [_PLC_ProcessSnapshot, (*) => (Lists += 1, 0)]])
		Check(Front) {
			global PLC_LastProcessTick
			PLC_OnAppLaunch((*) => 0)
			PLC_LastProcessTick := 1
			_PLC_PollProcesses()
			PLC_Stop()
		}
		return Lists
	}
	AssertEqual("0 1", Read(1999) . " " . Read(2000), "programs are listed again after two seconds")
}
Test("ProcessLifecycle: programs are listed again after exactly two seconds", _PLCL_EveryTwoSeconds)

_PLCL_LookOnly() {
	global PLC_PROCESS_QUERY_LIMITED_INFORMATION, PLC_WAIT_TIMEOUT
	Child := _PLCH_Suspended(), Look := 0
	try {
		Look := PLC_OpenProcessHandle(Child.Id, PLC_PROCESS_QUERY_LIMITED_INFORMATION)
		AssertEqual(259, PLC_ProcessExitCode(Look))
		AssertEqual(false, PLC_TerminateProcessHandle(Look), "the right to look is not the right to end")
		AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Child.Process))
	} finally {
		PLC_TerminateProcessHandle(Child.Process)
		_PLCH_Close(Look, Child.Thread, Child.Process)
	}
}
Test("ProcessLifecycle: a handle that looks at a process cannot end it", _PLCL_LookOnly)

_PLCL_FirstCapture() {
	AssertEqual("stop capture 1 ", _NDG_Read(, Map("_HSE_TerminalOwner", Map("Id", 1))).Asked)
}
Test("native diagnostic: the first capture of all is read", _PLCL_FirstCapture)
