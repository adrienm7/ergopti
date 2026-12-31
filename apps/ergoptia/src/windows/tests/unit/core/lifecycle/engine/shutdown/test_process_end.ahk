; tests/unit/core/lifecycle/engine/shutdown/test_process_end.ahk

; ==============================================================================
; MODULE: The End Of The Driver's Process, Tests
; DESCRIPTION:
; An accepted exit takes its icon away, then ends its own process with the exit code.
; That a driver whose objects never let go still ends is proven with a real driver by
; test-ahk-reload-while-typing.cjs.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPE_End(HideFn, Trace, Ended := true) {
	return Driver_EndProcess("Reload", 7, HideFn,
		(Code) => (Trace.Push("end " . Code), Ended))
}

_TPE_IconThenProcess() {
	Trace := []
	AssertEqual(0, _TPE_End(() => Trace.Push("icon"), Trace))
	AssertEqual("icon|end 7", _TPE_Join(Trace))
}
Test("driver end: the icon goes, then this very process with its code (exit-process-end)", _TPE_IconThenProcess)

_TPE_TheIconReallyGoes() {
	Before := A_IconHidden, Codes := []
	A_IconHidden := false
	try {
		Driver_EndProcess("Exit", 3, , (Code) => Codes.Push(Code . " hidden " . A_IconHidden))
		AssertEqual("3 hidden 1", _TPE_Join(Codes), "the icon must be gone before the process ends")
	} finally A_IconHidden := Before
}
Test("driver end: the notification icon is taken away before the process ends (exit-process-end)", _TPE_TheIconReallyGoes)

_TPE_RefusalsLetTheExitGoOn() {
	Trace := []
	Refuse() {
		throw OSError(5)
	}
	AssertEqual(0, _TPE_End(Refuse, Trace, false), "AutoHotkey must end what Windows would not")
	AssertEqual("end 7", _TPE_Join(Trace), "an icon that stays must not keep the process")
}
Test("driver end: no refusal keeps the process (exit-process-end)", _TPE_RefusalsLetTheExitGoOn)

_TPE_Join(List) {
	Text := ""
	for Item in List
		Text .= (A_Index == 1 ? "" : "|") . Item
	return Text
}
