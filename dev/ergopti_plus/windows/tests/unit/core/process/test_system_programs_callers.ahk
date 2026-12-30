; tests/unit/core/process/test_system_programs_callers.ahk

; ==============================================================================
; MODULE: System Program Caller Tests
; DESCRIPTION:
; A wrong name, argument or path given to the starters of Windows' own programs
; is a mistake of the caller: the error must point at the line that made it.
; ==============================================================================

#Requires AutoHotkey v2.0

; Where Fn's refusal points: at the line of the test when it names its caller.
_USPC_PointsHere(Fn, Label) {
	try
		Fn.Call()
	catch Error as Refusal {
		SplitPath(Refusal.File, &Name)
		AssertEqual("test_system_programs_callers.ahk", Name, Label . ": the error points at the caller")
		return Refusal.What
	}
	throw Error(Label . ": nothing was refused")
}

_USPC_Callers() {
	AssertEqual("ShellRunner_SystemProgramPath",
		_USPC_PointsHere(() => ShellRunner_SystemProgramPath("..\cmd.exe"), "a name that is a path"))
	AssertEqual("ShellRunner_SystemProgramCommand",
		_USPC_PointsHere(() => ShellRunner_SystemProgramCommand("cmd.exe", 7), "arguments that are no text"))
	AssertEqual("ShellRunner_OpenFolder", _USPC_PointsHere(() => ShellRunner_OpenFolder(""), "a folder without a name"))
	AssertEqual("ShellRunner_RevealFile", _USPC_PointsHere(() => ShellRunner_RevealFile(0), "a file that is no text"))
}
Test("system programs: a wrong request points at its caller", _USPC_Callers)
