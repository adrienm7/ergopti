; tests/unit/ai/api/test_remote_access_deadline.ahk

; ==============================================================================
; MODULE: Remote Access Token Deadline
; DESCRIPTION:
; How a request waiting for its access token ends: its deadline comes due early,
; late or after the request left, or the token settles just before or at the
; last millisecond. The reservation, registry and clock are those of
; test_remote_access_wait.ahk; no request leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The deadline tick =======
; ====================================
; ====================================

; Registers a request waiting on a deadline that only records its ticks.
_LRAW_Waiting(Registry, Elapsed, Timeout, Ticks) {
	Reservation := _LRAW_Reserve(Registry, Elapsed, Timeout)
	Reservation["access_deadline"] := (*) => Ticks.Push(1)
	return Reservation
}

_LRAW_DeadlineBoundary() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		for Elapsed in [400, 450] {
			Heard := _LRAW_Heard(), Ticks := []
			Reservation := _LRAW_Waiting(Registry, Elapsed, 400, Ticks)
			_LLMRemote_AccessDeadline(_LRAW_ID, Reservation, Heard.OnFail)
			AssertEqual(1, Heard.Fails.Length, "a spent budget ends the wait at " . Elapsed)
			AssertEqual("timeout", Heard.Fails[1]["reason"])
			AssertFalse(Registry.Has(_LRAW_ID))
		}
		; A tick that comes early waits the rest of the budget, once
		for Left in [1, 20] {
			Heard := _LRAW_Heard(), Ticks := []
			Reservation := _LRAW_Waiting(Registry, 400 - Left, 400, Ticks)
			Tick := Reservation["access_deadline"]
			try {
				_LLMRemote_AccessDeadline(_LRAW_ID, Reservation, Heard.OnFail)
				AssertEqual(0, Heard.Fails.Length, Left . " ms left: the wait goes on")
				AssertTrue(Registry.Has(_LRAW_ID))
				_LRAW_Until(() => Ticks.Length > 0, Left . " ms left: the deadline is armed again")
				_LRAW_Elapse(80)
				AssertEqual(1, Ticks.Length, Left . " ms left: once")
			} finally SetTimer(Tick, 0)
		}
	}
}
Test("remote access deadline: an early tick waits the rest, a due one ends the wait", _LRAW_DeadlineBoundary)

_LRAW_DeadlineShortestRest() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		Heard := _LRAW_Heard()
		Reservation := _LRAW_Waiting(Registry, 0, 400, [])
		Periods := _LRAW_LastMillisecond(() => _LLMRemote_AccessDeadline(_LRAW_ID, Reservation, Heard.OnFail))
		AssertEqual("-1", _LMCT_Joined(Periods), "armed again once, for the time left")
		AssertEqual(0, Heard.Fails.Length, "the wait goes on")
	}
}
Test("remote access deadline: an early tick with one millisecond left waits no longer", _LRAW_DeadlineShortestRest)

_LRAW_DeadlineWithoutWait() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		Heard := _LRAW_Heard(), Ticks := []
		; A wait already settled: its late tick must not fail the sent request
		Settled := _LRAW_Reserve(Registry, 500, 400)
		_LLMRemote_AccessDeadline(_LRAW_ID, Settled, Heard.OnFail)
		AssertEqual(0, Heard.Fails.Length, "a settled wait's late tick fails nothing")
		AssertTrue(Registry.Has(_LRAW_ID), "and keeps the sent request")

		Cancelled := _LRAW_Waiting(Registry, 0, 400, Ticks)
		Cancelled["cancelled"] := true
		_LLMRemote_AccessDeadline(_LRAW_ID, Cancelled, Heard.OnFail)
		AssertFalse(Registry.Has(_LRAW_ID), "a canceled request leaves on its tick")
		AssertEqual(0, Heard.Fails.Length, "in silence")

		Old := _LRAW_Waiting(Registry, 500, 400, Ticks)
		Successor := _LRAW_Reserve(Registry, 0, 400)
		_LLMRemote_AccessDeadline(_LRAW_ID, Old, Heard.OnFail)
		AssertEqual(ObjPtr(Successor), ObjPtr(Registry[_LRAW_ID]), "a replaced request's tick leaves its successor")
		AssertEqual(0, Heard.Fails.Length)

		; Withdrawn while the budget is read: nothing is armed again
		Leaving := _LRAW_Waiting(Registry, 0, 10, Ticks)
		Leaving.OnTimeout := (*) => Registry.Delete(_LRAW_ID)
		Tick := Leaving["access_deadline"]
		try {
			_LLMRemote_AccessDeadline(_LRAW_ID, Leaving, Heard.OnFail)
			_LRAW_Elapse(60)
			AssertEqual(0, Ticks.Length, "a request withdrawn meanwhile arms no further tick")
		} finally SetTimer(Tick, 0)
	}
}
Test("remote access deadline: a tick without its waiting request does nothing", _LRAW_DeadlineWithoutWait)

_LRAW_DeadlineUnarmableDelay() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		Reservation := _LRAW_Waiting(Registry, 0, 0x100000000, [])
		Thrown := ""
		try _LLMRemote_AccessDeadline(_LRAW_ID, Reservation, (*) => 0)
		catch ValueError as Err
			Thrown := Err.Message
		AssertContains(Thrown, "LLM access wait deadline refuses a timer delay", "the refusal names its timer")
	}
}
Test("remote access deadline: a delay no timer can hold is refused by name", _LRAW_DeadlineUnarmableDelay)





; =====================================
; =====================================
; ======= 2/ Resuming a request =======
; =====================================
; =====================================

_LRAW_ResumeBoundary() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		for Row in [[399, 1, 0], [400, 0, 1]] {
			Heard := _LRAW_Heard(), Ticks := []
			Reservation := _LRAW_Waiting(Registry, Row[1], 400, Ticks)
			Tick := Reservation["access_deadline"]
			SetTimer(Tick, -20)
			try {
				_LLMRemote_ResumeAfterAccess(_LRAW_ID, Reservation, Heard.OnFail, Heard.Dispatch, true, 0)
				AssertEqual(Row[2], Heard.Dispatched, "dispatches after " . Row[1] . " of 400 ms")
				AssertEqual(Row[3], Heard.Fails.Length, "failures after " . Row[1] . " of 400 ms")
				if Row[3]
					AssertEqual("timeout", Heard.Fails[1]["reason"])
				AssertFalse(Reservation.Has("access_deadline"))
				_LRAW_Elapse(60)
				AssertEqual(0, Ticks.Length, "a resumed request hears no deadline")
			} finally SetTimer(Tick, 0)
		}
	}
}
Test("remote access resume: a token in time is sent, a token at the deadline is not", _LRAW_ResumeBoundary)

_LRAW_ResumeRefused() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		Heard := _LRAW_Heard()
		Reservation := _LRAW_Reserve(Registry, 0, 400)
		_LLMRemote_ResumeAfterAccess(_LRAW_ID, Reservation, Heard.OnFail, Heard.Dispatch, false, Map("status", 403))
		AssertEqual(0, Heard.Dispatched, "a refused exchange sends nothing")
		AssertEqual(1, Heard.Fails.Length, "and is told once")
		AssertEqual("token_exchange", Heard.Fails[1]["reason"])
		AssertEqual(403, Heard.Fails[1]["status"])
		AssertFalse(Registry.Has(_LRAW_ID))

		Cancelled := _LRAW_Reserve(Registry, 0, 400)
		Cancelled["cancelled"] := true
		_LLMRemote_ResumeAfterAccess(_LRAW_ID, Cancelled, Heard.OnFail, Heard.Dispatch, true, 0)
		AssertEqual(0, Heard.Dispatched, "a canceled request is not sent")
		AssertEqual(1, Heard.Fails.Length, "and says nothing")
		AssertFalse(Registry.Has(_LRAW_ID), "and leaves the registry")
	}
}
Test("remote access resume: a refusal is told once and a canceled request stays silent", _LRAW_ResumeRefused)

_LRAW_ResumeCallbackFault() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		_LRAW_WithRegistry(_Body)
		_Body(Registry) {
			global _LRAW_ID
			_Raise(*) {
				throw Error("the caller failed")
			}
			Reservation := _LRAW_Reserve(Registry, 0, 400)
			_LLMRemote_ResumeAfterAccess(_LRAW_ID, Reservation, _Raise, (*) => 0, false, 0)
			Named := 0
			for Line in Lines
				Named += InStr(Line, "Callback 'on_fail' raised: the caller failed", true) > 0
			AssertEqual(1, Named, "a failing caller is logged by the callback's name")
		}
	}
}
Test("remote access resume: a caller that raises is logged by its callback", _LRAW_ResumeCallbackFault)
