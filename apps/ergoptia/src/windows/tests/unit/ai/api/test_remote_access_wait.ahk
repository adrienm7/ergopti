; tests/unit/ai/api/test_remote_access_wait.ahk

; ==============================================================================
; MODULE: Remote Access Token Wait
; DESCRIPTION:
; A reserved request whose provider exchanges its key waits for the access token
; inside its own deadline. These cases hold the reservation's clock at the exact
; boundary and withdraw it at each step, then check what its caller hears, what
; the registry keeps and whether the dispatch ran. The token service is the
; exchange's own test seam: no request leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A reservation whose clock the test holds: with Elapsed set, it always started
; exactly that many milliseconds ago. OnTimeout runs once, when the wait reads the
; budget, so a test can withdraw the request between two admission checks.
class _LRAW_Reservation extends Map {
	__Item[Key] {
		get {
			if (Key == "start_tick" && this.HasOwnProp("Elapsed")) {
				; A fresh tick, so the reader sees the same one
				Tick := A_TickCount
				while (A_TickCount == Tick)
					continue
				return A_TickCount - this.Elapsed
			}
			if (Key == "timeout_ms" && this.HasOwnProp("OnTimeout")) {
				Hook := this.OnTimeout
				this.DeleteProp("OnTimeout")
				Hook.Call()
			}
			return super[Key]
		}
		set => super[Key] := Value
	}
}

; A registry that counts how often a request is looked up: a deadline callback
; left armed on a withdrawn request still looks it up.
class _LRAW_Registry extends Map {
	Lookups := 0

	Has(Id) {
		this.Lookups += 1
		return super.Has(Id)
	}
}

global _LRAW_ID := 0x7FFFFE01

; Runs Body(Registry) on a private registry of in-flight requests.
_LRAW_WithRegistry(Body) {
	global _LLM_Remote_Async
	Saved := _LLM_Remote_Async
	Registry := _LRAW_Registry()
	_LLM_Remote_Async := Registry
	try Body(Registry)
	finally _LLM_Remote_Async := Saved
}

; Registers one request that started Elapsed ms ago with a budget of Timeout ms.
_LRAW_Reserve(Registry, Elapsed, Timeout) {
	global _LRAW_ID
	Reservation := _LRAW_Reservation("cancelled", false, "requester_current", 0,
		"start_tick", A_TickCount, "timeout_ms", Timeout)
	Reservation.Elapsed := Elapsed
	Registry[_LRAW_ID] := Reservation
	return Reservation
}

; What the request's caller hears.
_LRAW_Heard() {
	Heard := { Fails: [], Dispatched: 0 }
	Heard.OnFail := (Info := "") => Heard.Fails.Push(Info)
	Heard.Dispatch := (*) => Heard.Dispatched += 1
	return Heard
}

; Waits for the access of a request whose provider sends its key as it is.
_LRAW_WaitPlain(Reservation, Heard) {
	global _LRAW_ID
	_LLMRemote_WaitForAccess(_LRAW_ID, Reservation, Map("Token", "plain-key"), Heard.OnFail, Heard.Dispatch)
}

; Waits until Ready() holds.
_LRAW_Until(Ready, Message) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Started := A_TickCount
	while !Ready() && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(1)
	AssertTrue(Ready(), Message)
}

; Lets every timer due within Ms run.
_LRAW_Elapse(Ms) {
	Started := A_TickCount
	while (A_TickCount - Started < Ms)
		Sleep(1)
}





; =================================
; =================================
; ======= 2/ The token gate =======
; =================================
; =================================

_LRAW_PlainKey() {
	Resolved := Map("Provider", "any", "Token", "plain-key")
	AssertEqual(false, _LLMRemote_NeedsAccess(Resolved), "a provider sending its key as it is waits for nothing")
	AssertEqual("plain-key", Resolved["Token"], "and keeps its key")
	Answers := []
	_LLMRemote_WithAccess(Resolved, (Ok, Failure) => Answers.Push([Ok, Failure]))
	AssertEqual(1, Answers.Length, "it is ready at once, once")
	AssertEqual(true, Answers[1][1])
	AssertEqual(0, Answers[1][2], "with no failure")
}
Test("remote access: a key sent as it is needs no wait", _LRAW_PlainKey)

_LRAW_ExchangedKey() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		global LTE_PROVIDER
		Resolved := Map("Provider", LTE_PROVIDER, "StoredKey", _LTE_Key(), "Token", "stale")
		AssertEqual(true, _LLMRemote_NeedsAccess(Resolved), "a key without its access token must wait")
		AssertEqual("", Resolved["Token"], "and no earlier token is kept")
		Answers := []
		_LLMRemote_WithAccess(Resolved, (Ok, Failure) => Answers.Push([Ok, Failure]))
		AssertEqual(0, Answers.Length, "nothing is ready before the token service answers")
		_LTE_Pump()
		AssertEqual(1, Posts.Length, "one exchange serves the record")
		_LTE_Answer(Posts[1])
		AssertEqual(1, Answers.Length)
		AssertEqual(true, Answers[1][1])
		AssertEqual(0, Answers[1][2])
		AssertEqual("fixture-access-token", Resolved["Token"], "the waiting record receives the token")
		AssertEqual(false, _LLMRemote_NeedsAccess(Resolved), "a fresh token needs no wait")
		_LLMRemote_WithAccess(Resolved, (Ok, Failure) => Answers.Push([Ok, Failure]))
		AssertEqual(2, Answers.Length, "a fresh token is ready at once")
	}
}
Test("remote access: a waiting record receives the exchanged token", _LRAW_ExchangedKey)

_LRAW_RefusedExchange() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		global LTE_PROVIDER
		Resolved := Map("Provider", LTE_PROVIDER, "StoredKey", _LTE_Key(), "Token", "")
		Failure := Map("refusal", "the driver is paused", "status", 0, "key_refused", false)
		Answers := []
		_LLMRemote_OnAccess(Resolved, (Ok, Info) => Answers.Push([Ok, Info]), false, Failure)
		AssertEqual(1, Answers.Length, "the refusal is handed on once")
		AssertEqual(false, Answers[1][1])
		AssertEqual(ObjPtr(Failure), ObjPtr(Answers[1][2]), "with its own reason")
		_LTE_Pump()
		AssertEqual(0, Posts.Length, "a refused record asks the token service nothing more")
	}
}
Test("remote access: a refused exchange is handed on without another request", _LRAW_RefusedExchange)

_LRAW_FailInfo() {
	Report := Map("cause", "dns")
	Info := _LLMRemote_AccessFailInfo(Map("status", 503, "network_report", Report))
	AssertEqual("token_exchange", Info["reason"])
	AssertEqual(503, Info["status"], "the token service's status is kept")
	AssertEqual("", Info["message"], "the refusal's words stay in the log")
	AssertEqual(ObjPtr(Report), ObjPtr(Info["network_report"]), "the network report travels with it")
	Bare := _LLMRemote_AccessFailInfo(Map())
	AssertEqual(0, Bare["status"], "a refusal without an answer has no status")
	AssertFalse(Bare.Has("network_report"))
	None := _LLMRemote_AccessFailInfo(0)
	AssertEqual("token_exchange", None["reason"])
	AssertEqual(0, None["status"], "a missing refusal has no status either")
	AssertFalse(None.Has("network_report"))
}
Test("remote access: a refusal keeps its status and network report, not its words", _LRAW_FailInfo)





; ==================================
; ==================================
; ======= 3/ Starting a wait =======
; ==================================
; ==================================

_LRAW_WaitRefusesWithdrawn() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		Heard := _LRAW_Heard()
		Cancelled := _LRAW_Reserve(Registry, 0, 1000)
		Cancelled["cancelled"] := true
		_LRAW_WaitPlain(Cancelled, Heard)
		AssertFalse(Registry.Has(_LRAW_ID), "a cancelled request leaves the registry")
		AssertEqual(0, Heard.Dispatched, "and is not sent")
		AssertEqual(0, Heard.Fails.Length, "and says nothing")

		Old := _LRAW_Reserve(Registry, 0, 1000)
		Successor := _LRAW_Reserve(Registry, 0, 1000)
		_LRAW_WaitPlain(Old, Heard)
		AssertEqual(ObjPtr(Successor), ObjPtr(Registry[_LRAW_ID]), "a replaced request leaves its successor alone")
		AssertEqual(0, Heard.Dispatched)
		AssertEqual(0, Heard.Fails.Length)
	}
}
Test("remote access wait: a withdrawn request is dropped in silence", _LRAW_WaitRefusesWithdrawn)

_LRAW_WaitBudgetBoundary() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		; [elapsed ms, budget ms, dispatched, failures]
		for Row in [[400, 400, 0, 1], [401, 400, 0, 1], [399, 400, 1, 0], [0, 400, 1, 0]] {
			Label := Row[1] . " of " . Row[2] . " ms"
			Heard := _LRAW_Heard()
			Reservation := _LRAW_Reserve(Registry, Row[1], Row[2])
			_LRAW_WaitPlain(Reservation, Heard)
			AssertEqual(Row[3], Heard.Dispatched, "dispatches after " . Label)
			AssertEqual(Row[4], Heard.Fails.Length, "failures after " . Label)
			if Row[4]
				AssertEqual("timeout", Heard.Fails[1]["reason"], "a spent budget is a timeout: " . Label)
			AssertEqual(Row[3] == 1, Registry.Has(_LRAW_ID), "only a sent request stays registered: " . Label)
			AssertFalse(Reservation.Has("access_deadline"), "a settled wait keeps no deadline: " . Label)
		}
	}
}
Test("remote access wait: the request's budget counts to its last millisecond", _LRAW_WaitBudgetBoundary)

_LRAW_WaitRefusesUnarmableDelay() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		Heard := _LRAW_Heard()
		Reservation := _LRAW_Reserve(Registry, 0, 0x100000000)
		Thrown := ""
		try _LRAW_WaitPlain(Reservation, Heard)
		catch ValueError as Err
			Thrown := Err.Message
		AssertEqual("LLM access wait deadline refuses a timer delay that is not finite or exceeds the native timer range.",
			Thrown, "a budget no timer can hold is refused by name")
		AssertFalse(Registry.Has(_LRAW_ID), "and leaves no request behind")
		AssertEqual(0, Heard.Dispatched)
	}
}
Test("remote access wait: a budget no timer can hold leaves no request behind", _LRAW_WaitRefusesUnarmableDelay)

_LRAW_WaitWithdrawnWhileArming() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		global _LRAW_ID
		; The requester withdraws between the two admission checks
		Heard := _LRAW_Heard()
		Reservation := _LRAW_Reserve(Registry, 0, 1000)
		Asked := 0
		Reservation["requester_current"] := (*) => ++Asked == 1
		_LRAW_WaitPlain(Reservation, Heard)
		AssertEqual(2, Asked, "the requester is asked before and after the deadline is armed")
		AssertEqual(0, Heard.Dispatched, "a withdrawn requester is not served")
		AssertEqual(0, Heard.Fails.Length)
		AssertFalse(Registry.Has(_LRAW_ID))
		AssertFalse(Reservation.Has("access_deadline"), "its deadline is disarmed")

		; A successor takes the slot while the budget is read
		Old := _LRAW_Reserve(Registry, 0, 1000)
		Successor := _LRAW_Reservation("cancelled", false, "requester_current", 0)
		Old.OnTimeout := (*) => Registry[_LRAW_ID] := Successor
		_LRAW_WaitPlain(Old, Heard)
		AssertFalse(Old.Has("access_deadline"), "a replaced request arms no deadline")
		AssertEqual(ObjPtr(Successor), ObjPtr(Registry[_LRAW_ID]))
		AssertEqual(0, Heard.Dispatched)
	}
}
Test("remote access wait: a request withdrawn while its deadline is armed keeps none", _LRAW_WaitWithdrawnWhileArming)





; =================================
; =================================
; ======= 4/ A pending wait =======
; =================================
; =================================

; Starts a request waiting on a pending exchange: its budget runs on the real clock.
_LRAW_WaitPending(Registry, Heard, Timeout) {
	global _LRAW_ID, LTE_PROVIDER
	Reservation := _LRAW_Reserve(Registry, 0, Timeout)
	Reservation.DeleteProp("Elapsed")
	_LLMRemote_WaitForAccess(_LRAW_ID, Reservation,
		Map("Provider", LTE_PROVIDER, "StoredKey", _LTE_Key(), "Token", ""), Heard.OnFail, Heard.Dispatch)
	return Reservation
}

_LRAW_PendingAnswered() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		_LRAW_WithRegistry(_Body)
		_Body(Registry) {
			global _LRAW_ID
			Heard := _LRAW_Heard()
			Reservation := _LRAW_WaitPending(Registry, Heard, 60000)
			AssertTrue(Reservation.Has("access_deadline"), "a pending wait owns its deadline")
			AssertEqual(0, Heard.Dispatched, "nothing is sent before the token")
			_LTE_Pump()
			_LTE_Answer(Posts[1])
			AssertEqual(1, Heard.Dispatched, "the token resumes the request")
			AssertEqual(0, Heard.Fails.Length)
			AssertFalse(Reservation.Has("access_deadline"), "and its deadline is disarmed")
			AssertTrue(Registry.Has(_LRAW_ID), "the sent request stays registered")
		}
	}
}
Test("remote access wait: the token resumes the request and disarms its deadline", _LRAW_PendingAnswered)

_LRAW_PendingExpires() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		_LRAW_WithRegistry(_Body)
		_Body(Registry) {
			global _LRAW_ID
			Heard := _LRAW_Heard()
			_LRAW_WaitPending(Registry, Heard, 30)
			_LRAW_Until(() => Heard.Fails.Length > 0, "a wait past its budget must end by itself")
			AssertEqual("timeout", Heard.Fails[1]["reason"])
			AssertFalse(Registry.Has(_LRAW_ID))
			_LTE_Pump()
			_LTE_Answer(Posts[1])
			AssertEqual(0, Heard.Dispatched, "a late token sends nothing")
			AssertEqual(1, Heard.Fails.Length, "and the caller hears once")
		}
	}
}
Test("remote access wait: a wait past its budget ends by itself, once", _LRAW_PendingExpires)

_LRAW_PendingDeadlineIsOneShot() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		_LRAW_WithRegistry(_Body)
		_Body(Registry) {
			global _LRAW_ID
			Heard := _LRAW_Heard()
			_LRAW_WaitPending(Registry, Heard, 20)
			Registry.Delete(_LRAW_ID)
			Registry.Lookups := 0
			_LRAW_Until(() => Registry.Lookups > 0, "the armed deadline still comes due")
			_LRAW_Elapse(120)
			AssertEqual(1, Registry.Lookups, "a withdrawn request's deadline comes due once, not for ever")
			AssertEqual(0, Heard.Fails.Length)
		}
	}
}
Test("remote access wait: a withdrawn request's deadline comes due once", _LRAW_PendingDeadlineIsOneShot)

; A request that cannot wait must not start the exchange it would wait for.
_LRAW_PendingNeverStarted() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		_LRAW_WithRegistry(_Body)
		_Body(Registry) {
			global _LRAW_ID, LTE_PROVIDER
			_Wait(Reservation, Heard) {
				_LLMRemote_WaitForAccess(_LRAW_ID, Reservation,
					Map("Provider", LTE_PROVIDER, "StoredKey", _LTE_Key(), "Token", ""), Heard.OnFail, Heard.Dispatch)
			}
			; Its budget is already spent
			Heard := _LRAW_Heard()
			_Wait(_LRAW_Reserve(Registry, 400, 400), Heard)
			AssertEqual(1, Heard.Fails.Length, "a spent budget is told at once")
			AssertEqual("timeout", Heard.Fails[1]["reason"])
			AssertFalse(Registry.Has(_LRAW_ID))

			; Its requester left before the wait, then while the deadline was armed
			for Answers in [[false, false], [true, false]] {
				Heard := _LRAW_Heard(), Asked := 0
				Reservation := _LRAW_Reserve(Registry, 0, 1000)
				Current := Answers
				Reservation["requester_current"] := (*) => Current[Min(++Asked, 2)]
				_Wait(Reservation, Heard)
				AssertFalse(Registry.Has(_LRAW_ID), "a request without a requester leaves at once")
				AssertEqual(0, Heard.Fails.Length)
			}
			; A requester that left is told nothing, even past its budget
			Heard := _LRAW_Heard()
			Reservation := _LRAW_Reserve(Registry, 400, 400)
			Reservation["requester_current"] := (*) => false
			_Wait(Reservation, Heard)
			AssertEqual(0, Heard.Fails.Length, "a requester that left hears no timeout")
			AssertFalse(Registry.Has(_LRAW_ID))
			_LTE_Pump()
			AssertEqual(0, Posts.Length, "no exchange is started for any of them")
		}
	}
}
Test("remote access wait: a request that cannot wait starts no exchange", _LRAW_PendingNeverStarted)

_LRAW_StopDeadline() {
	Fired := []
	Deadline := (*) => Fired.Push(1)
	Reservation := Map("access_deadline", Deadline)
	SetTimer(Deadline, -20)
	try {
		AssertEqual(true, _LLMRemote_StopAccessDeadline(Reservation), "an armed deadline is stopped")
		AssertFalse(Reservation.Has("access_deadline"), "and forgotten")
		AssertEqual(false, _LLMRemote_StopAccessDeadline(Reservation), "a second stop has nothing to do")
		_LRAW_Elapse(80)
		AssertEqual(0, Fired.Length, "a stopped deadline never fires")
	} finally SetTimer(Deadline, 0)
}
Test("remote access wait: a stopped deadline never fires", _LRAW_StopDeadline)





; ====================================
; ====================================
; ======= 5/ The deadline tick =======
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
		AssertFalse(Registry.Has(_LRAW_ID), "a cancelled request leaves on its tick")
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
; ======= 6/ Resuming a request =======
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
		AssertEqual(0, Heard.Dispatched, "a cancelled request is not sent")
		AssertEqual(1, Heard.Fails.Length, "and says nothing")
		AssertFalse(Registry.Has(_LRAW_ID), "and leaves the registry")
	}
}
Test("remote access resume: a refusal is told once and a cancelled request stays silent", _LRAW_ResumeRefused)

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
