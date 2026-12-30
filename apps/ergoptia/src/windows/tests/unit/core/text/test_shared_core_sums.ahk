; tests/unit/core/text/test_shared_core_sums.ahk

; ==============================================================================
; MODULE: Shared Core Sums Through DllCall
; DESCRIPTION:
; The Windows adapter passes UTF-8 bytes to the shared core and reads its answer
; back. A scripted core stands for the DLL's two functions, called through the real
; DllCall, so each answer of the C interface is one line of a case;
; run-bindings.sh --with-wine replays the real DLL.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\shared_core_adapter.ahk

; The adapter over a module every Windows has, with its two functions scripted.
class _CoreSumsTest_Scripted extends ErgoptiCoreSums {
	__New(Version, Answer) {
		this.Answer := Answer
		this.Asked := []
		this.Callbacks := Map("ergopti_core_abi_version", CallbackCreate(() => Version, , 0)
			, "ergopti_sum", CallbackCreate(ObjBindMethod(this, "Answered"), , 5))
		super.__New("kernel32.dll")
	}

	_Entry(Name) => this.Callbacks[Name]

	Answered(Bytes, Length, Separator, Out, Capacity) {
		this.Asked := [StrGet(Bytes, Length, "UTF-8"), Length, Separator, Capacity]
		if this.Answer is Integer
			return this.Answer
		Written := StrPut(this.Answer, "UTF-8") - 1
		Result := Buffer(Written + 1)
		StrPut(this.Answer, Result, "UTF-8")
		DllCall("RtlMoveMemory", "Ptr", Out, "Ptr", Result, "UPtr", Written)
		return Written
	}
}

_CoreSumsTest_Message(Action) {
	try Action()
	catch Error as Fault
		return Fault.Message
	return "no error"
}

TestCoreSums_PassesBytes() {
	Core := _CoreSumsTest_Scripted(1, "62,5")
	AssertEqual("62,5", Core.Sum("é€ 100 - 37,5 =", ",", &Found))
	AssertTrue(Found)
	AssertEqual("é€ 100 - 37,5 =", Core.Asked[1])
	AssertEqual(18, Core.Asked[2], "the length counts UTF-8 bytes, without the final NUL")
	AssertEqual(44, Core.Asked[3])
	AssertEqual(64, Core.Asked[4])
	Core.Answer := "−62,5"
	AssertEqual("−62,5", Core.Sum("37,5 - 100 =", ",", &Found), "a sign outside ASCII comes back whole")
	Core.Answer := "3"
	AssertEqual("3", Core.Sum("1 + 2 =", ".", &Found), "nothing of the longer answer before stays")
	AssertEqual(46, Core.Asked[3])
}
Test("shared core: the text goes over byte for byte and the result comes back", TestCoreSums_PassesBytes)

TestCoreSums_NoSum() {
	Core := _CoreSumsTest_Scripted(1, -1)
	Found := true
	AssertEqual("", Core.Sum("no sum", ".", &Found))
	AssertFalse(Found)
	Core.Answer := 0
	AssertEqual("", Core.Sum("1 + 1 =", ".", &Found))
	AssertTrue(Found, "no byte written is an answer")
}
Test("shared core: a text that ends with no sum is told apart", TestCoreSums_NoSum)

TestCoreSums_RefusedCall() {
	for Status in [-2, -3] {
		Core := _CoreSumsTest_Scripted(1, Status)
		AssertEqual("the shared core refused the call: " Status
			, _CoreSumsTest_Message(() => Core.Sum("1 + 1 =", ".", &Found)))
	}
}
Test("shared core: a refused call raises", TestCoreSums_RefusedCall)

TestCoreSums_OtherVersion() {
	AssertEqual("the shared core speaks interface 0, this adapter 1"
		, _CoreSumsTest_Message(() => _CoreSumsTest_Scripted(0, "2")))
	AssertEqual("the shared core speaks interface 2, this adapter 1"
		, _CoreSumsTest_Message(() => _CoreSumsTest_Scripted(2, "2")))
}
Test("shared core: another interface version is refused when it opens", TestCoreSums_OtherVersion)

TestCoreSums_OtherLibraries() {
	AssertEqual("the shared core did not load: Z:\no\such\core.dll"
		, _CoreSumsTest_Message(() => ErgoptiCoreSums("Z:\no\such\core.dll")))
	AssertEqual("the shared core has no ergopti_core_abi_version"
		, _CoreSumsTest_Message(() => ErgoptiCoreSums("kernel32.dll")))
	Module := DllCall("GetModuleHandleW", "WStr", "kernel32.dll", "Ptr")
	AssertEqual(DllCall("GetProcAddress", "Ptr", Module, "AStr", "GetTickCount", "Ptr")
		, ErgoptiCoreSums.Prototype._Entry.Call({ Module: Module }, "GetTickCount"))
}
Test("shared core: a missing library and a library without the core's functions are named", TestCoreSums_OtherLibraries)
