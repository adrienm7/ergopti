; tests/unit/core/lifecycle/engine/reload/test_deferral_limits.ahk

; ==============================================================================
; MODULE: Reload Deferral Limit Tests
; DESCRIPTION:
; How long a reload waits for a configuration write, what it logs, and the
; state a timer that was refused leaves behind. The queue itself is in
; test_deferral.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(State, Lines) on an empty queue, then puts the runner's own back.
_RDL_With(Body) {
	global _LOGGER_DEDUP_KEY
	State := _ReloadDeferralState(), Saved := State.Clone()
	State["armed"] := false, State["attempts"] := 0
	Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(State, Lines)
	finally {
		LoggerClearTestSink()
		for Key, Value in Saved
			State[Key] := Value
	}
}

_RDL_TenSeconds(State, Lines) {
	Delays := [], Fired := 0, Retries := 0
	Arm := (Callback, DelayMs) => (Delays.Push(DelayMs), Pending := Callback)
	Pending := 0
	while ReloadDeferralQueue(() => Retries += 1, Arm) {
		AssertEqual(1, State["armed"])
		Pending.Call("ignored")
		AssertEqual(0, State["armed"], "the queue is free before the retry asks")
		if Delays.Length > 200
			throw Error("the wait has no bound")
	}
	AssertEqual(100, Delays.Length, "a hundred attempts")
	AssertEqual(100, Retries)
	for Delay in Delays
		AssertEqual(100, Delay, "a tenth of a second apart")
	AssertEqual(1, Lines.Length, "the wait is said once, not at each attempt")
	AssertContains(Lines[1], "Reload deferred: a configuration write is in progress; it runs when that write ends.")
	AssertEqual(0, State["attempts"], "the refusal ends this wait")
}
Test("reload deferral: a reload waits ten seconds for a write, no more (reload-deferral-limits)",
	() => _RDL_With(_RDL_TenSeconds))

_RDL_ARefusedTimer(State, Lines) {
	State["attempts"] := 40
	AssertEqual(0, ReloadDeferralQueue(() => 0, _RDL_NoTimer))
	AssertEqual(0, State["armed"])
	AssertEqual(0, State["attempts"], "the next request has the whole wait")
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "The deferred reload could not be scheduled: no timer.")
}
_RDL_NoTimer(*) {
	throw Error("no timer")
}
Test("reload deferral: a timer that is refused ends the wait and is logged (reload-deferral-limits)",
	() => _RDL_With(_RDL_ARefusedTimer))

_RDL_AJoinedRequest(State, Lines) {
	State["armed"] := true, State["attempts"] := 7
	AssertEqual(1, ReloadDeferralQueue(() => 0, _RDL_NoTimer), "a queued reload is joined, not armed again")
	AssertEqual(7, State["attempts"], "a request that joins costs no attempt")
	ReloadDeferralSettle()
	AssertEqual(0, State["attempts"])
	Message := ""
	try ReloadDeferralQueue("retry", _RDL_NoTimer)
	catch TypeError as Err
		Message := Err.Message
	AssertEqual("A deferred reload needs a callable retry.", Message)
}
Test("reload deferral: a request joins the queued reload for free (reload-deferral-limits)",
	() => _RDL_With(_RDL_AJoinedRequest))

_RDL_CriticalComesBack(State, Lines) {
	Seen := -1
	Previous := Critical("On")
	try {
		Inherited := A_IsCritical
		ReloadDeferralQueue(() => 0, (*) => Seen := A_IsCritical)
		AssertEqual(Inherited, A_IsCritical, "the caller's own thread settings are left alone")
		Critical("Off")
		State["armed"] := false
		ReloadDeferralQueue(() => 0, (*) => Seen := A_IsCritical)
		AssertEqual(0, Seen, "the timer is armed by an interruptible thread")
		AssertEqual(0, A_IsCritical)
	} finally Critical(Previous)
}
Test("reload deferral: the queue leaves the thread as it found it (reload-deferral-limits)",
	() => _RDL_With(_RDL_CriticalComesBack))
