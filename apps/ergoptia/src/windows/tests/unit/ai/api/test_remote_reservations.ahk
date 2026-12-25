; tests/unit/ai/api/test_remote_reservations.ahk

; ==============================================================================
; MODULE: Remote Request Reservations
; DESCRIPTION:
; Who owns a remote request: its initial state, its requester's say, the cap,
; and the one owner that may retire or fail it.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Admission and capacity =======
; =========================================
; =========================================

_LRL_RequesterAdmission() {
	AssertEqual(true, _LLMRemote_RequesterCurrent(0), "a standalone request is always wanted")
	for Row in [[true, true], [false, false], [2, false], ["1", false], [1.0, false], ["", false]]
		AssertEqual(Row[2], _LLMRemote_RequesterCurrent(((Value) => Value).Bind(Row[1])), "an owner answering " . Row[1])
	_LRL_Raised(() => _LLMRemote_RequesterCurrent(5), "a number is no owner")
	_LRL_Raised(() => _LLMRemote_RequesterCurrent(""), "an empty owner is none")
	_LRL_Run(_Body)
	_Body(Fx) {
		_LLMRemote_InvokeRequesterCurrent(() => false, _LRL_Heard.Bind(Fx, "on_success"), "on_success", "late")
		AssertEqual(0, Fx.Calls.Length, "a withdrawn owner hears nothing")
		_LLMRemote_InvokeRequesterCurrent(() => true, _LRL_Heard.Bind(Fx, "on_success"), "on_success", "demain", 7)
		_LRL_AssertSucceeded(Fx, "demain", "a live owner")
		AssertEqual(7, Fx.Calls[1].Args[2], "with every argument")
	}
}
Test("Remote launch: only an owner that says true is current", _LRL_RequesterAdmission)

_LRL_Reservation() {
	_LRL_Run(_Plain)
	_LRL_Run(_Owned)
	_LRL_Run(_Invalid)
	_Plain(Fx) {
		global _LLM_Remote_Async
		OnSuccess := (*) => 0, OnFail := (*) => 0
		Entry := _LLMRemote_ReserveRequest(61, OnSuccess, OnFail, 700, 123)
		AssertTrue(_LLM_Remote_Async[61] == Entry, "published under its id")
		AssertTrue(Entry["on_success"] == OnSuccess && Entry["on_fail"] == OnFail, "a standalone request's callbacks as given")
		for Key, Expected in Map("transport", "pending", "format", "", "model_id_at_dispatch", "", "cancelled", false,
				"start_tick", 123, "timeout_ms", 700, "requester_current", 0)
			AssertEqual(Expected, Entry[Key], "initial " . Key)
		Entry := _LLMRemote_ReserveRequest(62, OnSuccess, OnFail, 700, 123, _LRL_Resolved("gemini"))
		AssertEqual("gemini", Entry["format"], "the resolved format")
		AssertEqual("fx-model", Entry["model_id_at_dispatch"], "the resolved model")
	}
	_Owned(Fx) {
		Owner := { Live: true }
		Current := () => Owner.Live
		Entry := _LRL_Reserve(Fx, 63, 700, Current)
		AssertTrue(Entry["requester_current"] == Current, "the owner is kept")
		Entry["on_success"].Call("demain")
		_LRL_AssertSucceeded(Fx, "demain", "a live owner")
		Fx.Calls := []
		Entry["on_fail"].Call(_LLMRemote_FailInfo("timeout"))
		_LRL_AssertFailed(Fx, "timeout", "a live owner")
		Owner.Live := false
		Entry["on_success"].Call("late"), Entry["on_fail"].Call(0)
		AssertEqual(1, Fx.Calls.Length, "a withdrawn owner hears nothing more")
	}
	_Invalid(Fx) {
		global _LLM_Remote_Async
		for Bad in [5, "", "owner"] {
			Err := _LRL_Raised(_LRL_Reserve.Bind(Fx, 64, 700, Bad), "an owner that cannot be asked")
			AssertEqual("TypeError", Type(Err), "is a caller's mistake")
			AssertEqual("Remote requester admission must be callable or 0.", Err.Message, "said in words")
		}
		AssertFalse(_LLM_Remote_Async.Has(64), "nothing is reserved for it")
	}
}
Test("Remote launch: a reservation's initial state and its owner's say", _LRL_Reservation)

; The seventeenth request drops the oldest, not one before the cap is reached.
_LRL_ReservationCap() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT
		LLM_REMOTE_MAX_INFLIGHT := 2
		_LRL_Reserve(Fx, 71)
		_LRL_Reserve(Fx, 72)
		AssertEqual(2, _LLM_Remote_Async.Count, "two requests fit")
		AssertEqual(0, Fx.Calls.Length, "and none is dropped")
		_LRL_Reserve(Fx, 73)
		AssertEqual(2, _LLM_Remote_Async.Count, "the cap holds")
		AssertFalse(_LLM_Remote_Async.Has(71), "the oldest is dropped")
		_LRL_AssertFailed(Fx, "trimmed", "the dropped request")
	}
}
Test("Remote launch: a request past the cap drops the oldest one", _LRL_ReservationCap)

; Every reason a request is no longer wanted, one at a time, then the two
; ways an owner's own answer can withdraw it.
_LRL_Admission() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		Entry := _LRL_Reserve(Fx, 81)
		AssertEqual(true, _LLMRemote_RequestAdmitted(81, Entry), "a live request")
		AssertEqual(false, _LLMRemote_RequestAdmitted(82, Entry), "another id")
		AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry.Clone()), "another reservation")
		Suspend(true)
		try AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry), "a paused driver")
		finally Suspend(false)
		Entry["cancelled"] := true
		AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry), "a cancelled request")
		Entry["cancelled"] := false
		Entry["requester_current"] := () => false
		AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry), "a withdrawn owner")
		Entry["requester_current"] := () => (Entry["cancelled"] := true, true)
		AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry), "an owner that cancels while asked")
		Entry["cancelled"] := false
		Entry["requester_current"] := () => (_LLM_Remote_Async.Delete(81), true)
		AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry), "an owner that retires it while asked")
		_LLM_Remote_Async[81] := Entry
		Entry["requester_current"] := () => (Suspend(true), true)
		try AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry), "an owner that pauses the driver while asked")
		finally Suspend(false)
		Entry["requester_current"] := 0
		Owner := _LRL_Exchange(Fx, 81, Entry)
		AssertEqual(true, _LLMRemote_RequestAdmitted(81, Entry), "a live exchange")
		_LLMRemote_BackboardRetire(Owner)
		Entry["backboard_exchange"] := Owner
		AssertEqual(false, _LLMRemote_RequestAdmitted(81, Entry), "a retired exchange")
	}
}
Test("Remote launch: every reason a request is no longer wanted", _LRL_Admission)

_LRL_Retirement() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_RetryOf
		Entry := _LRL_Reserve(Fx, 91)
		AssertEqual(true, _LLMRemote_RequestOwns(91, Entry), "its own reservation")
		AssertEqual(false, _LLMRemote_RequestOwns(91, Entry.Clone()), "a copy is not it")
		AssertEqual(false, _LLMRemote_RequestOwns(90, Entry), "nor another id")
		_LLM_Remote_RetryOf[10] := 91, _LLM_Remote_RetryOf[11] := 91, _LLM_Remote_RetryOf[12] := 92
		Entry["access_deadline"] := () => 0
		AssertEqual(false, _LLMRemote_DeleteOwned(91, Entry.Clone()), "a copy retires nothing")
		AssertEqual(false, _LLMRemote_DeleteOwned(90, Entry), "nor another id")
		AssertTrue(_LLM_Remote_Async.Has(91) && _LLM_Remote_RetryOf.Has(10), "all is still there")
		AssertTrue(Entry.Has("access_deadline"), "with its access deadline")
		AssertEqual(true, _LLMRemote_DeleteOwned(91, Entry), "its owner retires it")
		AssertFalse(_LLM_Remote_Async.Has(91), "it is gone")
		AssertFalse(Entry.Has("access_deadline"), "with its access deadline")
		AssertFalse(_LLM_Remote_RetryOf.Has(10) || _LLM_Remote_RetryOf.Has(11), "and the ids it answered for")
		AssertEqual(92, _LLM_Remote_RetryOf[12], "not another request's")
		AssertEqual(false, _LLMRemote_DeleteOwned(91, Entry), "once")
	}
}
Test("Remote launch: only a request's owner retires it, with what it holds", _LRL_Retirement)

; Retiring a stage's request ends its exchange when the request was cancelled
; or its transport aborted, unless its outcome is still to be delivered.
_LRL_RetiredStage() {
	for Row in [["cancelled", false, true, false], ["cancelled", true, true, false], ["aborted", false, true, false],
			["aborted", true, true, true], ["settled", false, true, true], ["cancelled", false, false, true]]
		_LRL_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		global _LLM_Remote_Async, _LLM_Remote_BackboardExchanges
		Entry := _LRL_Reserve(Fx, 95)
		Owner := _LRL_Exchange(Fx, 95, Entry)
		Entry["http"] := _LRL_NewHttp(Fx)
		if Row[1] == "cancelled"
			Entry["cancelled"] := true
		if Row[1] == "aborted"
			Entry["http"].Aborted := true
		if !Row[3]
			_LLM_Remote_Async[95] := Map("cancelled", false)
		AssertEqual(Row[3], _LLMRemote_DeleteOwned(95, Entry, Row[2]))
		AssertEqual(Row[4], _LLM_Remote_BackboardExchanges.Has(Owner["id"]),
			Row[1] . (Row[2] ? ", outcome pending" : "") . (Row[3] ? "" : ", not its owner"))
	}
}
Test("Remote launch: a retired Backboard stage ends its exchange only when nothing is owed", _LRL_RetiredStage)

_LRL_FailureRecord() {
	Info := _LLMRemote_FailInfo("timeout")
	AssertEqual(3, Info.Count, "reason, status and message only")
	AssertEqual("timeout", Info["reason"])
	AssertEqual(0, Info["status"], "no answer arrived")
	AssertEqual("", Info["message"], "the provider said nothing")
	Report := Map("cause", "proxy")
	Info := _LLMRemote_FailInfo("provider_error", 401, "bad key", Report)
	AssertEqual(401, Info["status"])
	AssertEqual("bad key", Info["message"])
	AssertTrue(Info["network_report"] == Report, "the native report is attached")
	AssertFalse(_LLMRemote_FailInfo("timeout", 0, "", 1).Has("network_report"), "nothing else is a report")
}
Test("Remote launch: what a failure callback is given", _LRL_FailureRecord)

_LRL_FailReserved() {
	_LRL_Run(_Live)
	_LRL_Run(_Cancelled)
	_LRL_Run(_Foreign)
	_LRL_Run(_Deadline)
	_LRL_Run(_Stage)
	_Live(Fx) {
		Entry := _LRL_Reserve(Fx, 97)
		AssertEqual(true, _LLMRemote_FailReserved(97, Entry, Entry["on_fail"]), "the owner fails it")
		_LRL_AssertFailed(Fx, "dispatch", "without a reason")
		AssertEqual(false, _LLMRemote_FailReserved(97, Entry, Entry["on_fail"], "timeout"), "once")
		AssertEqual(1, Fx.Calls.Length, "nobody is told twice")
	}
	_Cancelled(Fx) {
		global _LLM_Remote_Async
		Entry := _LRL_Reserve(Fx, 97)
		Entry["cancelled"] := true
		AssertEqual(true, _LLMRemote_FailReserved(97, Entry, Entry["on_fail"], "timeout"), "a cancelled request goes too")
		AssertFalse(_LLM_Remote_Async.Has(97), "it is gone")
		AssertEqual(0, Fx.Calls.Length, "in silence")
	}
	_Foreign(Fx) {
		Entry := _LRL_Reserve(Fx, 97)
		AssertEqual(false, _LLMRemote_FailReserved(97, Entry.Clone(), Entry["on_fail"]), "not its owner")
		AssertEqual(0, Fx.Calls.Length, "tells nobody")
	}
	; The proxy deadline of a failed request never fires.
	_Deadline(Fx) {
		Entry := _LRL_Reserve(Fx, 97)
		Fired := { Count: 0 }
		Deadline := (*) => Fired.Count += 1
		Entry["proxy_deadline"] := Deadline
		SetTimer(Deadline, -1)
		_LLMRemote_FailReserved(97, Entry, Entry["on_fail"], "proxy_resolution")
		TestTimerTurn()
		SetTimer(Deadline, 0)
		AssertEqual(0, Fired.Count, "its deadline is withdrawn")
	}
	_Stage(Fx) {
		global _LLM_Remote_BackboardExchanges
		Entry := _LRL_Reserve(Fx, 97)
		Owner := _LRL_Exchange(Fx, 97, Entry)
		Entry["http"] := _LRL_NewHttp(Fx), Entry["http"].Aborted := true
		_LLMRemote_FailReserved(97, Entry, Entry["on_fail"], "transport")
		AssertTrue(_LLM_Remote_BackboardExchanges.Has(Owner["id"]), "the exchange is still owed the failure")
	}
}
Test("Remote launch: a reserved request fails once, for its owner only", _LRL_FailReserved)
