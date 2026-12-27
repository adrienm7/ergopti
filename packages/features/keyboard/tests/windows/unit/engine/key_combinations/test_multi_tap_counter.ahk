; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_multi_tap_counter.ahk

; ==============================================================================
; MODULE: Multi-Tap Counter Contract
; DESCRIPTION:
; What the counter behind the double taps and the tap dance answers outside the
; shared vectors: the settings and ids it refuses, with the caller named in the
; error, and what it holds before a first tap, at the exact edge of its window
; and after a run was forgotten. A run kept by mistake turns a plain press into
; a double tap.
; ==============================================================================

#Requires AutoHotkey v2.0

; The error these settings or this id raise, or 0.
_MTCC_RefusedSettings(WindowMs, MaxCount) {
	try MultiTapCounter(WindowMs, MaxCount)
	catch as Err
		return Err
	return 0
}

_MTCC_RefusedId(Counter, Id) {
	try Counter.Tap(Id, 0)
	catch as Err
		return Err
	return 0
}

_MTCC_AssertPending(Expected, Counter, NowMs, Context) {
	Pending := Counter.Pending(NowMs)
	AssertEqual(Expected[1], Pending["id"], Context . ": id")
	AssertEqual(Expected[2], Pending["count"], Context . ": count")
	AssertEqual(Expected[3], Pending["deadline"], Context . ": deadline")
}

_MTCC_RefusesBadSettings() {
	for Bad in [0, -5, 1.5, "300", ""] {
		Err := _MTCC_RefusedSettings(Bad, 2)
		AssertTrue(Err is ValueError, "a window of '" . Bad . "' is refused")
		AssertEqual("multi_tap: WindowMs must be a positive whole number, got " . Bad, Err.Message)
		Err := _MTCC_RefusedSettings(300, Bad)
		AssertTrue(Err is ValueError, "a maximum of '" . Bad . "' is refused")
		AssertEqual("multi_tap: MaxCount must be a positive whole number, got " . Bad, Err.Message)
	}
	Shortest := MultiTapCounter(1, 1)
	AssertEqual(1, Shortest.Tap("a", 10), "the shortest window and run are valid settings")
	AssertEqual(1, Shortest.Tap("a", 11), "a run of one starts again at each tap")
}
Test("multi-tap counter: a window or a maximum that is no positive whole number is refused", _MTCC_RefusesBadSettings)

_MTCC_RefusesBadIds() {
	Counter := MultiTapCounter(300, 2)
	for Bad in ["", 65] {
		Err := _MTCC_RefusedId(Counter, Bad)
		AssertTrue(Err is ValueError, "the id '" . Bad . "' is refused")
		AssertEqual("multi_tap: tap id required", Err.Message)
	}
	AssertEqual(1, Counter.Tap("mutated", 0), "any other text is an id")
}
Test("multi-tap counter: a tap without an id is refused", _MTCC_RefusesBadIds)

; The line of the call that was wrong, not one inside the counter: the log of a
; refused setting otherwise names the counter for every caller.
_MTCC_RefusalNamesItsCaller() {
	Counter := MultiTapCounter(300, 2)
	Line := 0, Err := 0
	try {
		Line := A_LineNumber + 1
		MultiTapCounter(0, 2)
	} catch as Err
		AssertEqual(Line . " MultiTapCounter.Prototype.__New", Err.Line . " " . Err.What, "a refused window")
	AssertTrue(IsObject(Err), "the window was refused")
	Err := 0
	try {
		Line := A_LineNumber + 1
		MultiTapCounter(300, 0)
	} catch as Err
		AssertEqual(Line . " MultiTapCounter.Prototype.__New", Err.Line . " " . Err.What, "a refused maximum")
	AssertTrue(IsObject(Err), "the maximum was refused")
	Err := 0
	try {
		Line := A_LineNumber + 1
		Counter.Tap("", 0)
	} catch as Err
		AssertEqual(Line, Err.Line, "a refused id")
	AssertTrue(IsObject(Err), "the id was refused")
}
Test("multi-tap counter: a refusal points at the call that was wrong", _MTCC_RefusalNamesItsCaller)

_MTCC_NothingRunsBeforeTheFirstTap() {
	Counter := MultiTapCounter(300, 2)
	_MTCC_AssertPending(["", 0, ""], Counter, 0, "a new counter")
	AssertEqual("", Counter.LastMs, "a new counter holds no time")
	Counter.Released(50)
	AssertEqual("", Counter.LastMs, "a release with no run opens no window")
	_MTCC_AssertPending(["", 0, ""], Counter, 60, "after a release with no run")
}
Test("multi-tap counter: nothing is pending before a first tap", _MTCC_NothingRunsBeforeTheFirstTap)

_MTCC_WindowEdge() {
	Counter := MultiTapCounter(300, 3)
	Counter.Tap("a", 1000)
	_MTCC_AssertPending(["a", 1, 1300], Counter, 1300, "at the last moment of the window")
	_MTCC_AssertPending(["", 1, ""], Counter, 1301, "just after it")
	AssertEqual(2, Counter.Tap("a", 1300), "a tap at the last moment continues the run")
	AssertEqual(1, Counter.Tap("a", 1601), "a tap just after it starts another")
}
Test("multi-tap counter: the window is open up to its last millisecond", _MTCC_WindowEdge)

_MTCC_ForgottenRunLeavesNothing() {
	for Way in ["Interrupt", "Reset"] {
		Counter := MultiTapCounter(300, 3)
		Counter.Tap("a", 1000)
		Counter.Tap("a", 1100)
		Counter.%Way%()
		_MTCC_AssertPending(["", 0, ""], Counter, 1100, Way)
		AssertEqual("", Counter.LastMs, Way . " forgets the time of the last tap")
		AssertEqual(1, Counter.Tap("a", 1150), Way . ": the next tap is a first tap")
	}
}
Test("multi-tap counter: an interrupted or reset run leaves nothing behind", _MTCC_ForgottenRunLeavesNothing)
