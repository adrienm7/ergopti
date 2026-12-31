; tests/unit/ai/api/test_remote_cancel_evict.ahk

; ==============================================================================
; MODULE: Remote Cancellation and Eviction
; DESCRIPTION:
; What canceling one request, every request or an id linked to another stops,
; and what happens to the request dropped at the cap.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ===============================
; ===============================
; ======= 1/ Cancellation =======
; ===============================
; ===============================

class _LRP_Tree {
	Ended := 0

	requestTerminate() {
		this.Ended += 1
		return true
	}
}

; Four requests in flight: a curl child, a curl child not started yet, an
; HTTP object, and one whose transport is not named yet.
_LRP_InFlight(Fx) {
	State := { Tree: _LRP_Tree(), Entries: Map() }
	for Id, Transport in Map(311, "curl", 312, "curl", 313, "winhttp", 314, "") {
		Entry := _LRL_Reserve(Fx, Id)
		if Transport == ""
			Entry.Delete("transport")
		else
			Entry["transport"] := Transport
		State.Entries[Id] := Entry
	}
	State.Entries[311]["process_owner"] := Map("tree", State.Tree, "released", false)
	State.Http := _LRL_NewHttp(Fx), State.Early := _LRL_NewHttp(Fx)
	State.Entries[313]["http"] := State.Http
	State.Entries[314]["http"] := State.Early
	return State
}

_LRP_CancelOne() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		State := _LRP_InFlight(Fx)
		LLM_RemoteCancelAsync(999)
		for Id, Entry in State.Entries
			AssertEqual(false, Entry["cancelled"], "an unknown id cancels nothing")
		TestTimersHeld(() => (LLM_RemoteCancelAsync(311),
			AssertEqual(true, State.Entries[311]["cancelled"], "flagged at once"),
			AssertEqual(false, State.Entries[313]["cancelled"], "and only that request"),
			AssertEqual(0, State.Tree.Ended, "its child is not ended on the caller's thread")))
		TestTimerTurn()
		AssertEqual(1, State.Tree.Ended, "but just after")
		TestTimersHeld(() => (LLM_RemoteCancelAsync(312), LLM_RemoteCancelAsync(313), LLM_RemoteCancelAsync(314),
			AssertEqual(0, State.Http.Count("abort") + State.Early.Count("abort"), "nor is an HTTP request aborted there")))
		TestTimerTurn()
		AssertEqual(1, State.Http.Count("abort"), "an HTTP request is aborted once")
		AssertEqual(1, State.Early.Count("abort"), "its transport named or not")
		for Id, Entry in State.Entries
			AssertEqual(true, Entry["cancelled"], "request " . Id . " is flagged")
		AssertEqual(4, _LLM_Remote_Async.Count, "each poll retires its own request")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
	}
}
Test("Remote poll: canceling one request stops its transport just after", _LRP_CancelOne)

_LRP_CancelAll() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_KIND_API_TEST, _LLM_Remote_BackboardExchanges
		AssertEqual("api_test", LLM_REMOTE_KIND_API_TEST, "the kind of the user's own probe")
		State := _LRP_InFlight(Fx)
		State.Entries[313]["kind"] := "api_test"
		State.Entries[314]["kind"] := "other"
		Spared := _LLMRemote_BackboardBegin((*) => 0, (*) => 0, "api_test")["id"]
		Ordinary := _LLMRemote_BackboardBegin((*) => 0, (*) => 0, "")["id"]
		TestTimersHeld(CancelAllButProbe)
		CancelAllButProbe() {
			LLM_RemoteCancelAllAsync("api_test")
			AssertEqual(false, State.Entries[313]["cancelled"], "the user's probe goes on")
			for Id in [311, 312, 314]
				AssertEqual(true, State.Entries[Id]["cancelled"], "request " . Id . " is flagged")
			AssertTrue(_LLM_Remote_BackboardExchanges.Has(Spared), "the probe's exchange goes on")
			AssertFalse(_LLM_Remote_BackboardExchanges.Has(Ordinary), "another exchange does not")
			AssertEqual(0, State.Tree.Ended + State.Early.Count("abort"), "nothing is stopped on the caller's thread")
		}
		TestTimerTurn()
		AssertEqual(1, State.Tree.Ended, "the child is ended just after")
		AssertEqual(1, State.Early.Count("abort"), "the HTTP request aborted")
		AssertEqual(0, State.Http.Count("abort"), "the probe's is not")
		LLM_RemoteCancelAllAsync()
		AssertEqual(true, State.Entries[313]["cancelled"], "without a kind to spare the probe goes too")
		AssertFalse(_LLM_Remote_BackboardExchanges.Has(Spared), "with its exchange")
		TestTimerTurn()
		AssertEqual(1, State.Http.Count("abort"), "and its transport")
	}
}
Test("Remote poll: canceling every request spares the kind it is told to", _LRP_CancelAll)

; A request that names no kind is never the one to spare.
_LRP_CancelAllUnnamed() {
	_LRL_Run(_Body)
	_Body(Fx) {
		Entry := _LRL_Reserve(Fx, 321)
		AssertFalse(Entry.Has("kind"), "not named yet")
		LLM_RemoteCancelAllAsync("api_test")
		AssertEqual(true, Entry["cancelled"])
		Other := _LRL_Reserve(Fx, 322)
		Other["kind"] := ""
		LLM_RemoteCancelAllAsync("")
		AssertEqual(true, Other["cancelled"], "an empty kind spares nothing")
	}
}
Test("Remote poll: canceling every request spares none without a kind", _LRP_CancelAllUnnamed)

_LRP_CancelLinked() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_RetryOf, _LLM_Remote_BackboardExchanges
		Retry := _LRL_Reserve(Fx, 332)
		_LLM_Remote_RetryOf[331] := 332
		LLM_RemoteCancelAsync(331)
		AssertEqual(true, Retry["cancelled"], "the corrected request of a prediction")
		AssertEqual(0, _LLM_Remote_RetryOf.Count, "the link is spent")
		Child := _LRL_Reserve(Fx, 333)
		Owner := _LRL_Exchange(Fx, 333, Child)
		LLM_RemoteCancelAsync(Owner["id"])
		AssertFalse(_LLM_Remote_BackboardExchanges.Has(Owner["id"]), "an exchange is retired")
		AssertEqual(true, Child["cancelled"], "with its request")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
	}
}
Test("Remote poll: canceling an id reaches its corrected request or its exchange", _LRP_CancelLinked)





; ===========================
; ===========================
; ======= 2/ Eviction =======
; ===========================
; ===========================

_LRP_Evictions() {
	for Mode in ["http", "curl", "cancelled", "unnamed", "no callback", "not a function", "exchange"]
		_LRL_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT, _LLM_Remote_BackboardExchanges
		Oldest := _LRL_Reserve(Fx, 341), Newer := _LRL_Reserve(Fx, 342)
		Http := _LRL_NewHttp(Fx), Tree := _LRP_Tree(), Keys := ["tmp_payload", "tmp_stdout"], Owner := 0
		Oldest["transport"] := "winhttp", Oldest["http"] := Http
		if Mode == "curl" {
			Oldest["transport"] := "curl", Oldest.Delete("http")
			_LRC_Artifacts(Oldest, Keys)
			Oldest["process_owner"] := Map("tree", Tree, "released", false)
		}
		if Mode == "cancelled"
			Oldest["cancelled"] := true
		if Mode == "unnamed"
			Oldest.Delete("transport")
		if Mode == "no callback"
			Oldest.Delete("on_fail")
		if Mode == "not a function"
			Oldest["on_fail"] := "text"
		if Mode == "exchange"
			Owner := _LRL_Exchange(Fx, 341, Oldest), Http.Aborted := true
		LLM_REMOTE_MAX_INFLIGHT := 3
		_LLMRemote_TrimAsyncRegistry()
		AssertEqual(2, _LLM_Remote_Async.Count, Mode . ": below the cap nothing is dropped")
		LLM_REMOTE_MAX_INFLIGHT := 2
		_LLMRemote_TrimAsyncRegistry()
		Left := Mode == "curl" ? _LRC_Left(Oldest, Keys) : ""
		AssertFalse(_LLM_Remote_Async.Has(341), Mode . ": the oldest is dropped at the cap")
		AssertTrue(_LLM_Remote_Async[342] == Newer, Mode . ": the newer one stays")
		AssertEqual(Mode == "curl" ? 0 : 1, Http.Count("abort"), Mode . ": its HTTP request is aborted")
		AssertEqual(Mode == "curl" ? 1 : 0, Tree.Ended, Mode . ": its child is ended")
		AssertEqual("", Left, Mode . ": its artifacts are deleted")
		if Mode == "exchange"
			AssertTrue(_LLM_Remote_BackboardExchanges.Has(Owner["id"]), "the exchange is still there to hear it")
		if Mode == "cancelled" || Mode == "no callback" || Mode == "not a function" {
			AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
			AssertEqual(0, _LRL_Logged(Fx, "ERROR", "Callback"), Mode . ": and nothing is attempted")
		} else
			_LRL_AssertFailed(Fx, "trimmed", Mode)
	}
}
Test("Remote poll: the request dropped at the cap is stopped, cleaned and told", _LRP_Evictions)

_LRP_EvictNothing() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT
		LLM_REMOTE_MAX_INFLIGHT := 0
		_LLMRemote_TrimAsyncRegistry()
		AssertEqual(0, _LLM_Remote_Async.Count + Fx.Calls.Length, "an empty registry has nothing to drop")
	}
}
Test("Remote poll: an empty registry drops nothing", _LRP_EvictNothing)

; A registry in which another thread ends the oldest request as soon as it was read.
class _LRP_EndsWhenRead extends Map {
	__Item[Id] {
		get {
			Entry := super[Id]
			this.Delete(Id)
			return Entry
		}
		set => super[Id] := Value
	}
}

_LRP_EvictEnded() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT
		Oldest := _LRL_Reserve(Fx, 341), Http := _LRL_NewHttp(Fx)
		Oldest["transport"] := "winhttp", Oldest["http"] := Http
		LLM_REMOTE_MAX_INFLIGHT := 1
		Saved := _LLM_Remote_Async
		_LLM_Remote_Async := _LRP_EndsWhenRead(341, Oldest)
		try {
			_LLMRemote_TrimAsyncRegistry()
			AssertEqual(0, _LLM_Remote_Async.Count)
		} finally _LLM_Remote_Async := Saved
		AssertEqual(0, Http.Count("abort"), "a request that ended by itself is not aborted")
		AssertEqual(0, Fx.Calls.Length, "nor told that it was dropped")
	}
}
Test("Remote poll: a request that ends while it is chosen is not dropped again", _LRP_EvictEnded)
