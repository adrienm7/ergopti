; tests/unit/ai/api/test_remote_readiness_probe.ahk

; ==============================================================================
; MODULE: Remote Readiness Probe
; DESCRIPTION:
; Saving an API entry and listing its models both ask the provider's /models
; route once, inside one budget and for one auxiliary owner. These cases drive
; its admission through the transport port with a recording request: the budget,
; the owner, the address of each format and the entries refused before any
; request. Its fixtures also serve test_remote_readiness_dispatch.ahk and
; test_remote_readiness_answer.ahk. No request leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A request that records what the probe asks of it.
class _LRRP_Http {
	Calls := []
	Headers := Map()
	Aborts := 0
	Sends := 0
	Waits := []
	Ready := true
	SendResult := true
	StatusCode := 200
	Body := ""
	OnHeader := 0

	Named(Name) {
		Found := []
		for Call in this.Calls
			if (Call[1] == Name)
				Found.Push(Call[2])
		return Found
	}

	SetManagedRouting(Args*) => this.Calls.Push(["routing", Args])
	SetTimeouts(Args*) => this.Calls.Push(["timeouts", Args])
	SetProxy(Args*) => this.Calls.Push(["proxy", Args])
	Open(Args*) => this.Calls.Push(["open", Args])

	SetRequestHeader(Name, Value) {
		this.Headers[Name] := Value
		if IsObject(this.OnHeader)
			this.OnHeader.Call()
	}

	Send(*) {
		this.Sends += 1
		return this.SendResult
	}

	Abort() {
		this.Aborts += 1
		return true
	}

	WaitForResponse(Seconds) {
		this.Waits.Push(Seconds)
		if (this.Ready == "broken")
			throw Error("the connection dropped")
		return this.Ready
	}

	Status {
		get {
			if (this.StatusCode == "broken")
				throw Error("no status")
			return this.StatusCode
		}
	}

	ResponseText {
		get {
			if (this.Body == "broken")
				throw Error("no body")
			return this.Body
		}
	}
}

; The same with the curl request's own deadline and proxy admission.
class _LRRP_CurlHttp extends _LRRP_Http {
	SetDeadline(Args*) => this.Calls.Push(["deadline", Args])
	SetProxyAdmission(Args*) => this.Calls.Push(["admission", Args])
}

; A real curl request that already holds its answer: nothing is spawned.
class _LRRP_AnsweredCurl extends CurlAsyncRequest {
	static Answered(Status, Body, EncodingValid) {
		Http := _LRRP_AnsweredCurl()
		Http.Status := Status
		Http.ResponseText := Body
		Http.ResponseEncodingValid := EncodingValid
		return Http
	}

	WaitForResponse(*) => true
}

; An owner whose network clock the test holds at Elapsed ms.
class _LRRP_HeldOwner extends Map {
	__Item[Key] {
		get {
			if (Key == "network_start_tick") {
				Tick := A_TickCount
				while (A_TickCount == Tick)
					continue
				return A_TickCount - this.Elapsed
			}
			return super[Key]
		}
		set => super[Key] := Value
	}
}

; Retires every auxiliary owner a case left, without cancelling its work.
_LRRP_RetireOwners() {
	global _LLM_AuxOwners
	Left := []
	for Kind, Owner in _LLM_AuxOwners
		Left.Push(Owner)
	for Owner in Left
		_LLM_AuxRetireOwner(Owner, false)
}

; Runs Body(Env) with fixture providers, one keyless local server, private
; auxiliary owners and a readiness budget of 60 s, then puts everything back.
; Env.Results receives what the probe's caller hears, Env.Lines the log.
_LRRP_Run(Body) {
	global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_LOCAL_SERVER_SCANS, LLM_AGENT_FORMAT
	global LLM_REMOTE_READY_PING_DEADLINE_MS, _LLM_AuxOwners, _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED
	Saved := { Providers: LLM_API_PROVIDERS, Servers: LLM_LOCAL_API_SERVERS, Scans: LLM_LOCAL_SERVER_SCANS,
		Budget: LLM_REMOTE_READY_PING_DEADLINE_MS, Owners: _LLM_AuxOwners, Sink: _LOGGER_TEST_SINK, Info: _LOGGER_INFO_ENABLED }
	Env := { Results: [], Lines: [], Resolved: [], Creates: 0, Http: _LRRP_CurlHttp(), Continue: 0 }
	Env.OnResult := (Value) => Env.Results.Push(Value)
	try {
		LLM_API_PROVIDERS := Map(
			"openai_compat", Map("Format", "openai", "BaseUrl", ""),
			"alpha", Map("Format", "openai", "BaseUrl", "https://alpha.invalid/v1"),
			"claude", Map("Format", "anthropic", "BaseUrl", "https://claude.invalid/v1"),
			"gem", Map("Format", "gemini", "BaseUrl", "https://gem.invalid/v1beta"),
			"agent", Map("Format", LLM_AGENT_FORMAT, "BaseUrl", "https://agent.invalid/v1"),
			"decide", Map("Format", "decisions", "BaseUrl", "https://decide.invalid/answer"),
			"nearby", Map("Format", "openai", "BaseUrl", "http://127.0.0.1:9/v1"))
		LLM_LOCAL_API_SERVERS := Map("nearby", Map("auth", "optional", "base_url", "http://127.0.0.1:9/v1"))
		LLM_LOCAL_SERVER_SCANS := Map()
		LLM_REMOTE_READY_PING_DEADLINE_MS := 60000
		_LLM_AuxOwners := Map()
		_LOGGER_INFO_ENABLED := true
		LoggerSetTestSink((Line) => Env.Lines.Push(Line))
		Body(Env)
	} finally {
		if A_IsSuspended
			Suspend(false)
		_LRRP_RetireOwners()
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_INFO_ENABLED := Saved.Info
		_LLM_AuxOwners := Saved.Owners
		LLM_REMOTE_READY_PING_DEADLINE_MS := Saved.Budget
		LLM_LOCAL_SERVER_SCANS := Saved.Scans
		LLM_LOCAL_API_SERVERS := Saved.Servers
		LLM_API_PROVIDERS := Saved.Providers
	}
}

; The proxy-resolving port: the test holds the continuation.
_LRRP_Port(Env, Extra := 0) {
	_Resolve(Url, Proceed) {
		Env.Resolved.Push(Url)
		Env.Continue := Proceed
		return true
	}
	_Create() {
		Env.Creates += 1
		return Env.Http
	}
	Port := Map("resolve_proxy", _Resolve, "create_http", _Create)
	if (Extra is Map)
		for Name, Value in Extra
			Port[Name] := Value
	return Port
}

_LRRP_Direct() {
	return Map("ok", true, "inherit", false, "proxy", "")
}

; An owner of one probe, with the network clock LLM_RemoteIsReady_Async gives it.
_LRRP_Owner(Elapsed := 0, Timeout := 60000) {
	Owner := LLM_AuxBegin("probe_fixture", Map("backend", "api", "endpoint", "https://alpha.invalid/v1", "identity", "fixture"))
	Owner["network_start_tick"] := A_TickCount - Elapsed
	Owner["network_timeout_ms"] := Timeout
	return Owner
}

; Replaces the fixture's owner, as a newer probe of the same entry does.
_LRRP_Supersede(*) {
	return LLM_AuxBegin("probe_fixture", Map())
}

; Holds an owner's network clock so that Left ms of its budget remain.
_LRRP_HoldAt(Owner, Left) {
	Owner.Elapsed := Owner["network_timeout_ms"] - Left
	Owner.Base := _LRRP_HeldOwner.Prototype
}

_LRRP_CountLines(Env, Needle) {
	Count := 0
	for Line in Env.Lines
		Count += InStr(Line, Needle, true) > 0
	return Count
}

; One callback, with this exact value.
_LRRP_AssertHeard(Env, Expected, Message) {
	AssertEqual(1, Env.Results.Length, Message . ": the caller hears once")
	AssertEqual(Expected, Env.Results[1], Message)
}





; ========================================
; ========================================
; ======= 2/ Admitting a readiness =======
; ========================================
; ========================================

_LRRP_BudgetAdmission(Env) {
	global LLM_REMOTE_READY_PING_DEADLINE_MS
	Refusal := "Error: Readiness requires an initialized canonical request budget."
	for Row in [[0, false], [-1, false], ["30000", false], [30000.0, false], [0x80000000, false],
			[1, true], [0x7fffffff, true]] {
		LLM_REMOTE_READY_PING_DEADLINE_MS := Row[1]
		Env.Resolved := [], Thrown := ""
		try LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
		catch Error as Err
			Thrown := Type(Err) . ": " . Err.Message
		AssertEqual(Row[2] ? "" : Refusal, Thrown, "the refusal of a budget of " . String(Row[1]) . " (" . Type(Row[1]) . ")")
		AssertEqual(Row[2] ? 1 : 0, Env.Resolved.Length, "probes started with a budget of " . String(Row[1]))
	}
	LLM_REMOTE_READY_PING_DEADLINE_MS := unset
	Thrown := ""
	try LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
	catch Error as Err
		Thrown := Type(Err) . ": " . Err.Message
	AssertEqual(Refusal, Thrown, "a budget never set is refused with the same words")
}
Test("readiness probe: only a loaded native budget starts one", _LRRP_Run.Bind(_LRRP_BudgetAdmission))

_LRRP_BudgetDefaults() {
	global LLM_REMOTE_READY_PING_DEADLINE_MS, LLM_REMOTE_READY_PING_POLL_MS
	AssertEqual(0, LLM_REMOTE_READY_PING_DEADLINE_MS, "before the shared timings load there is no budget to probe with")
	AssertEqual(250, LLM_REMOTE_READY_PING_POLL_MS, "a pending probe is read four times a second")
}
Test("readiness probe: its budget comes from the shared timings alone", _LRRP_BudgetDefaults)

_LRRP_OwnerIdentity(Env) {
	Bare := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
	AssertEqual("remote_ready", Bare["kind"], "an unsaved entry's probe")
	AssertEqual("", Bare["identity"])
	AssertEqual("", Bare["endpoint"], "the entry gives no address")
	AssertEqual("api", Bare["backend"])
	Saved := LLM_RemoteIsReady_Async(Map("Id", "e1", "Provider", "alpha", "BaseUrl", "https://own.invalid/v2", "Token", "k"),
		Env.OnResult, 0, _LRRP_Port(Env))
	AssertEqual("api_validation:e1", Saved["kind"], "a saved entry's validation belongs to that entry")
	AssertEqual("e1", Saved["identity"])
	AssertEqual("https://own.invalid/v2", Saved["endpoint"])
	Mine := _LRRP_Owner()
	Given := LLM_RemoteIsReady_Async(Map("Id", "e1", "Provider", "alpha", "Token", "k"), Env.OnResult, Mine, _LRRP_Port(Env))
	AssertEqual(ObjPtr(Mine), ObjPtr(Given), "a caller's own owner is used as it is")
	AssertTrue(LLM_AuxIsCurrent(Saved), "and retires no validation of the entry")
	AssertEqual(0, Env.Results.Length, "nothing is answered yet")
}
Test("readiness probe: each probe belongs to its entry or to its caller's owner", _LRRP_Run.Bind(_LRRP_OwnerIdentity))

_LRRP_Addresses(Env) {
	global LLM_AGENT_FORMAT
	; [entry, address asked]
	Rows := [
		[Map("Provider", "alpha", "Token", "k"), "https://alpha.invalid/v1/models"],
		[Map("Provider", "alpha", "BaseUrl", "https://own.invalid/v2/", "Token", "k"), "https://own.invalid/v2/models"],
		[Map("BaseUrl", "https://compat.invalid/v1", "Token", "k"), "https://compat.invalid/v1/models"],
		[{ Provider: "alpha", Token: "k" }, "https://alpha.invalid/v1/models"],
		[Map("Provider", "claude", "Token", "k"), "https://claude.invalid/v1/models"],
		[Map("Provider", "agent", "Token", "k"), "https://agent.invalid/v1/models"],
		[Map("Provider", "gem", "Token", "k"), "https://gem.invalid/v1beta/models?key=k"],
		[Map("Provider", "nearby", "Token", ""), "http://127.0.0.1:9/v1/models"]
	]
	for Row in Rows {
		Env.Resolved := []
		LLM_RemoteIsReady_Async(Row[1], Env.OnResult, 0, _LRRP_Port(Env))
		AssertEqual(1, Env.Resolved.Length, "one probe for " . Row[2])
		AssertEqual(Row[2], Env.Resolved[1])
	}
	AssertEqual(0, Env.Results.Length)
}
Test("readiness probe: each provider format is asked at its own models address", _LRRP_Run.Bind(_LRRP_Addresses))

_LRRP_Refusals(Env) {
	global LLM_API_TOKEN_DPAPI_PREFIX
	Sealed := LLM_API_TOKEN_DPAPI_PREFIX . "QUJD"
	AssertTrue(LLM_ApiToken_Unusable(Sealed), "precondition: a key still encrypted is unusable")
	Rows := [
		["an unknown provider", Map("Provider", "nobody", "BaseUrl", "https://own.invalid/v1", "Token", "k")],
		["no address at all", Map("Provider", "openai_compat", "Token", "k")],
		["an address without a scheme", Map("Provider", "alpha", "BaseUrl", "own.invalid", "Token", "k")],
		["a C1 control character in the address", Map("Provider", "alpha", "BaseUrl", "https://own.invalid/v" . Chr(0x85), "Token", "k")],
		["a key still encrypted", Map("Provider", "alpha", "Token", Sealed)],
		["no key for a remote provider", Map("Provider", "alpha", "Token", "")],
		["a control character in the key", Map("Provider", "alpha", "Token", "k" . Chr(1))],
		["a decisions provider, which lists no model", Map("Provider", "decide", "Token", "k")]
	]
	for Row in Rows {
		Env.Results := [], Env.Resolved := []
		Owner := LLM_RemoteIsReady_Async(Row[2], Env.OnResult, 0, _LRRP_Port(Env))
		_LRRP_AssertHeard(Env, false, "refused: " . Row[1])
		AssertEqual(0, Env.Resolved.Length, "nothing is asked with " . Row[1])
		AssertTrue(Owner is Map, "the caller still receives the owner: " . Row[1])
		AssertFalse(LLM_AuxIsCurrent(Owner), "which is finished: " . Row[1])
	}
}
Test("readiness probe: an unusable entry is refused without a request", _LRRP_Run.Bind(_LRRP_Refusals))

_LRRP_DirectSend(Env) {
	; [format, listing query, address]
	Rows := [
		["openai", "", "https://x.invalid/v1/models"],
		["openai", "limit=1000", "https://x.invalid/v1/models?limit=1000"],
		["gemini", "", "https://x.invalid/v1/models?key=k"],
		["gemini", "pageSize=1000", "https://x.invalid/v1/models?key=k&pageSize=1000"]
	]
	for Row in Rows {
		Env.Resolved := []
		Owner := _LRRP_Owner()
		if (Row[2] != "")
			Owner["listing_query"] := Row[2]
		Returned := _LLMRemote_ReadySend(Owner, Env.OnResult, "https://x.invalid/v1/", Row[1], "k", _LRRP_Port(Env))
		AssertEqual(ObjPtr(Owner), ObjPtr(Returned))
		AssertEqual(1, Env.Resolved.Length)
		AssertEqual(Row[3], Env.Resolved[1], "the address of a " . Row[1] . " probe with the query '" . Row[2] . "'")
	}
	AssertEqual(0, Env.Results.Length)
}
Test("readiness probe: a listing's page query joins the address", _LRRP_Run.Bind(_LRRP_DirectSend))

_LRRP_ResolverFailures(Env) {
	_Raise(*) {
		throw Error("no resolver")
	}
	for Name, Resolver in Map("refused", (*) => false, "raised", _Raise) {
		Env.Results := []
		Owner := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0,
			_LRRP_Port(Env, Map("resolve_proxy", Resolver)))
		_LRRP_AssertHeard(Env, false, "a proxy resolution " . Name)
		AssertFalse(LLM_AuxIsCurrent(Owner), "the owner is finished once the resolution is " . Name)
	}
	AssertEqual(0, Env.Creates, "no request is created without a route")
}
Test("readiness probe: a proxy resolution that fails reads as unreachable", _LRRP_Run.Bind(_LRRP_ResolverFailures))

_LRRP_BudgetExpires(Env) {
	global LLM_REMOTE_READY_PING_DEADLINE_MS, TEST_NATIVE_SETTLE_TIMEOUT_MS
	LLM_REMOTE_READY_PING_DEADLINE_MS := 30
	Owner := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
	Started := A_TickCount
	while (Env.Results.Length == 0 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS)
		Sleep(1)
	_LRRP_AssertHeard(Env, false, "a route never resolved")
	AssertFalse(LLM_AuxIsCurrent(Owner))
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a route resolved too late is refused")
	AssertEqual(0, Env.Creates, "and creates no request")
}
Test("readiness probe: its own budget ends it when nothing answers", _LRRP_Run.Bind(_LRRP_BudgetExpires))

_LRRP_CompleteAndDeadline(Env) {
	Owner := _LRRP_Owner()
	AssertEqual(true, _LLMRemote_CompleteReady(Owner, Env.OnResult, "answer"), "a current owner's answer is delivered")
	_LRRP_AssertHeard(Env, "answer", "a current owner")
	AssertFalse(LLM_AuxIsCurrent(Owner), "and its owner is finished")
	AssertEqual(false, _LLMRemote_CompleteReady(Owner, Env.OnResult, "late"), "a second answer is refused")
	AssertEqual(false, _LLMRemote_ReadyDeadline(Owner, Env.OnResult), "a finished probe's deadline does nothing")
	AssertEqual(false, _LLMRemote_ReadyOwnerIsCurrent(0), "no owner is no current owner")
	AssertEqual(1, Env.Results.Length)

	Env.Results := []
	AssertEqual(true, _LLMRemote_ReadyDeadline(_LRRP_Owner(), Env.OnResult), "a current probe's deadline ends it")
	_LRRP_AssertHeard(Env, false, "a probe at its deadline")

	_Raise(*) {
		throw Error("the caller failed")
	}
	Owner := _LRRP_Owner()
	AssertEqual(true, _LLMRemote_CompleteReady(Owner, _Raise, true))
	AssertFalse(LLM_AuxIsCurrent(Owner), "a caller that raises still frees the owner")
	AssertEqual(1, _LRRP_CountLines(Env, "Callback 'on_result' raised: the caller failed"), "and is logged by its callback")
}
Test("readiness probe: an answer is delivered once, to the current owner", _LRRP_Run.Bind(_LRRP_CompleteAndDeadline))
