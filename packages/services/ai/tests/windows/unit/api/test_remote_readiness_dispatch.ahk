; tests/unit/ai/api/test_remote_readiness_dispatch.ahk

; ==============================================================================
; MODULE: Remote Readiness Dispatch
; DESCRIPTION:
; The two routes a readiness probe leaves by, a resolved proxy or the managed
; worker: what the request carries, and what a pause, a newer probe, a spent
; budget or a fault does at each step before it is sent. The recording request
; and its port are those of test_remote_readiness_probe.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ===========================================
; ===========================================
; ======= 1/ Sending on a proxy route =======
; ===========================================
; ===========================================

; Starts a probe of "alpha" and returns its owner; Env.Continue holds the route.
_LRRP_Started(Env, Extra := 0) {
	Env.Results := [], Env.Creates := 0, Env.Http := _LRRP_CurlHttp()
	return LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, _LRRP_Owner(), _LRRP_Port(Env, Extra))
}

_LRRP_RouteSends(Env) {
	Polled := []
	Owner := _LRRP_Started(Env, Map("poll_ready", (Args*) => Polled.Push(Args)))
	Route := Map("ok", true, "inherit", false, "proxy", "http://relay.invalid:3128")
	AssertEqual(true, Env.Continue.Call(Route), "a resolved route sends the probe")
	Http := Env.Http
	AssertEqual(1, Env.Creates)
	AssertEqual(1, Http.Sends)
	Open := Http.Named("open")[1]
	AssertEqual("GET", Open[1])
	AssertEqual("https://alpha.invalid/v1/models", Open[2])
	AssertEqual(true, Open[3], "the request never blocks")
	for Value in Http.Named("timeouts")[1]
		AssertEqual(2000, Value, "every phase of a probe is bounded to two seconds")
	AssertEqual(4, Http.Named("timeouts")[1].Length)
	AssertEqual("http://relay.invalid:3128", Http.Named("proxy")[1][1], "the resolved relay is used")
	AssertEqual("Bearer k", Http.Headers["Authorization"])
	Deadline := Http.Named("deadline")[1]
	AssertEqual(Owner["network_start_tick"], Deadline[1], "the request inherits the probe's start")
	AssertEqual(60000, Deadline[2], "and its whole budget")
	AssertEqual(ObjPtr(Route), ObjPtr(Http.Named("admission")[1][1]), "the request keeps the admitted route")
	AssertTrue(HasMethod(Http.Named("admission")[1][2], "Call"), "and the resolver it came from")
	AssertEqual(1, Polled.Length, "the answer is then awaited")
	AssertEqual(ObjPtr(Http), ObjPtr(Polled[1][1]))
	AssertEqual(Owner["network_start_tick"], Polled[1][3])
	AssertEqual(60000, Polled[1][4])
	AssertEqual(ObjPtr(Owner), ObjPtr(Polled[1][5]))
	AssertEqual(false, Env.Continue.Call(Route), "a route resolved twice sends nothing more")
	AssertEqual(1, Env.Creates)
	AssertEqual(0, Env.Results.Length)
	AssertEqual(0, Http.Aborts)
	_LRRP_Supersede()
	AssertEqual(1, Http.Aborts, "a newer probe stops the one in flight")
}
Test("readiness probe: a resolved route sends one bounded request", _LRRP_Run.Bind(_LRRP_RouteSends))

_LRRP_RouteVariants(Env) {
	Owner := _LRRP_Started(Env)
	Env.Http.StatusCode := 204
	AssertEqual(true, Env.Continue.Call(Map("ok", true, "inherit", true, "proxy", "http://unused.invalid:1")))
	AssertEqual(0, Env.Http.Named("proxy").Length, "an inherited route sets no proxy")
	AssertEqual(1, Env.Http.Waits.Length, "the answer is read by the probe's own poll")
	_LRRP_AssertHeard(Env, true, "a 204 answer")

	Owner := _LRRP_Started(Env)
	Env.Continue.Call(Map("ok", true))
	AssertEqual("", Env.Http.Named("proxy")[1][1], "a route naming no proxy goes direct")

	; A transport without a deadline or a proxy admission of its own still sends
	_LRRP_Started(Env)
	Env.Http := _LRRP_Http()
	AssertEqual(true, Env.Continue.Call(_LRRP_Direct()))
	AssertEqual(1, Env.Http.Sends)
	_LRRP_AssertHeard(Env, true, "a plain transport")
}
Test("readiness probe: the route decides the proxy and the transport its extras", _LRRP_Run.Bind(_LRRP_RouteVariants))

_LRRP_RouteRefused(Env) {
	for Name, Route in Map("no receipt", 0, "an empty receipt", Map(), "a refused receipt", Map("ok", false)) {
		_LRRP_Started(Env)
		AssertEqual(true, Env.Continue.Call(Route), "the probe is settled by " . Name)
		_LRRP_AssertHeard(Env, false, Name)
		AssertEqual(0, Env.Creates, "no request is created for " . Name)
	}
	_LRRP_Started(Env)
	Suspend(true)
	try Settled := Env.Continue.Call(_LRRP_Direct())
	finally Suspend(false)
	AssertEqual(true, Settled)
	_LRRP_AssertHeard(Env, false, "a paused driver")
	AssertEqual(0, Env.Creates, "a paused driver creates no request")

	_LRRP_Started(Env)
	_LRRP_Supersede()
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a superseded probe's route is refused")
	AssertEqual(0, Env.Creates)
	AssertEqual(0, Env.Results.Length, "and its caller hears nothing")
}
Test("readiness probe: a refused route, a pause and a newer probe create no request", _LRRP_Run.Bind(_LRRP_RouteRefused))

_LRRP_RouteAtTheDeadline(Env) {
	for Row in [[1, 1, true], [0, 0, false]] {
		Owner := _LRRP_Started(Env)
		_LRRP_HoldAt(Owner, Row[1])
		AssertEqual(true, Env.Continue.Call(_LRRP_Direct()))
		AssertEqual(Row[2], Env.Creates, "requests created with " . Row[1] . " ms left")
		_LRRP_AssertHeard(Env, Row[3], "a route with " . Row[1] . " ms left")
	}
}
Test("readiness probe: a route resolved in the last millisecond still sends", _LRRP_Run.Bind(_LRRP_RouteAtTheDeadline))

_LRRP_RouteInterrupted(Env) {
	; Superseded while the request object is built
	Started := _LRRP_Started(Env, Map("create_http", () => (_LRRP_Supersede(), Env.Http)))
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()))
	AssertEqual(0, Env.Http.Calls.Length, "a request without an owner is not even opened")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")
	AssertEqual(0, Env.Results.Length)

	; Superseded while its headers are set
	_LRRP_Started(Env)
	Env.Http.OnHeader := _LRRP_Supersede
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()))
	AssertEqual(0, Env.Http.Sends, "a request superseded before its send never leaves")
	AssertEqual(0, Env.Results.Length)

	; Paused while its headers are set
	Owner := _LRRP_Started(Env)
	Env.Http.OnHeader := (*) => Suspend(true)
	try Sent := Env.Continue.Call(_LRRP_Direct())
	finally Suspend(false)
	AssertEqual(false, Sent)
	AssertEqual(0, Env.Http.Sends, "a request paused before its send never leaves")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")
	AssertEqual(0, Env.Results.Length)
}
Test("readiness probe: a request interrupted before its send never leaves", _LRRP_Run.Bind(_LRRP_RouteInterrupted))

_LRRP_RouteFaults(Env) {
	_Raise(*) {
		throw Error("no request")
	}
	Owner := _LRRP_Started(Env, Map("create_http", _Raise))
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a request that cannot be built")
	_LRRP_AssertHeard(Env, false, "a request that cannot be built")

	Owner := _LRRP_Started(Env)
	Env.Http.OnHeader := _Raise
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a request that cannot be prepared")
	_LRRP_AssertHeard(Env, false, "a request that cannot be prepared")
	AssertEqual(1, Env.Http.Aborts, "is dropped")
	AssertEqual(0, Env.Http.Sends)
	AssertFalse(LLM_AuxIsCurrent(Owner))
}
Test("readiness probe: a request that cannot be built or prepared reads as unreachable", _LRRP_Run.Bind(_LRRP_RouteFaults))





; ===============================================
; ===============================================
; ======= 2/ Sending on the managed route =======
; ===============================================
; ===============================================

_LRRP_ManagedSends(Env) {
	Settings := (*) => Map()
	Env.Http.Ready := false
	Owner := 0
	; The next look comes by a timer: the first one is counted before it.
	Waits := TestTimersHeld(() => (Owner := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult,
		_LRRP_Owner(), _LRRP_Port(Env, Map("managed_settings", Settings))), Env.Http.Waits.Length))
	Http := Env.Http
	AssertEqual(0, Env.Resolved.Length, "the managed worker resolves its own proxy")
	AssertEqual(1, Env.Creates)
	AssertEqual(1, Http.Sends)
	Routing := Http.Named("routing")[1]
	AssertEqual(ObjPtr(Settings), ObjPtr(Routing[1]), "the worker reads the port's settings")
	AssertTrue(Routing[2].Call(), "and asks whether the probe is still wanted")
	Deadline := Http.Named("deadline")[1]
	AssertEqual(Owner["network_start_tick"], Deadline[1])
	AssertEqual(60000, Deadline[2])
	AssertEqual(2000, Http.ConnectTimeoutMs, "the connection alone may take two seconds")
	Open := Http.Named("open")[1]
	AssertEqual("GET", Open[1])
	AssertEqual("https://alpha.invalid/v1/models", Open[2])
	AssertEqual(true, Open[3])
	AssertEqual("Bearer k", Http.Headers["Authorization"])
	AssertEqual(1, Waits, "its answer is awaited at once")
	_LRRP_Supersede()
	AssertEqual(1, Http.Aborts, "a newer probe stops the one in flight")
	AssertFalse(Routing[2].Call(), "and tells its worker so")
	AssertEqual(0, Env.Results.Length)

	Env.Http := _LRRP_CurlHttp()
	Env.Http.Ready := false
	AssertEqual(true, _LLMRemote_DispatchManagedReady(_LRRP_Owner(), Env.OnResult, "https://x.invalid/models", "openai", "k",
		Map("create_http", () => Env.Http)))
	AssertEqual(0, Env.Http.Named("routing")[1][1], "a port without settings leaves the system's")
}
Test("readiness probe: the managed route sends one bounded request", _LRRP_Run.Bind(_LRRP_ManagedSends))

; Sends one managed probe through Create and returns what the dispatch answers.
_LRRP_Managed(Env, Owner, Create := 0) {
	Env.Creates := 0, Env.Results := []
	_Create() {
		Env.Creates += 1
		return Create ? Create.Call() : Env.Http
	}
	return _LLMRemote_DispatchManagedReady(Owner, Env.OnResult, "https://x.invalid/models", "openai", "k",
		Map("create_http", _Create))
}

_LRRP_ManagedInterrupted(Env) {
	Stale := _LRRP_Owner()
	_LRRP_Supersede()
	AssertEqual(false, _LRRP_Managed(Env, Stale), "a superseded probe is refused")
	AssertEqual(0, Env.Creates)

	Owner := _LRRP_Owner()
	Suspend(true)
	try Sent := _LRRP_Managed(Env, Owner)
	finally Suspend(false)
	AssertEqual(false, Sent, "a paused driver probes nothing")
	AssertEqual(0, Env.Creates)

	Env.Http := _LRRP_CurlHttp()
	AssertEqual(false, _LRRP_Managed(Env, _LRRP_Owner(), () => (_LRRP_Supersede(), Env.Http)))
	AssertEqual(0, Env.Http.Calls.Length, "a request without an owner is not configured")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")

	Env.Http := _LRRP_CurlHttp()
	Env.Http.OnHeader := _LRRP_Supersede
	AssertEqual(false, _LRRP_Managed(Env, _LRRP_Owner()))
	AssertEqual(0, Env.Http.Sends, "a request superseded before its send never leaves")

	Env.Http := _LRRP_CurlHttp()
	Env.Http.OnHeader := (*) => Suspend(true)
	try Sent := _LRRP_Managed(Env, _LRRP_Owner())
	finally Suspend(false)
	AssertEqual(false, Sent)
	AssertEqual(0, Env.Http.Sends, "a request paused before its send never leaves")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")
	AssertEqual(0, Env.Results.Length, "no interrupted probe answers its caller")
}
Test("readiness probe: a managed request interrupted before its send never leaves", _LRRP_Run.Bind(_LRRP_ManagedInterrupted))

_LRRP_ManagedRefused(Env) {
	Env.Http.SendResult := false
	Owner := _LRRP_Owner()
	AssertEqual(true, _LRRP_Managed(Env, Owner), "a worker that refuses the request settles the probe")
	_LRRP_AssertHeard(Env, false, "a refused worker")
	AssertEqual(1, Env.Http.Aborts, "and the request is dropped")
	AssertEqual(0, Env.Http.Waits.Length, "with no answer to await")
	AssertFalse(LLM_AuxIsCurrent(Owner))
}
Test("readiness probe: a managed worker that refuses the request reads as unreachable", _LRRP_Run.Bind(_LRRP_ManagedRefused))
