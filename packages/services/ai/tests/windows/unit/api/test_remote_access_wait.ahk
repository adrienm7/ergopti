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

#Include %A_ScriptDir%/support/core/timers_due.ahk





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
	TestTimersAwait(Wait)
	Wait() {
		while (A_TickCount - Started < Ms)
			Sleep(1)
	}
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
		AssertFalse(Registry.Has(_LRAW_ID), "a canceled request leaves the registry")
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

; Runs Body with one millisecond left to every request.
; @returns {Array} The period of each deadline armed or stopped.
_LRAW_LastMillisecond(Body) {
	Periods := []
	_LTSO_With([[_HTTP_CurlRemaining, (Self, *) => 1],
		[TimerSetCallback, (Self, Callback, Period) => Periods.Push(Period)]], Body)
	return Periods
}

_LRAW_WaitShortestDeadline() {
	_LRAW_WithRegistry(_Body)
	_Body(Registry) {
		Heard := _LRAW_Heard()
		Reservation := _LRAW_Reserve(Registry, 0, 400)
		Periods := _LRAW_LastMillisecond(() => _LRAW_WaitPlain(Reservation, Heard))
		AssertEqual("-1|0", _LMCT_Joined(Periods), "armed for the time left, then stopped by the token")
		AssertEqual(1, Heard.Dispatched, "and the request is sent")
	}
}
Test("remote access wait: a deadline is armed for the one millisecond left", _LRAW_WaitShortestDeadline)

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
	try {
		TestTimersHeld(() => (SetTimer(Deadline, -20),
			AssertEqual(true, _LLMRemote_StopAccessDeadline(Reservation), "an armed deadline is stopped")))
		AssertFalse(Reservation.Has("access_deadline"), "and forgotten")
		AssertEqual(false, _LLMRemote_StopAccessDeadline(Reservation), "a second stop has nothing to do")
		_LRAW_Elapse(80)
		AssertEqual(0, Fired.Length, "a stopped deadline never fires")
	} finally SetTimer(Deadline, 0)
}
Test("remote access wait: a stopped deadline never fires", _LRAW_StopDeadline)
