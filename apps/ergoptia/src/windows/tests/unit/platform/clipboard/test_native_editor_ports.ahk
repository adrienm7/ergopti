; tests/unit/platform/clipboard/test_native_editor_ports.ahk

; ==============================================================================
; MODULE: Native Editor Ports
; DESCRIPTION:
; What the default native editor port of
; packages/services/clipboard/src/windows/adapters/editor_replace.ahk asks of
; the worker DLL and of Windows, recorded at the DllCall boundary: a missing
; foreground window, the receipt a poll reads back, a refused poll, the decision
; handed over, and the message of a refused precondition that names no reason.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ The default port =======
; ===================================
; ===================================

_NEP_Export(Name) {
	return { Name: Name, Address: _LLM_NavEventOwnerNativeExport(Name) }
}

_NEP_NoForegroundWindowIsRefused() {
	Foreground := _MSC_Target("user32", "GetForegroundWindow")
	Err := 0
	_MSC_Recorded(DllCall, () => Err := _MWT_Thrown(_TextSenderNativeFocus),
		(Args) => _MSC_Is(Args, Foreground) ? { Value: 0 } : 0)
	AssertTrue(Err is Error)
	AssertEqual("native editor focus unavailable", Err.Message)
}
Test("native editor ports: no foreground window is no editor focus", _NEP_NoForegroundWindowIsRefused)

_NEP_PollReadsTheReceipt() {
	Poll := _NEP_Export("ErgoptiEditor_Poll")
	Receipt := 0, Asked := []
	Answer(Args) {
		if !_MSC_Is(Args, Poll)
			return 0
		Asked.Push(Args[3])
		%Args[5]% := 4, %Args[7]% := 1450
		return { Value: 0 }
	}
	_MSC_Recorded(DllCall, () => Receipt := _TextSenderNativePollReceipt(31), Answer)
	AssertEqual(31, Asked[1], "the poll names its request")
	AssertTrue(Receipt is Map)
	AssertEqual(4, Receipt["phase"])
	AssertEqual(1450, Receipt["os_error"])
	Err := 0
	_MSC_Recorded(DllCall, () => Err := _MWT_Thrown(() => _TextSenderNativePollReceipt(31)),
		(Args) => _MSC_Is(Args, Poll) ? { Value: 3 } : 0)
	AssertTrue(Err is Error)
	AssertEqual("native editor poll failed with status 3", Err.Message)
}
Test("native editor ports: a poll reads back its phase and error, a refused poll raises",
	_NEP_PollReadsTheReceipt)

_NEP_DecisionIsHandedOver() {
	Decide := _NEP_Export("ErgoptiEditor_Decide")
	Asked := [], Answered := ""
	_MSC_Recorded(DllCall, () => Answered := _TextSenderNativeDecide(9, 1),
		(Args) => _MSC_Is(Args, Decide) ? (Asked.Push([Args[3], Args[5]]), { Value: 7 }) : 0)
	AssertEqual(7, Answered, "the worker's answer is the decision's")
	AssertEqual(9, Asked[1][1], "for its request")
	AssertEqual(1, Asked[1][2], "with the decision itself")
}
Test("native editor ports: a decision is handed over and answers the worker's status",
	_NEP_DecisionIsHandedOver)





; ======================================
; ======================================
; ======= 2/ The terminal answer =======
; ======================================
; ======================================

_NEP_ReasonlessRefusalNamesTheError() {
	global _TEXT_NATIVE_OWNER
	AssertFalse(_TEXT_NATIVE_OWNER, "no native output is pending at rest")
	Told := []
	Owner := { Done: false, Failure: "", Opts: Map(), CallbackPublished: false,
		Callback: (Ok, Message) => Told.Push([Ok, Message]) }
	Lines := _MWT_Logged(() => _TextSenderFinishNative(Owner, 5, 87))
	AssertEqual(1, Told.Length)
	AssertEqual(false, Told[1][1])
	AssertEqual("native editor precondition refused; Win32 87", Told[1][2])
	AssertEqual(1, _MWT_Count(Lines, "[WARNING] [TextSender]",
		"Native editor output was not committed: native editor precondition refused; Win32 87."))
}
Test("native editor ports: a refused precondition without a reason names its Win32 error",
	_NEP_ReasonlessRefusalNamesTheError)
