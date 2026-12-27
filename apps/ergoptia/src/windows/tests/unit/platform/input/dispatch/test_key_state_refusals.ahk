; tests/unit/platform/input/dispatch/test_key_state_refusals.ahk

; ==============================================================================
; MODULE: KeyState refusals
; DESCRIPTION:
; What the adapter refuses before touching anything: a ledger failure that is not
; text, a failed ledger start that names no cause, and a number-row observation
; asked with an unusable argument.
; ==============================================================================

#Requires AutoHotkey v2.0



_KSRF_LedgerFailureMustBeText() {
	Saved := KS_LedgerFailure()
	try {
		for Index, Value in [5, 0, Map()] {
			Message := ""
			try KS_LedgerFailure(Value)
			catch TypeError as Err
				Message := Err.Message
			AssertContains(Message, "must be a string", "non-text failure " . Index)
			AssertEqual(Saved, KS_LedgerFailure(), "a refused value is not kept")
		}
	} finally
		KS_LedgerFailure(Saved)
}
Test("key state: the press ledger failure is text or nothing", _KSRF_LedgerFailureMustBeText)

_KSRF_SilentFailureShowsNoProblem() {
	global LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
	Saved := KS_LedgerFailure()
	State := _TLOG_CaptureLoggerState()
	try {
		KS_LedgerFailure("")
		for Index, Cause in ["", 0] {
			LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0
			AssertFalse(KeyboardArbiterEnsureForLedger(() => false, _KSRF_Answer.Bind(Cause)))
			Text := ""
			for Line in LOGGER_RING_BUFFER
				Text .= Line . "`n"
			; The logger drops a repeated line, so only the first pass can require it.
			if Index == 1
				AssertContains(Text, "outcome=not_started")
			AssertFalse(InStr(Text, "keyboard_core_degraded"),
				"a start with no cause is a pause or a start under way, not a problem: " . Index)
			AssertEqual("", KS_LedgerFailure(), "the tray shows nothing for cause " . Index)
		}
	} finally {
		_TLOG_RestoreLoggerState(State)
		KS_LedgerFailure(Saved)
	}
}
_KSRF_Answer(Value) {
	return Value
}
Test("key state: a ledger start that names no cause raises no keyboard problem",
	_KSRF_SilentFailureShowsNoProblem)

_KSRF_CountedMap(Calls, *) {
	Calls.Push(1)
	return 0x31
}

_KSRF_Level(*) {
	return {Count: 1, Text: "1"}
}

_KSRF_RefusalReadsNothing() {
	Calls := []
	Mapper := _KSRF_CountedMap.Bind(Calls)
	AssertTrue(KS_NativeNumberRowLevels(1, false, _KSRF_Level, Mapper) is Map,
		"the arguments the refusals below alter are otherwise accepted")
	Before := Calls.Length
	for Index, Sample in [[1, 2, _KSRF_Level], [1, "on", _KSRF_Level], [1, false, "reader"],
			[1, false, 1]] {
		AssertEqual(0, KS_NativeNumberRowLevels(Sample[1], Sample[2], Sample[3], Mapper),
			"refusal " . Index)
		AssertEqual(Before, Calls.Length, "refusal " . Index . " maps no key")
	}
}
Test("key state: an unusable number-row request maps no key", _KSRF_RefusalReadsNothing)
