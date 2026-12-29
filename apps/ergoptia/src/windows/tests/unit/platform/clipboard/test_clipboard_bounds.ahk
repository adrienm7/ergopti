; tests/unit/platform/clipboard/test_clipboard_bounds.ahk

; ==============================================================================
; MODULE: Clipboard Waiting Bounds
; DESCRIPTION:
; How long the clipboard adapter and the native editor output wait: a second for
; the lock, as AutoHotkey's own clipboard calls, a tenth of a second for the
; readers a paste meets, asked again every 10 ms, and a refused restore tried
; again after 50 ms. The clock and the pauses are stand-ins, so no wait is real.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with every pause recorded instead of taken. @returns {Array} The pauses, in ms.
_CBB_Pauses(Body) {
	Pauses := []
	_MWT_Override(Sleep, (Self, Delay := 0) => Pauses.Push(Delay), Body)
	return Pauses
}

_CBB_TheLockIsWaitedForASecond() {
	_CBT_Isolate(_Body)
	_Body() {
		_CBT_WhileOtherWindowHolds((Hwnd) => _Held())
		_Held() {
			Asked := { Clock: [0, 999, 1000, 1000] }
			Opened := true
			Elapsed := (*) => Asked.Clock.RemoveAt(1)
			Pauses := _CBB_Pauses(() => _MWT_Override(TickElapsed, Elapsed,
				() => Opened := CB_OpenClipboardWithin(A_ScriptHwnd)))
			AssertFalse(Opened, "the lock was never free")
			AssertEqual("10,10", _NIL_Join(Pauses), "asked again after 10 ms until the second is over, not beyond")
		}
	}
}
Test("clipboard bounds: a held lock is asked for every 10 ms for one second (clipboard-bounds)",
	_CBB_TheLockIsWaitedForASecond)

_CBB_AReaderHoldsAPasteATenthOfASecond() {
	_CBT_Isolate(_Body)
	_Body() {
		Token := CB_TryBeginPasteTransaction("bounds_case")
		Record := Map("owner_token", Token, "reader_refused", true, "lease_unknown", false, "failure", 0)
		CBClipboardOwner.restore_debt := Record
		AssertTrue(_CB_PlainReaderRetryAllowed(Record, A_TickCount), "control: a passing reader is outwaited")
		; The clock may advance between the two reads: any single yes is a wait too long.
		Allowed := 0
		loop 50
			Allowed += _CB_PlainReaderRetryAllowed(Record, A_TickCount - 100)
		AssertEqual(0, Allowed, "a paste waits 100 ms for a reader, no longer")
	}
}
Test("clipboard bounds: a paste outwaits a reader for a tenth of a second (clipboard-bounds)",
	_CBB_AReaderHoldsAPasteATenthOfASecond)

_CBB_NoBoundIsNoWait() {
	global CB_PASTE_READER_WAIT_MS
	Saved := CB_PASTE_READER_WAIT_MS, Fewest := 50
	CB_PASTE_READER_WAIT_MS := 0
	; The clock may advance before the first look, which then ends the wait by itself.
	try loop 50
		Fewest := Min(Fewest, 50 - _CBB_Pauses(() => _MWT_Override(_CB_ForeignReaderHolds, (*) => true,
			_CB_OutwaitForeignReader)).Length)
	finally CB_PASTE_READER_WAIT_MS := Saved
	AssertEqual(50, Fewest, "a wait of nothing never pauses")
}
Test("clipboard bounds: a bound of nothing waits for nothing (clipboard-bounds)", _CBB_NoBoundIsNoWait)

_CBB_AForeignReaderIsAskedAgain() {
	Asks := { N: 0 }
	Pauses := _CBB_Pauses(() => _MWT_Override(_CB_ForeignReaderHolds, (*) => ++Asks.N <= 2, _CB_OutwaitForeignReader))
	AssertEqual("10,10", _NIL_Join(Pauses), "one pause for each time the reader still held it")
}
Test("clipboard bounds: a foreign reader is looked at again every 10 ms (clipboard-bounds)",
	_CBB_AForeignReaderIsAskedAgain)

; The delays given to SetTimer for Callback while Body runs.
_CBB_Timers(Callback, Body) {
	Delays := []
	Note(Self, Fn := 0, Delay := 250, *) {
		if Fn == Callback
			Delays.Push(Delay)
	}
	_MWT_Override(SetTimer, Note, Body)
	return Delays
}

_CBB_RetriesAreArmedOnce() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(false, 501)
		Delays := _CBB_Timers(CB_RetryRestoreDebt, () => _CBT_Debt(State))
		AssertEqual("-50", _NIL_Join(Delays), "a refused restore is tried again once, 50 ms later")
	}
	Wake := (*) => 0
	AssertEqual("-10", _NIL_Join(_CBB_Timers(Wake, () => _TextSenderNativeSchedule(Wake))),
		"the editor worker is asked again once, 10 ms later")
}
Test("clipboard bounds: a refused restore and the editor poll are armed once (clipboard-bounds)",
	_CBB_RetriesAreArmedOnce)

_CBB_TheMonitorsFormatsAreNamed() {
	Asked := []
	Register := _MSC_Target("user32", "RegisterClipboardFormatW")
	_MSC_Recorded(DllCall, _CB_IsConcealed, (Args) => _MSC_Is(Args, Register) ? (Asked.Push(Args[3]), 0) : 0)
	AssertEqual("ExcludeClipboardContentFromMonitorProcessing,CanIncludeInClipboardHistory,CanUploadToCloudClipboard",
		_NIL_Join(Asked), "the names Windows documents for its history, its cloud and the clipboard managers")
}
Test("clipboard bounds: a private payload is known by the three names Windows documents (clipboard-bounds)",
	_CBB_TheMonitorsFormatsAreNamed)
