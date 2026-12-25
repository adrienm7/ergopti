; tests/unit/diagnostics/ui/field_check/test_network_check_polls.ahk

; ==============================================================================
; MODULE: Network Check Poll Tests (Windows)
; DESCRIPTION:
; The PAC and request polls over stand-in native objects.
; ==============================================================================

#Requires AutoHotkey v2.0

; A byte array answering as the WinHTTP response body does.
class _NCP_Body {
	__New(Size) {
		this.Size := Size
	}
	MaxIndex() => this.Size - 1
	__Item[Index] => Mod(Index, 251)
}

_NCP_Whr(Done, Status, Size, Log) {
	Whr := {Status: Status, ResponseBody: _NCP_Body(Size)}
	Whr.DefineProp("WaitForResponse", {Call: (Self, Timeout) => Done})
	Whr.DefineProp("Abort", {Call: (Self) => Log.Push("abort")})
	return Whr
}

_NCP_PacAnswers() {
	Log := [], Got := []
	Callback := (Status, Bytes) => Got.Push(Status, Bytes)
	State := {Poll: (*) => 0}
	_NetworkCheck_PollPac(_NCP_Whr(true, 201, 3, Log), 0, Callback, State)
	AssertEqual(0, State.Poll, "settled")
	AssertEqual(201, Got[1], "a response past the deadline is still read")
	AssertEqual(3, Got[2].Size)
	AssertEqual(2, NumGet(Got[2], 2, "UChar"))
	_NetworkCheck_PollPac(_NCP_Whr(true, 200, NetworkCheck_PacMaxBytes() + 9, Log), 0, Callback, State)
	AssertEqual(NetworkCheck_PacMaxBytes() + 1, Got[4].Size, "one byte past the ceiling is enough to refuse it")
	_NetworkCheck_PollPac(_NCP_Whr(false, 200, 3, Log), A_TickCount - 1, Callback, State)
	AssertEqual(0, Got[5])
	AssertEqual("", Got[6])
	AssertEqual("abort", Log[1])
	Broken := {}
	Broken.DefineProp("WaitForResponse", {Call: (Self, Timeout) => true})
	_NetworkCheck_PollPac(Broken, 0, Callback, State)
	AssertEqual(0, Got[7], "an unreadable response is a failed request")
}
Test("network polls: a PAC answer is read, capped or reported as failed", _NCP_PacAnswers)

_NCP_PacPending() {
	Log := [], Got := [], Ticks := {Count: 0}
	Tick := () => Ticks.Count += 1
	State := {Poll: Tick}
	try {
		_NetworkCheck_PollPac(_NCP_Whr(false, 200, 3, Log), A_TickCount + 60000, (*) => Got.Push(1), State)
		Started := A_TickCount
		while !Ticks.Count && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(20)  ; host-bound: the timer under test fires on the message loop
	} finally
		SetTimer(Tick, 0)
	AssertEqual(1, Ticks.Count, "polls again before the deadline")
	AssertEqual(0, Got.Length)
	Failed := []
	_NetworkCheck_FetchPac("u", (Status, Bytes) => Failed.Push(Status, Bytes), _NCP_Raise)
	AssertEqual(0, Failed[1])
	AssertEqual("", Failed[2])
}
Test("network polls: a pending PAC is polled again and a refused one fails", _NCP_PacPending)

_NCP_Raise(*) {
	throw Error("no object")
}

_NCP_Request(Completed, Aborted, Status, Receipt := 0) {
	return {Completed: Completed, Aborted: Aborted, Status: Status, NativeReceipt: Receipt}
}

_NCP_RequestResults() {
	Got := []
	Callback := (Result) => Got.Push(Result)
	for Sample in [[true, false, 100, true], [true, false, 99, false], [true, true, 200, false]] {
		State := {Poll: (*) => 0}
		_NetworkCheck_PollRequest(_NCP_Request(Sample[1], Sample[2], Sample[3]), A_TickCount, Callback, State)
		Result := Got[Got.Length]
		AssertEqual(Sample[4], !!Result["ok"], "case " . A_Index)
		AssertEqual(Sample[3], Result["status"])
		AssertEqual(Sample[2], !!Result["timed_out"])
		AssertEqual("", Result["stage"])
		AssertEqual(0, State.Poll)
	}
	Receipt := Map("stage", "tls", "tls_status", "bad", "detail", "secret")
	_NetworkCheck_PollRequest(_NCP_Request(true, false, 0, Receipt), A_TickCount, Callback, {Poll: 0})
	Result := Got[4]
	AssertEqual("tls|bad", Result["stage"] . "|" . Result["tls_status"])
	AssertFalse(Result.Has("detail"), "the receipt's detail never travels")
	AssertEqual(5, Result.Count)
}
Test("network polls: a request's result comes from its own receipt", _NCP_RequestResults)

_NCP_RequestPending() {
	global NETWORK_CHECK_REQUEST_TIMEOUT_MS
	Got := [], Ticks := {Count: 0}
	Tick := () => Ticks.Count += 1
	try {
		_NetworkCheck_PollRequest(_NCP_Request(false, false, 0), A_TickCount - NETWORK_CHECK_REQUEST_TIMEOUT_MS - 1000,
			(Result) => Got.Push(Result), {Poll: Tick})
		Started := A_TickCount
		while !Ticks.Count && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(20)  ; host-bound: the timer under test fires on the message loop
	} finally
		SetTimer(Tick, 0)
	AssertEqual(0, Got.Length, "the grace past the timeout still waits")
	AssertEqual(1, Ticks.Count)
	_NetworkCheck_PollRequest(_NCP_Request(false, false, 0), A_TickCount - NETWORK_CHECK_REQUEST_TIMEOUT_MS - 2000,
		(Result) => Got.Push(Result), {Poll: Tick})
	AssertFalse(Got[1]["ok"], "past the grace it settles")
}
Test("network polls: an unfinished request is polled until its grace ends", _NCP_RequestPending)
