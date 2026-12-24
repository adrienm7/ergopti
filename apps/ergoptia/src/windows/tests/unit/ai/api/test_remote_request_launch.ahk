; tests/unit/ai/api/test_remote_request_launch.ahk

; ==============================================================================
; MODULE: Remote Request Launch
; DESCRIPTION:
; What LLM_RemoteGenerate_Async and LLM_RemotePostBody_Async hand to the
; managed transport: the exact request, its budget, the refusals that send
; nothing, and the one callback each outcome delivers. The transport object is
; a recorder built on the real facade class, so nothing leaves the process.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; What the module publishes at load, before any boot step or test touches it.
global _LRL_AtLoad := Map("timeout", LLM_REMOTE_TIMEOUT_MS, "poll", LLM_REMOTE_POLL_MS,
	"post", _LLM_Remote_PostBodyFn, "cap", LLM_REMOTE_MAX_INFLIGHT, "connect", LLM_REMOTE_CONNECT_TIMEOUT_MS,
	"counter", _LLM_Remote_AsyncCounter)

; Every global a scenario may replace.
_LRL_GlobalNames() {
	return ["LLM_API_PROVIDERS", "LLM_LOCAL_API_SERVERS", "LLM_LOCAL_SERVER_SCANS", "LLM_REMOTE_MODEL_PRICES",
		"LLM_REMOTE_TIMEOUT_MS", "LLM_REMOTE_POLL_MS", "LLM_REMOTE_MAX_INFLIGHT", "LLM_REMOTE_CONNECT_TIMEOUT_MS",
		"_LLM_Remote_Async", "_LLM_Remote_AsyncCounter", "_LLM_Remote_BackboardExchanges",
		"_LLM_Remote_BackboardAssistants", "_LLM_Remote_RetryOf", "_LLM_Remote_PostBodyFn",
		"_LLM_ThinkingRefused", "_LLM_CurlCleanupDebt", "_LLM_CurlCleanupDebtCounter",
		"_LLM_CurlCleanupRetryTimer", "LLM_CURL_CLEANUP_RETRY_MS", "HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION",
		"_LOGGER_TEST_SINK", "_LOGGER_INFO_ENABLED", "_LOGGER_REPEAT_ENABLED", "_LOGGER_DEDUP_KEY",
		"_LOGGER_DEDUP_COUNT", "_ProxyOverrideStored", "_ProxyOverridePublished", "_ProxyOverrideSealed",
		"_ProxyOverrideBootSealSource"]
}

_LRL_Snapshot() {
	global
	local Saved := Map(), Name
	for Name in _LRL_GlobalNames()
		Saved[Name] := %Name%
	return Saved
}

_LRL_Restore(Saved) {
	global
	local Name, Value
	for Name, Value in Saved
		%Name% := Value
}

; Runs Body(Fx) with empty registries, a fixture catalogue, a recording
; transport and a log capture; everything is put back.
; Fx: Calls (what the callbacks heard), Https (transports built), Posts (raw
; bodies handed to the Backboard port), Lines (log), Hooks (transport step -> Func).
_LRL_Run(Body) {
	global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_LOCAL_SERVER_SCANS, LLM_REMOTE_MODEL_PRICES
	global LLM_REMOTE_TIMEOUT_MS, LLM_REMOTE_POLL_MS, LLM_REMOTE_MAX_INFLIGHT, LLM_REMOTE_CONNECT_TIMEOUT_MS
	global _LLM_Remote_Async, _LLM_Remote_BackboardExchanges, _LLM_Remote_BackboardAssistants
	global _LLM_Remote_RetryOf, _LLM_Remote_PostBodyFn, _LLM_ThinkingRefused, _LLM_CurlCleanupDebt
	global _LLM_CurlCleanupRetryTimer, LLM_CURL_CLEANUP_RETRY_MS
	global _LOGGER_INFO_ENABLED, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Fx := { Calls: [], Https: [], Posts: [], Lines: [], Hooks: Map(), Accept: true, Refuse: 0 }
	Saved := _LRL_Snapshot()
	HadConstructor := CurlAsyncRequest.HasOwnProp("Call")
	SavedConstructor := HadConstructor ? CurlAsyncRequest.GetOwnPropDesc("Call") : 0
	SavedCritical := Critical("Off")
	try {
		LLM_API_PROVIDERS := _LRL_Providers()
		LLM_LOCAL_API_SERVERS := Map(), LLM_LOCAL_SERVER_SCANS := Map(), LLM_REMOTE_MODEL_PRICES := Map()
		LLM_REMOTE_TIMEOUT_MS := 20000, LLM_REMOTE_POLL_MS := 600000
		LLM_REMOTE_MAX_INFLIGHT := 16, LLM_REMOTE_CONNECT_TIMEOUT_MS := 4321
		_LLM_Remote_Async := Map(), _LLM_Remote_BackboardExchanges := Map()
		_LLM_Remote_BackboardAssistants := Map(), _LLM_Remote_RetryOf := Map()
		_LLM_Remote_PostBodyFn := 0, _LLM_ThinkingRefused := Map()
		_LLM_CurlCleanupDebt := Map(), _LLM_CurlCleanupRetryTimer := 0, LLM_CURL_CLEANUP_RETRY_MS := 600000
		_LOGGER_INFO_ENABLED := true, _LOGGER_REPEAT_ENABLED := false
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		ProxyOverride_Publish("")
		LoggerSetTestSink((Line) => Fx.Lines.Push(Line))
		CurlAsyncRequest.DefineProp("Call", { Call: (*) => _LRL_NewHttp(Fx) })
		Body.Call(Fx)
	} finally {
		if HasMethod(_LLM_CurlCleanupRetryTimer, "Call")
			SetTimer(_LLM_CurlCleanupRetryTimer, 0)
		if HadConstructor
			CurlAsyncRequest.DefineProp("Call", SavedConstructor)
		else
			CurlAsyncRequest.DeleteProp("Call")
		_LRL_Restore(Saved)
		Critical(SavedCritical)
	}
}

; One provider per format, all on addresses that resolve nowhere.
_LRL_Providers() {
	Providers := Map()
	for Row in [["fx", "openai", "https://fx.invalid/v1"], ["fx_anthropic", "anthropic", "https://an.invalid/v1"],
			["fx_gemini", "gemini", "https://ge.invalid/v1beta"], ["fx_agent", "perplexity_agent", "https://ag.invalid/v1"],
			["fx_backboard", "backboard", "https://bb.invalid/api"],
			["fx_decisions", "decisions", "https://de.invalid/v1/systemone"], ["openai_compat", "openai", ""]]
		Providers[Row[1]] := Map("Label", Row[1], "Format", Row[2], "BaseUrl", Row[3], "DefaultModel", "fx-model")
	Providers["fx"]["ModelExtras"] := Map("fx-model", Map("top_k", 7))
	Providers["fx"]["RequestFields"] := Map("cache", "true")
	Providers["fx"]["ThinkingDialect"] := Map("effort", '{"reasoning_effort":"$level"}')
	return Providers
}

; The transport: the real facade with its process boundary replaced by a record.
class _LRL_Http extends CurlAsyncRequest {
	Step(Name, Detail := "") {
		this.Steps.Push(Detail == "" ? Name : Name . " " . Detail)
		if this.Fx.Hooks.Has(Name)
			this.Fx.Hooks[Name].Call(this)
	}

	Trace() {
		Text := ""
		for Line in this.Steps
			Text .= (Text == "" ? "" : "`n") . Line
		return Text
	}

	Count(Name) {
		Total := 0
		for Line in this.Steps
			Total += (Line == Name || InStr(Line, Name . " ", true) == 1) ? 1 : 0
		return Total
	}

	SetManagedRouting(Reader := 0, Current := 0) {
		this.Reader := Reader, this.Current := Current
		this.Step("routing")
	}

	SetDeadline(Start, TimeoutMs) {
		this.Start := Start
		this.Step("deadline", TimeoutMs)
	}

	SetTimeouts(Resolve, Connect, SendMs, Receive) {
		this.Step("timeouts", Resolve . "," . Connect . "," . SendMs . "," . Receive)
	}

	SetProxy(Setting, Server := "") {
		this.Step("proxy", Setting . "|" . Server)
	}

	Open(Method, Url, Async := true) {
		super.Open(Method, Url, Async)
		this.Step("open", Method . " " . Url)
	}

	SetRequestHeader(Name, Value) {
		super.SetRequestHeader(Name, Value)
		this.Step("header", Name . ": " . Value)
	}

	Send(Body) {
		this.Body := Body
		this.Step("send")
		if this.Fx.Refuse
			throw Error("the transport raised")
		return this.Fx.Accept
	}

	WaitForResponse(Seconds := "none") {
		this.Step("wait", Seconds)
		return this.Ready
	}

	Abort() {
		this.Aborted := true
		this.Step("abort")
		return true
	}
}

_LRL_NewHttp(Fx) {
	Http := Object()
	Http.Base := _LRL_Http.Prototype
	Http.__New(0)
	Http.Fx := Fx, Http.Steps := [], Http.Ready := false, Http.Body := ""
	Fx.Https.Push(Http)
	if Fx.Hooks.Has("create")
		Fx.Hooks["create"].Call(Http)
	return Http
}

; A callback that records what it heard, then raises: the driver logs the name
; of the callback that raised, so a test also sees which one it believed it ran.
_LRL_Heard(Fx, Kind, Args*) {
	Fx.Calls.Push({ Kind: Kind, Args: Args })
	throw Error("recorded " . Kind . " " . Fx.Calls.Length)
}

_LRL_Post(Fx, Resolved, Url, Payload, OnSuccess, OnFail, TimeoutMs, Kind) {
	Fx.Posts.Push({ Resolved: Resolved, Url: Url, Payload: Payload, OnSuccess: OnSuccess, OnFail: OnFail,
		TimeoutMs: TimeoutMs, Kind: Kind })
	return 900000 + Fx.Posts.Length
}

_LRL_Logged(Fx, Level, Needle) {
	Count := 0
	for Line in Fx.Lines
		Count += (InStr(Line, "[" . Level . "]", true) && InStr(Line, Needle, true)) ? 1 : 0
	return Count
}

; The request heard exactly one failure, with this reason, status and text.
_LRL_AssertFailed(Fx, Reason, Message, Status := 0, Text := "") {
	AssertEqual(1, Fx.Calls.Length, Message . ": one callback")
	AssertEqual("on_fail", Fx.Calls[1].Kind, Message . ": the failure one")
	Info := Fx.Calls[1].Args[1]
	AssertEqual(Reason, Info["reason"], Message . ": reason")
	AssertEqual(Status, Info["status"], Message . ": status")
	AssertEqual(Text, Info["message"], Message . ": provider text")
	AssertEqual(1, _LRL_Logged(Fx, "ERROR", "Callback 'on_fail' raised: recorded on_fail 1."), Message . ": named on_fail")
}

; The request heard exactly one success, with this text.
_LRL_AssertSucceeded(Fx, Text, Message) {
	AssertEqual(1, Fx.Calls.Length, Message . ": one callback")
	AssertEqual("on_success", Fx.Calls[1].Kind, Message . ": the success one")
	AssertEqual(Text, Fx.Calls[1].Args[1], Message . ": text")
	AssertEqual(1, _LRL_Logged(Fx, "ERROR", "Callback 'on_success' raised: recorded on_success 1."), Message . ": named on_success")
}

_LRL_Entry(Provider := "fx", Model := "fx-model", Token := "fx-key") {
	return Map("Provider", Provider, "Model", Model, "Token", Token, "BaseUrl", "")
}

_LRL_Resolved(Fmt := "openai") {
	return Map("Provider", "fx", "Format", Fmt, "BaseUrl", "https://fx.invalid/v1", "Token", "fx-key", "Model", "fx-model")
}

_LRL_Generate(Fx, Entry, Args*) {
	return LLM_RemoteGenerate_Async(Entry, "You predict.", "On se voit", 0.25,
		_LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"), Args*)
}

_LRL_PostBody(Fx, Resolved, Args*) {
	return LLM_RemotePostBody_Async(Resolved, "https://fx.invalid/v1/raw", '{"raw":1}',
		_LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"), Args*)
}

; Answers a request and polls it once, as its timer would.
_LRL_Answer(Id, Http, Status, Body) {
	Http.Ready := true, Http.Status := Status, Http.ResponseText := Body
	_LLMRemote_PollRequest(Id)
}

; The error Fn raises, or a failed assertion when it raises none.
_LRL_Raised(Fn, Message) {
	try Fn.Call()
	catch Any as Err
		return Err
	throw Error(Message . ": nothing was raised")
}

; The curl seam: a request's artifacts are Map entries and its child a record.
; Hooks: write_payload, write_config, run, temp_dir, delete, sweep.
_LRL_CurlFx(Fx) {
	Fx.Tick := 5000, Fx.Files := Map(), Fx.Order := [], Fx.Deleted := [], Fx.Runs := [], Fx.Polls := []
	Fx.Resolutions := [], Fx.Sweeps := 0, Fx.Terminated := 0, Fx.Closed := 0, Fx.Selection := 0
	Fx.Owner := Map("pid", 4242, "handle", 9242, "released", false)
	Fx.WriteOk := Map(), Fx.DeleteOk := true, Fx.CurlExists := true
	Fx.Port := Map("file_exists", (Path) => (Fx.Order.Push("exists " . Path), Fx.CurlExists),
		"temp_dir", _LRL_TempDir.Bind(Fx), "write", _LRL_Write.Bind(Fx), "delete", _LRL_Delete.Bind(Fx),
		"run", _LRL_RunChild.Bind(Fx), "poll", (Id) => Fx.Polls.Push(Id), "tick", (*) => Fx.Tick,
		"schedule_orphan_sweep", (*) => Fx.Sweeps += 1, "resolve_proxy", _LRL_ResolveProxy.Bind(Fx),
		"terminate_process", (*) => (Fx.Terminated += 1, true), "wait_process", (*) => 0,
		"close_process", (*) => (Fx.Closed += 1, true))
	return Fx.Port
}

_LRL_Hook(Fx, Name) {
	if Fx.Hooks.Has(Name)
		Fx.Hooks[Name].Call()
}

_LRL_TempDir(Fx) {
	_LRL_Hook(Fx, "temp_dir")
	return "Z:\private"
}

_LRL_Write(Fx, Path, Text) {
	Kind := RegExMatch(Path, "\.conf$") ? "config" : "payload"
	Fx.Order.Push("write " . Kind)
	Fx.Files[Kind] := { Path: Path, Text: Text }
	_LRL_Hook(Fx, "write_" . Kind)
	return Fx.WriteOk.Get(Kind, true)
}

_LRL_Delete(Fx, Path) {
	Fx.Deleted.Push(Path)
	_LRL_Hook(Fx, "delete")
	return Fx.DeleteOk
}

_LRL_RunChild(Fx, Command, WorkingDir, Options, &Pid, &ProcessOwner) {
	Fx.Order.Push("run")
	Fx.Runs.Push({ Command: Command, WorkingDir: WorkingDir, Options: Options })
	_LRL_Hook(Fx, "run")
	Pid := 4242
	ProcessOwner := Fx.Owner
}

; Records the resolution; answers at once when the scenario set a selection.
_LRL_ResolveProxy(Fx, Url, OnRoute) {
	Fx.Resolutions.Push({ Url: Url, OnRoute: OnRoute })
	_LRL_Hook(Fx, "resolve_proxy")
	if IsObject(Fx.Selection)
		OnRoute.Call(Fx.Selection)
	return true
}

; The suffixes of the deleted artifacts, in the order they were deleted.
_LRL_DeletedKinds(Fx) {
	Kinds := ""
	for Path in Fx.Deleted
		Kinds .= (Kinds == "" ? "" : " ") . RegExReplace(Path, "^Z:\\private\\ergopti_remote_\w+")
	return Kinds
}

; What the module declares before boot; the two timings stay 0 until
; LLMApiLoadTimings reads the shared registry.
_LRL_LoadState() {
	AssertEqual(0, _LRL_AtLoad["timeout"], "the request timeout waits for the shared registry")
	AssertEqual(0, _LRL_AtLoad["poll"], "the poll cadence waits for the shared registry")
	AssertEqual(0, _LRL_AtLoad["post"], "production has no body port")
	AssertEqual(0, _LRL_AtLoad["counter"], "no request id is handed out at load")
	AssertEqual(16, _LRL_AtLoad["cap"], "at most sixteen requests in flight")
	AssertEqual(5000, _LRL_AtLoad["connect"], "a connect is given up after five seconds")
}
Test("Remote launch: the module's state before boot", _LRL_LoadState)





; ======================================
; ======================================
; ======= 2/ Prediction requests =======
; ======================================
; ======================================

_LRL_GenerateWire() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Before := _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry(), "", 40, "launch_kind", 12345)
		AssertEqual(Before + 1, Id, "the next id")
		AssertEqual(Before + 1, _LLM_Remote_AsyncCounter, "is taken once")
		AssertEqual(1, Fx.Https.Length, "one transport")
		Http := Fx.Https[1]
		AssertEqual("routing`ndeadline 12345`nopen POST https://fx.invalid/v1/chat/completions`n"
			. "header Content-Type: application/json`nheader Authorization: Bearer fx-key`nsend`nwait 0",
			Http.Trace(), "the exact exchange with the transport")
		AssertEqual('{"model":"fx-model","messages":[{"role":"system","content":"You predict."},'
			. '{"role":"user","content":"On se voit"}],"temperature":0.25,"max_tokens":40,"stream":false,"top_k":7,"cache":true}',
			Http.Body, "the body, with the model's extras and the provider's fields")
		AssertEqual(4321, Http.ConnectTimeoutMs, "the connect cap")
		AssertEqual(false, Http.RevocationBestEffort, "revocation is strict")
		AssertEqual(0, Http.Reader, "the system's own proxy settings are read")
		Entry := _LLM_Remote_Async[Id]
		AssertEqual("managed_curl", Entry["transport"], "through the managed transport")
		AssertEqual("openai", Entry["format"], "its format")
		AssertEqual("fx-model", Entry["model_id_at_dispatch"], "its model")
		AssertEqual("launch_kind", Entry["kind"], "its kind")
		AssertEqual(12345, Entry["timeout_ms"], "its budget")
		AssertEqual(Entry["start_tick"], Http.Start, "counted from its reservation")
		AssertTrue(Entry["http"] == Http, "it can be cancelled by its transport")
		AssertEqual(0, Fx.Calls.Length, "nothing is delivered before an answer")
		_LRL_Answer(Id, Http, 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "the answer")
		AssertFalse(_LLM_Remote_Async.Has(Id), "a delivered request is gone")
	}
}
Test("Remote launch: a prediction's exact request, then its answer once", _LRL_GenerateWire)

_LRL_GenerateTailAndDefaults() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		Id := LLM_RemoteGenerate_Async(_LRL_Entry(), "Use PREFIX and TAIL.", "before after", 0.25,
			(*) => 0, (*) => 0, "after")
		Body := JsonParse(Fx.Https[1].Body)
		AssertEqual('PREFIX: "before after"`nTAIL: "after"', Body["messages"][2]["content"], "the tail reaches the prompt")
		AssertEqual("", _LLM_Remote_Async[Id]["kind"], "an ordinary prediction has no kind")
		AssertEqual(20000, _LLM_Remote_Async[Id]["timeout_ms"], "and the shared budget")
	}
}
Test("Remote launch: the tail text and the shared budget", _LRL_GenerateTailAndDefaults)

; Request budget, shared budget, budget sent. Backboard hands its budget to
; the body port as it is, so one millisecond is checked without a clock.
_LRL_GenerateBudgets() {
	for Row in [[0, 0, 30000], [0, 1, 1], [0, 777, 777], [1, 777, 1], [900, 777, 900]]
		_LRL_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		global LLM_REMOTE_TIMEOUT_MS, _LLM_Remote_PostBodyFn
		LLM_REMOTE_TIMEOUT_MS := Row[2]
		_LLM_Remote_PostBodyFn := _LRL_Post.Bind(Fx)
		_LRL_Generate(Fx, _LRL_Entry("fx_backboard", "openai/m"), "", "", "", Row[1])
		AssertEqual(1, Fx.Posts.Length, "one body")
		AssertEqual(Row[3], Fx.Posts[1].TimeoutMs, "request " . Row[1] . ", shared " . Row[2])
	}
}
Test("Remote launch: a prediction's own budget wins over the shared one", _LRL_GenerateBudgets)

_LRL_GenerateRefusals() {
	_LRL_Run(_Unresolved)
	_LRL_Run(_NotChat)
	_LRL_Run(_Paused)
	_LRL_Run(_Withdrawn)
	_Unresolved(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry("nowhere"))
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a refused request keeps its id")
		_LRL_AssertFailed(Fx, "dispatch", "unknown provider")
		AssertEqual(0, Fx.Https.Length, "nothing is sent")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
	}
	_NotChat(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry("fx_decisions"))
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a refused request keeps its id")
		_LRL_AssertFailed(Fx, "not_chat", "typed questions only")
		AssertEqual(1, _LRL_Logged(Fx, "WARNING",
			"Remote generation refused: 'fx_decisions' answers typed questions only, it is not a chat model."), "said once")
		AssertEqual(0, Fx.Https.Length, "nothing is sent")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
	}
	_Paused(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Suspend(true)
		try Id := _LRL_Generate(Fx, _LRL_Entry())
		finally Suspend(false)
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a refused request keeps its id")
		_LRL_AssertFailed(Fx, "dispatch", "paused driver")
		AssertEqual(1, _LRL_Logged(Fx, "ERROR",
			"Remote generation refused because the managed non-blocking transport is unavailable."), "said once")
		AssertEqual(0, Fx.Https.Length, "nothing is sent")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
	}
	_Withdrawn(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Before := _LLM_Remote_AsyncCounter
		AssertEqual(0, _LRL_Generate(Fx, _LRL_Entry(), "", "", "", 0, () => false), "no request for a withdrawn owner")
		AssertEqual(Before, _LLM_Remote_AsyncCounter, "not even an id")
		AssertEqual(0, Fx.Calls.Length + Fx.Https.Length + _LLM_Remote_Async.Count, "no callback, no transport")
	}
}
Test("Remote launch: a prediction that cannot be sent says why, once", _LRL_GenerateRefusals)

_LRL_GenerateBackboard() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_BackboardExchanges, _LLM_Remote_PostBodyFn, _LLM_Remote_AsyncCounter
		_LLM_Remote_PostBodyFn := _LRL_Post.Bind(Fx)
		Owner := { Live: true }
		Before := _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry("fx_backboard", "openai/m"), "", "", "bb_kind", 0, () => Owner.Live)
		AssertEqual(Before + 2, Id, "the exchange's own id is returned")
		AssertTrue(_LLM_Remote_BackboardExchanges.Has(Id), "and can be cancelled")
		AssertEqual(0, _LLM_Remote_Async.Count, "the prediction's reservation is handed over")
		AssertEqual("bb_kind", Fx.Posts[1].Kind, "with its kind")
		Fx.Posts[1].OnSuccess.Call('{"assistant_id":"a1"}')
		Message := JsonParse(Fx.Posts[2].Payload)
		AssertEqual("You predict.", Message["system_prompt"], "the system prompt")
		AssertEqual("On se voit", Message["content"], "the text")
		Owner.Live := false
		Fx.Posts[2].OnSuccess.Call('{"content":"demain"}')
		AssertEqual(0, Fx.Calls.Length, "the original owner still decides who hears the answer")
	}
}
Test("Remote launch: a Backboard prediction hands its reservation to the exchange", _LRL_GenerateBackboard)

; The provider refuses the thinking field once: the same request goes again
; without it, under the caller's budget, kind and owner.
_LRL_RefuseThinking(Fx, Id, Http, Text := "Unknown parameter: reasoning_effort") {
	_LRL_Answer(Id, Http, 400, '{"error":{"message":"' . Text . '"}}')
}

_LRL_GenerateRetries() {
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Success))
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Twice))
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Cancelled))
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Other))
	_Start(Fx, Args*) {
		Id := _LRL_Generate(Fx, _LRL_Entry("fx", "gpt-oss-20b"), Args*)
		AssertEqual("low", JsonParse(Fx.Https[1].Body)["reasoning_effort"], "the first request sends the field")
		return Id
	}
	_Success(Fx) {
		global _LLM_Remote_Async
		Current := () => true
		Id := _Start(Fx, "", 40, "retry_kind", 7654, Current)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1])
		AssertEqual(2, Fx.Https.Length, "the request is sent once more")
		AssertEqual(0, Fx.Calls.Length, "a correction is not a failure")
		Second := Fx.Https[2]
		AssertFalse(JsonParse(Second.Body).Has("reasoning_effort"), "without the refused field")
		AssertEqual("On se voit", JsonParse(Second.Body)["messages"][2]["content"], "the same text")
		AssertEqual("https://fx.invalid/v1/chat/completions", Second.Url, "the same address")
		Entry := _LLM_Remote_Async[Id + 1]
		AssertEqual("retry_kind", Entry["kind"], "the same kind")
		AssertEqual(7654, Entry["timeout_ms"], "the same budget")
		AssertTrue(Entry["requester_current"] == Current, "the same owner")
		_LRL_Answer(Id + 1, Second, 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "the corrected request")
	}
	_Twice(Fx) {
		Id := _Start(Fx)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1])
		_LRL_RefuseThinking(Fx, Id + 1, Fx.Https[2])
		AssertEqual(2, Fx.Https.Length, "one correction only")
		_LRL_AssertFailed(Fx, "provider_error", "the second refusal", 400, "Unknown parameter: reasoning_effort")
	}
	_Cancelled(Fx) {
		global _LLM_Remote_Async
		Id := _Start(Fx)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1])
		LLM_RemoteCancelAsync(Id)
		AssertTrue(_LLM_Remote_Async[Id + 1]["cancelled"], "cancelling the prediction cancels the corrected request")
	}
	_Other(Fx) {
		Id := _Start(Fx)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1], "model not found")
		AssertEqual(1, Fx.Https.Length, "another refusal is not corrected")
		_LRL_AssertFailed(Fx, "provider_error", "another refusal", 400, "model not found")
	}
}
; The refusal is remembered in the test store: it is emptied afterwards.
_LRL_WithoutStoredRefusal(Body) {
	try Body.Call()
	finally ST_Set(LLM_THINKING_REFUSED_KEY, Map())
}
Test("Remote launch: a refused thinking field is corrected once, for the same owner", _LRL_GenerateRetries)

; A provider whose key is exchanged for an access token: the request waits.
_LRL_WithExchange(Body) {
	_LRL_Run(_Inner)
	_Inner(Fx) {
		global LLM_API_PROVIDERS, _LLM_TokenExchange_PostFn
		Saved := _LLM_TokenExchange_PostFn
		Fx.Exchanges := []
		LLM_API_PROVIDERS["fx"]["Auth"] := Map("kind", "token_exchange", "token_url", "https://token.invalid/t",
			"body", Map("apikey", "{key}"), "token_field", "access_token", "expires_field", "expires_in",
			"default_expires_seconds", 3600, "refresh_margin_seconds", 300)
		_LLM_TokenExchange_ResetForTest()
		try {
			_LLM_TokenExchange_PostFn := (Request, OnAnswer) => Fx.Exchanges.Push(OnAnswer)
			Body.Call(Fx)
		} finally {
			_LLM_TokenExchange_PostFn := Saved
			_LLM_TokenExchange_ResetForTest()
		}
	}
}

_LRL_WaitsForAccess() {
	_LRL_WithExchange(_Generated)
	_LRL_WithExchange(_Posted)
	_Settle(Fx, Id) {
		global _LLM_Remote_Async
		AssertTrue(_LLM_Remote_Async.Has(Id), "the request keeps its reservation")
		AssertEqual(0, Fx.Https.Length, "nothing is sent without the access token")
		TestTimerTurn()
		AssertEqual(1, Fx.Exchanges.Length, "one exchange")
		Fx.Exchanges[1].Call(Map("status", 200, "body", '{"access_token":"access-1","expires_in":3600}'))
		AssertEqual(1, Fx.Https.Length, "the request goes once the token is there")
		AssertContains(Fx.Https[1].Trace(), "header Authorization: Bearer access-1", "with the token, never the key")
	}
	_Generated(Fx) {
		Id := _LRL_Generate(Fx, _LRL_Entry("fx", "fx-model", "stored-key"), "", 40)
		_Settle(Fx, Id)
		AssertContains(Fx.Https[1].Body, '"max_tokens":40', "the body built before the wait")
		_LRL_Answer(Id, Fx.Https[1], 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "after the wait")
		Again := _LRL_Generate(Fx, _LRL_Entry("fx", "fx-model", "stored-key"))
		AssertEqual(2, Fx.Https.Length, "a fresh token is used at once")
	}
	_Posted(Fx) {
		Resolved := _LLMRemoteResolveEntry(_LRL_Entry("fx", "fx-model", "stored-key"))
		Id := _LRL_PostBody(Fx, Resolved, 5000)
		_Settle(Fx, Id)
		AssertEqual('{"raw":1}', Fx.Https[1].Body, "the caller's body")
		_LRL_Answer(Id, Fx.Https[1], 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "after the wait")
		_LRL_PostBody(Fx, Resolved, 5000)
		AssertEqual(2, Fx.Https.Length, "a fresh token is used at once")
	}
}
Test("Remote launch: a request waits for the access token of its key", _LRL_WaitsForAccess)





; ===================================
; ===================================
; ======= 3/ Prebuilt bodies ========
; ===================================
; ===================================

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





; ==========================================
; ==========================================
; ======= 4/ The managed dispatcher ========
; ==========================================
; ==========================================

_LRL_Reserve(Fx, Id, TimeoutMs := 20000, Current := 0) {
	return _LLMRemote_ReserveRequest(Id, _LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"),
		TimeoutMs, A_TickCount, _LRL_Resolved(), Current)
}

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
; Binds a reservation to a new exchange whose current stage it is.
_LRL_Exchange(Fx, Id, Entry) {
	Owner := _LLMRemote_BackboardBegin((*) => 0, (*) => 0, "")
	Stage := Map("owner", Owner, "child", Entry, "child_id", Id)
	Owner["stage"] := Stage
	Entry["backboard_exchange"] := Owner, Entry["backboard_stage"] := Stage
	return Owner
}
Test("Remote launch: a refused Backboard stage still reports to its exchange", _LRL_ManagedStageFailure)





; ===============================
; ===============================
; ======= 5/ Reservations =======
; ===============================
; ===============================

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
