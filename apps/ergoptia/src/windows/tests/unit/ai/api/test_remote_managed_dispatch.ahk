; tests/unit/ai/api/test_remote_managed_dispatch.ahk

; ==============================================================================
; MODULE: Remote Prebuilt Bodies and Managed Dispatch
; DESCRIPTION:
; What LLM_RemotePostBody_Async sends of a body its caller wrote, and how the
; managed dispatcher treats a request that is refused, withdrawn or failed
; while it is being sent.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Prebuilt bodies =======
; ==================================
; ==================================

_LRL_PostBodyWire() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Before := _LLM_Remote_AsyncCounter
		Id := _LRL_PostBody(Fx, _LRL_Resolved(), 4567, "raw_kind")
		AssertEqual(Before + 1, Id, "the next id")
		Http := Fx.Https[1]
		AssertEqual("routing`ndeadline 4567`nopen POST https://fx.invalid/v1/raw`n"
			. "header Content-Type: application/json`nheader Authorization: Bearer fx-key`nsend`nwait 0",
			Http.Trace(), "the exact exchange with the transport")
		AssertEqual('{"raw":1}', Http.Body, "the caller's body, untouched")
		Entry := _LLM_Remote_Async[Id]
		AssertEqual("raw_kind", Entry["kind"], "its kind")
		AssertEqual("openai", Entry["format"], "its format")
		AssertEqual("fx-model", Entry["model_id_at_dispatch"], "its model")
		_LRL_Answer(Id, Http, 503, '{"error":{"message":"busy"}}')
		_LRL_AssertFailed(Fx, "provider_error", "the provider's verdict", 503, "busy")
	}
}
Test("Remote launch: a prebuilt body goes as its caller wrote it", _LRL_PostBodyWire)

; One tick of budget is checked by a clock that stands at the reservation.
_LRL_PostBodyBudgets() {
	for Row in [[0, 0, 30000], [0, 1, 1], [0, 777, 777], [1, 777, 1], [900, 777, 900]]
		_LRL_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		global LLM_REMOTE_TIMEOUT_MS
		LLM_REMOTE_TIMEOUT_MS := Row[2]
		Reader := (*) => 0
		Port := Map("managed_settings", Reader, "tick", _LRL_ReservationTick)
		_LRL_PostBody(Fx, _LRL_Resolved(), Row[1], "", 0, 0, Port)
		AssertEqual(1, Fx.Https.Length, "one transport")
		AssertEqual("deadline " . Row[3], Fx.Https[1].Steps[2], "request " . Row[1] . ", shared " . Row[2])
		AssertTrue(Fx.Https[1].Reader == Reader, "the port's settings reader is used")
	}
}
_LRL_ReservationTick() {
	global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
	return _LLM_Remote_Async[_LLM_Remote_AsyncCounter]["start_tick"]
}
Test("Remote launch: a prebuilt body's own budget wins over the shared one", _LRL_PostBodyBudgets)

_LRL_PostBodyRefusals() {
	_LRL_Run(_Unresolved)
	_LRL_Run(_Withdrawn)
	_LRL_Run(_Paused)
	_Unresolved(Fx) {
		global _LLM_Remote_AsyncCounter
		Before := _LLM_Remote_AsyncCounter
		Err := _LRL_Raised(() => _LRL_PostBody(Fx, ""), "an unresolved entry")
		AssertEqual("TypeError", Type(Err), "a caller's mistake is raised")
		AssertEqual("LLM_RemotePostBody_Async needs a resolved entry.", Err.Message, "and says what is missing")
		AssertEqual(Before, _LLM_Remote_AsyncCounter, "no id is taken")
	}
	_Withdrawn(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Before := _LLM_Remote_AsyncCounter
		AssertEqual(0, _LRL_PostBody(Fx, _LRL_Resolved(), 0, "", 0, () => false), "no request for a withdrawn owner")
		AssertEqual(Before, _LLM_Remote_AsyncCounter, "not even an id")
		AssertEqual(0, Fx.Calls.Length + Fx.Https.Length + _LLM_Remote_Async.Count, "no callback, no transport")
	}
	_Paused(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Suspend(true)
		try Id := _LRL_PostBody(Fx, _LRL_Resolved())
		finally Suspend(false)
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a refused request keeps its id")
		_LRL_AssertFailed(Fx, "dispatch", "paused driver")
		AssertEqual(1, _LRL_Logged(Fx, "ERROR",
			"Remote request refused because the managed non-blocking transport is unavailable."), "said once")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
	}
}
Test("Remote launch: a prebuilt body that cannot be sent says why, once", _LRL_PostBodyRefusals)

; A Backboard stage binds the request to its exchange before anything is sent.
_LRL_PostBodyStage() {
	_LRL_Run(_Bound)
	_LRL_Run(_Stale)
	_Stage(Fx) {
		Owner := _LLMRemote_BackboardBegin(_LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"), "")
		Stage := Map("owner", Owner, "child", 0, "child_id", 0)
		Owner["stage"] := Stage
		return Stage
	}
	_Bound(Fx) {
		global _LLM_Remote_Async
		Stage := _Stage(Fx)
		Id := _LRL_PostBody(Fx, _LRL_Resolved("backboard"), 0, "", Stage)
		AssertEqual(1, Fx.Https.Length, "the stage's request is sent")
		AssertEqual(Id, Stage["child_id"], "and the exchange holds it")
		AssertTrue(_LLM_Remote_Async[Id]["backboard_exchange"] == Stage["owner"], "both ways")
	}
	_Stale(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Stage := _Stage(Fx)
		_LLMRemote_BackboardRetire(Stage["owner"])
		Id := _LRL_PostBody(Fx, _LRL_Resolved("backboard"), 0, "", Stage)
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a request without its exchange keeps its id")
		AssertEqual(0, Fx.Https.Length, "but nothing is sent")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
		AssertEqual(0, Fx.Calls.Length, "and nobody is told")
	}
}
Test("Remote launch: a Backboard stage owns its request before it is sent", _LRL_PostBodyStage)





; =========================================
; =========================================
; ======= 2/ The managed dispatcher =======
; =========================================
; =========================================

_LRL_Managed(Id, Entry, Port := 0) {
	return _LLMRemote_DispatchManagedCurl(Id, Entry, _LRL_Resolved(), "https://fx.invalid/v1/raw", "{}", Port)
}

_LRL_ManagedRefusesUnowned() {
	for Mode in ["foreign", "missing", "cancelled", "paused"]
		_LRL_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		global _LLM_Remote_Async
		Entry := _LRL_Reserve(Fx, 51)
		if Mode == "foreign"
			_LLM_Remote_Async[51] := Map("cancelled", false)
		if Mode == "missing"
			_LLM_Remote_Async.Delete(51)
		if Mode == "cancelled"
			Entry["cancelled"] := true
		if Mode == "paused"
			Suspend(true)
		try AssertEqual(false, _LRL_Managed(51, Entry), Mode . ": refused")
		finally Suspend(false)
		AssertEqual(0, Fx.Https.Length, Mode . ": no transport is built")
		AssertEqual("pending", Entry["transport"], Mode . ": the reservation is untouched")
	}
}
Test("Remote launch: the managed dispatcher refuses a request it does not own", _LRL_ManagedRefusesUnowned)

; Withdrawn while the request is prepared, or while it is sent. The hook says
; when; the mode how.
_LRL_ManagedWithdrawn() {
	for When in ["header", "send"]
		for Mode in ["cancelled", "removed", "replaced"]
			_LRL_Run(_Body.Bind(When, Mode))
	_Body(When, Mode, Fx) {
		global _LLM_Remote_Async
		Entry := _LRL_Reserve(Fx, 52)
		Successor := Map("cancelled", false)
		Fx.Hooks[When] := _Withdraw
		_Withdraw(*) {
			if Mode == "cancelled"
				Entry["cancelled"] := true
			else if Mode == "removed"
				_LLM_Remote_Async.Delete(52)
			else
				_LLM_Remote_Async[52] := Successor
		}
		Name := When . "/" . Mode
		if When == "header" && Mode == "removed"
			Fx.Hooks[When] := (*) => _LLM_Remote_Async.Has(52) ? _LLM_Remote_Async.Delete(52) : 0
		AssertEqual(true, _LRL_Managed(52, Entry), Name . ": handled")
		Http := Fx.Https[1]
		AssertEqual(When == "send" ? 1 : 0, Http.Count("send"), Name . ": sent only when it was still wanted")
		AssertEqual(1, Http.Count("abort"), Name . ": its transport is stopped once")
		AssertEqual(0, Http.Count("wait"), Name . ": and never polled")
		AssertEqual(0, Fx.Calls.Length, Name . ": nobody is told")
		if Mode == "replaced"
			AssertTrue(_LLM_Remote_Async[52] == Successor, Name . ": the successor keeps its place")
		else
			AssertFalse(_LLM_Remote_Async.Has(52), Name . ": nothing stays reserved")
	}
}
Test("Remote launch: a request withdrawn while it is dispatched is stopped in silence", _LRL_ManagedWithdrawn)

_LRL_ManagedTransportFailure() {
	_LRL_Run(_Body.Bind("refused"))
	_LRL_Run(_Body.Bind("raised"))
	_Body(Mode, Fx) {
		global _LLM_Remote_Async
		if Mode == "refused"
			Fx.Accept := false
		else
			Fx.Refuse := true
		Entry := _LRL_Reserve(Fx, 53)
		AssertEqual(true, _LRL_Managed(53, Entry), Mode . ": handled")
		AssertEqual(1, Fx.Https[1].Count("abort"), Mode . ": its transport is stopped")
		AssertEqual(0, Fx.Https[1].Count("wait"), Mode . ": and never polled")
		_LRL_AssertFailed(Fx, "transport", Mode)
		AssertFalse(_LLM_Remote_Async.Has(53), Mode . ": nothing stays reserved")
	}
}
Test("Remote launch: a transport that refuses the request fails it once", _LRL_ManagedTransportFailure)

; The transport asks whether its request is still wanted; a port may carry the
; proxy settings a test wants.
_LRL_ManagedRouting() {
	_LRL_Run(_Body)
	_Body(Fx) {
		Reader := (*) => 0
		Entry := _LRL_Reserve(Fx, 54)
		AssertEqual(true, _LRL_Managed(54, Entry, Map("managed_settings", Reader)))
		AssertTrue(Fx.Https[1].Reader == Reader, "the port's reader")
		AssertEqual(1, Fx.Https[1].Count("wait"), "the request is polled once at once")
		AssertEqual(true, Fx.Https[1].Current.Call(), "a live request is wanted")
		Entry["cancelled"] := true
		AssertEqual(false, Fx.Https[1].Current.Call(), "a cancelled one is not")
		Other := _LRL_Reserve(Fx, 55)
		AssertEqual(true, _LRL_Managed(55, Other, Map()))
		AssertEqual(0, Fx.Https[2].Reader, "a port without a reader leaves the system's settings")
	}
}
Test("Remote launch: the transport is told who still wants its request", _LRL_ManagedRouting)

; A stage's failure is still owed to its exchange after the transport was
; aborted: only a cancelled request ends the exchange in silence.
_LRL_ManagedStageFailure() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_BackboardExchanges
		Entry := _LRL_Reserve(Fx, 56)
		Owner := _LRL_Exchange(Fx, 56, Entry)
		Fx.Accept := false
		_LRL_Managed(56, Entry)
		AssertTrue(_LLM_Remote_BackboardExchanges.Has(Owner["id"]), "the exchange still waits for its failure")
		_LRL_AssertFailed(Fx, "transport", "the refused stage")
	}
}

Test("Remote launch: a refused Backboard stage still reports to its exchange", _LRL_ManagedStageFailure)
