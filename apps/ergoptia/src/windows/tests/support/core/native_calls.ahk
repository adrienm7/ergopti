; tests/support/core/native_calls.ahk

; ==============================================================================
; MODULE: Native Call Doubles
; DESCRIPTION:
; Lets a test make one function of Windows refuse, while every other native call
; stays real: a refusal of the system is what an adapter must answer for, and no
; test can obtain it from Windows on demand.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\updater\scripted_request.ahk

; Runs Fn while some native functions answer what the test wrote.
; @param Answers {Array} Pairs ["Library\Function", replacement]. A replacement
;   receives what follows the function in the call; NativeCalls_Real asks Windows.
;   A function known by its address alone is given as that number.
;   A call no pair names goes to an enclosing NativeCalls_With, then to Windows.
; @param Fn {Func}
; @returns {Any} What Fn returned.
NativeCalls_With(Answers, Fn) {
	Known := Map()
	Known.CaseSense := "Off"
	; A call whose name is constant reaches the double as an address.
	for Pair in Answers {
		if Pair[1] is Integer {
			Known[Pair[1]] := Pair[2]
			continue
		}
		Parts := StrSplit(Pair[1], "\")
		Module := DllCall("GetModuleHandleW", "Str", Parts[1], "Ptr")
		Known[Pair[1]] := Pair[2]
		Known[DllCall("GetProcAddress", "Ptr", Module, "AStr", Parts[2], "Ptr")] := Pair[2]
	}
	Outer := DllCall.HasOwnProp("Call") ? DllCall.GetOwnPropDesc("Call").Call : Func.Prototype.GetOwnPropDesc("Call").Call
	Answer(Target, Args*) => (Known.Has(Target) ? Known[Target](Args*) : Outer(DllCall, Target, Args*))
	return UpdaterDoubles_With([[DllCall, Answer]], Fn)
}

; Asks Windows, whatever a test made DllCall answer.
NativeCalls_Real(Target, Args*) => (Func.Prototype.GetOwnPropDesc("Call").Call)(DllCall, Target, Args*)

; An answer that refuses with a reason of Windows.
; @param Code {Integer} The Win32 error the caller will read.
; @param Value {Any} What the refused function returns.
; @returns {Func}
NativeCalls_Refusal(Code, Value := 0) {
	Refuse(*) {
		A_LastError := Code
		return Value
	}
	return Refuse
}
