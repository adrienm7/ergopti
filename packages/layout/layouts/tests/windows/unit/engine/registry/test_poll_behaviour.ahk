; tests/unit/layouts/engine/registry/test_poll_behaviour.ahk

; ==============================================================================
; MODULE: Layout Poll Behavior Tests
; DESCRIPTION:
; The exact limits of layouts/engine/registry/poll_helper.ahk: how long the user
; must be idle, which poll forgets or keeps a candidate layout, when the number
; row is evaluated again, and the state one refused reload leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; One decision on layout Hkl from Last and Pending; returns "verdict last pending".
_LPB_Decide(Hkl, Last, Pending, IdleMs := 400, Hse := 0, Prefix := 0, Suspended := false, Blacklisted := false) {
	Verdict := _ShouldReloadForHkl(Hkl, &Last, &Pending, Suspended, Blacklisted, Hse, Prefix, IdleMs)
	return (Verdict ? "reload " : "wait ") . Last . " " . Pending
}

_LPB_DecisionEdges() {
	AssertEqual("reload 2 2", _LPB_Decide(2, 1, 2), "idle for exactly 400 ms is quiet")
	AssertEqual("wait 1 2", _LPB_Decide(2, 1, 2, 399), "one millisecond less is typing; the candidate is kept")
	AssertEqual("wait 1 2", _LPB_Decide(2, 1, 2, 400, 1), "an expansion in flight")
	AssertEqual("wait 1 2", _LPB_Decide(2, 1, 2, 400, 0, 1), "a prefix in flight")
	AssertEqual("wait 1 3", _LPB_Decide(3, 1, 2), "another layout is a new candidate, not a confirmation")
	AssertEqual("wait 1 2", _LPB_Decide(0, 1, 2), "an unreadable layout keeps the candidate")
	AssertEqual("wait 1 0", _LPB_Decide(1, 1, 2), "the first layout back forgets it")
	AssertEqual("wait 0 0", _LPB_Decide(0, 0, 2), "still unread: no baseline")
	AssertEqual("wait 5 0", _LPB_Decide(5, 0, 2), "the first layout read is the baseline")
	AssertEqual("wait 0 2", _LPB_Decide(5, 0, 2, 400, 0, 0, true), "a paused driver adopts nothing")
	AssertEqual("wait 0 2", _LPB_Decide(5, 0, 2, 400, 0, 0, false, true), "nor in a blacklisted application")
}
Test("layout poll behavior: a layout is confirmed by two quiet polls in a row", _LPB_DecisionEdges)

; Runs Body(Calls, Port) with the driver's probed layout 0x100 and a port that
; records its calls, then restores the poll's globals.
_LPB_WithPoll(Body, Fits := false) {
	global _LAST_KEYBOARD_HKL, _PENDING_KEYBOARD_HKL, _LayoutPollRetry
	Saved := [IsSet(_LAST_KEYBOARD_HKL) ? _LAST_KEYBOARD_HKL : unset, IsSet(_PENDING_KEYBOARD_HKL) ? _PENDING_KEYBOARD_HKL : unset,
		_LayoutPollRetry]
	Calls := []
	Port := Map("needs_reload", (Hkl) => (Calls.Push("needs " . Hkl), !Fits), "reload", (Refused) => (Calls.Push("reload"), false),
		"pending", () => false, "veto_honored", () => true, "now", () => 7000, "notify", () => Calls.Push("notify"),
		"number_row", (Hkl) => Calls.Push("row " . Hkl))
	_LAST_KEYBOARD_HKL := 256, _PENDING_KEYBOARD_HKL := 0, _LayoutPollRetry := _LayoutPollNewRetry(0)
	try Body.Call(Calls, Port)
	finally {
		_LAST_KEYBOARD_HKL := Saved.Has(1) ? Saved[1] : unset
		_PENDING_KEYBOARD_HKL := Saved.Has(2) ? Saved[2] : unset
		_LayoutPollRetry := Saved[3]
	}
}

_LPB_Take(Calls) {
	Text := ""
	for Call in Calls
		Text .= (A_Index == 1 ? "" : "|") . Call
	Calls.Length := 0
	return Text
}

_LPB_Tick(Port, Hkl, Suspended := false) => LayoutPollTick(Hkl, Suspended, false, 0, 0, 5000, false, Port)

_LPB_Adopts() => _LPB_WithPoll(_LPB_AdoptsBody, true)
_LPB_AdoptsBody(Calls, Port) {
	global _LAST_KEYBOARD_HKL, _PENDING_KEYBOARD_HKL
	AssertFalse(_LPB_Tick(Port, 256))
	AssertEqual("", _LPB_Take(Calls), "the same layout asks nothing")
	AssertFalse(_LPB_Tick(Port, 0))
	AssertEqual("", _LPB_Take(Calls), "nor does an unreadable one")
	AssertEqual(256, _LAST_KEYBOARD_HKL)
	_PENDING_KEYBOARD_HKL := 999
	AssertFalse(_LPB_Tick(Port, 512))
	AssertEqual("row 512|needs 512", _LPB_Take(Calls), "a new layout has its number row evaluated first")
	AssertEqual(512, _LAST_KEYBOARD_HKL, "a layout the registrations fit is adopted at once")
	AssertEqual(0, _PENDING_KEYBOARD_HKL)
	Port.Delete("number_row")
	AssertFalse(_LPB_Tick(Port, 256))
	AssertEqual("needs 256", _LPB_Take(Calls), "without a number-row port the poll still follows")
}
Test("layout poll behavior: a layout the registrations fit is followed without a reload", _LPB_Adopts)

_LPB_Refused() => _LPB_WithPoll(_LPB_RefusedBody)
_LPB_RefusedBody(Calls, Port) {
	global _LAST_KEYBOARD_HKL, _PENDING_KEYBOARD_HKL, _LayoutPollRetry
	_LPB_Tick(Port, 512)
	AssertEqual(512, _PENDING_KEYBOARD_HKL, "seen once")
	AssertFalse(_LPB_Tick(Port, 512, true), "a paused driver never reloads")
	AssertEqual("256 0", _LAST_KEYBOARD_HKL . " " . _PENDING_KEYBOARD_HKL, "and forgets the candidate")
	_LPB_Take(Calls)
	_LPB_Tick(Port, 512), _LPB_Tick(Port, 512)
	AssertContains(_LPB_Take(Calls), "|reload", "confirmed: one reload is tried")
	AssertEqual("512 1 7000 5000 0", _LayoutPollRetry["hkl"] . " " . _LayoutPollRetry["attempts"] . " "
		. _LayoutPollRetry["refused_at"] . " " . _LayoutPollRetry["wait_ms"] . " " . _LayoutPollRetry["gave_up"],
		"a first refusal waits five seconds")
	AssertEqual("256 0", _LAST_KEYBOARD_HKL . " " . _PENDING_KEYBOARD_HKL)
	; A refusal that lands after the user left that layout spends nothing on the new one.
	Late := _LayoutPollRetry
	_LPB_Tick(Port, 768)
	_LayoutPollRefused(Late, 256, Port, "an exit gate")
	AssertEqual("768 0 0", _LayoutPollRetry["hkl"] . " " . _LayoutPollRetry["attempts"] . " " . _LayoutPollRetry["wait_ms"])
	AssertEqual(5000, Late["wait_ms"])
	AssertFalse(InStr(_LPB_Take(Calls), "notify"), "nothing was abandoned")
	; The veto OnExit would force through ends the attempts at once.
	Port["veto_honored"] := () => false
	_LPB_Tick(Port, 768), _LPB_Tick(Port, 768)
	AssertEqual("row 768|needs 768|row 768|needs 768|notify", _LPB_Take(Calls),
		"once confirmed, the user is told and no reload is tried")
	AssertTrue(_LayoutPollRetry["gave_up"])
	_LPB_Tick(Port, 768), _LPB_Tick(Port, 768)
	AssertFalse(InStr(_LPB_Take(Calls), "notify"), "told once")
}
Test("layout poll behavior: a refused reload waits, a late refusal or the last veto spends no attempt", _LPB_Refused)

; The user pauses the driver while the poll is deciding: at every step the
; reload is dropped, spends no attempt and is decided again after the pause.
_LPB_PausedMeanwhile() => _LPB_WithPoll(_LPB_PausedMeanwhileBody)
_LPB_PausedMeanwhileBody(Calls, Port) {
	global _LAST_KEYBOARD_HKL, _LayoutPollRetry
	for Step in ["", "pending", "now", "veto_honored"] {
		_LAST_KEYBOARD_HKL := 512, _LayoutPollRetry := _LayoutPollNewRetry(512)
		Paused := Port.Clone()
		if Step == ""
			Suspend(true)
		else
			Paused[Step] := _LPB_PauseThen.Bind(Port[Step])
		try AssertFalse(_LayoutPollReload(512, 256, Paused), "no reload once paused: " . Step)
		finally Suspend(false)
		AssertEqual("", _LPB_Take(Calls), "none is asked for: " . Step)
		AssertEqual("256 0", _LAST_KEYBOARD_HKL . " " . _LayoutPollRetry["attempts"], "the switch is decided again later: " . Step)
	}
	_LAST_KEYBOARD_HKL := 512, _LayoutPollRetry := _LayoutPollNewRetry(512)
	_LayoutPollReload(512, 256, Port)
	AssertEqual("reload", _LPB_Take(Calls), "control: without a pause it is tried")
}
_LPB_PauseThen(Answer) {
	Suspend(true)
	return Answer.Call()
}
Test("layout poll behavior: a pause that lands during the decision drops the reload", _LPB_PausedMeanwhile)
