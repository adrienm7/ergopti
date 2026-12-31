; tests/unit/ai/api/remote/test_remote_default_transport.ahk

; ==============================================================================
; MODULE: Remote Default Transport
; DESCRIPTION:
; A readiness probe given no transport builds the driver's own request, on both
; routes, and a late answer names what its network worker went through. The
; recording request replaces the driver's constructor: nothing leaves.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Env) with the driver's own request replaced by Env's.
_RDT_Run(Body) {
	_LRRP_Run(_Body)
	_Body(Env) {
		Had := CurlAsyncRequest.HasOwnProp("Call")
		Saved := Had ? CurlAsyncRequest.GetOwnPropDesc("Call") : 0
		CurlAsyncRequest.DefineProp("Call", {Call: (*) => (Env.Creates += 1, Env.Http)})
		try Body(Env)
		finally {
			if Had
				CurlAsyncRequest.DefineProp("Call", Saved)
			else
				CurlAsyncRequest.DeleteProp("Call")
		}
	}
}

_RDT_ProxyRoute(Env) {
	Port := _LRRP_Port(Env, Map("poll_ready", (*) => 0))
	Port.Delete("create_http")
	LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, _LRRP_Owner(), Port)
	AssertEqual(0, Env.Creates, "no request exists before its route is known")
	AssertEqual(true, Env.Continue.Call(_LRRP_Direct()))
	AssertEqual(1, Env.Creates)
	AssertEqual(1, Env.Http.Sends, "the driver's own request asks the provider")
	AssertEqual("https://alpha.invalid/v1/models", Env.Http.Named("open")[1][2])
}
Test("remote transport: a resolved route is asked by the driver's own request", _RDT_Run.Bind(_RDT_ProxyRoute))

_RDT_ManagedRoute(Env) {
	Env.Http.Ready := false
	AssertEqual(true, _LLMRemote_DispatchManagedReady(_LRRP_Owner(), Env.OnResult, "https://x.invalid/models", "openai", "k"))
	AssertEqual(1, Env.Creates)
	AssertEqual(1, Env.Http.Sends, "the driver's own request asks the provider")
	AssertEqual("https://x.invalid/models", Env.Http.Named("open")[1][2])
}
Test("remote transport: the managed route is asked by the driver's own request", _RDT_Run.Bind(_RDT_ManagedRoute))

_RDT_LateWorker(Steps, Logged, Fx) {
	Entry := _LRP_Http(Fx)
	Entry["http"].ManagedSteps := Steps
	Entry["start_tick"] := A_TickCount - 5000, Entry["timeout_ms"] := 1
	_LLMRemote_PollRequest(301)
	AssertEqual(1, _LRL_Logged(Fx, "WARNING", "Poll deadline exceeded for req_id=301 — aborting."))
	AssertEqual(Logged, _LRL_Logged(Fx, "WARNING", "The network worker of req_id=301 went through: " . Steps . "."))
	_LRP_AssertGone("a late request")
}
Test("remote transport: a late request names the steps of its worker",
	_LRL_Run.Bind(_RDT_LateWorker.Bind("resolve,connect", 1)))
Test("remote transport: a late request without a noted step names none", _LRL_Run.Bind(_RDT_LateWorker.Bind("", 0)))
