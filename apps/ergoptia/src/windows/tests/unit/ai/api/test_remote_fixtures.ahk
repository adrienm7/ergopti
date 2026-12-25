; tests/unit/ai/api/test_remote_fixtures.ahk

; ==============================================================================
; MODULE: Remote API Fixtures
; DESCRIPTION:
; The recording transports the remote API tests share: a managed request built
; on the real facade class, a curl child whose artifacts are Map entries, and
; callbacks that record what they heard. Nothing leaves the process.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Managed transport =======
; ====================================
; ====================================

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

_LRL_Reserve(Fx, Id, TimeoutMs := 20000, Current := 0) {  ; host-bound: the budget given to the code under test, nothing here waits for it
	return _LLMRemote_ReserveRequest(Id, _LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"),
		TimeoutMs, A_TickCount, _LRL_Resolved(), Current)
}

; Binds a reservation to a new exchange whose current stage it is.
_LRL_Exchange(Fx, Id, Entry) {
	Owner := _LLMRemote_BackboardBegin((*) => 0, (*) => 0, "")
	Stage := Map("owner", Owner, "child", Entry, "child_id", Id)
	Owner["stage"] := Stage
	Entry["backboard_exchange"] := Owner, Entry["backboard_stage"] := Stage
	return Owner
}





; =============================
; =============================
; ======= 2/ Curl child =======
; =============================
; =============================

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
		Kinds .= (Kinds == "" ? "" : " ") . RegExReplace(Path, "^Z:\\private\\[a-z]+_remote_\w+")
	return Kinds
}

_LRC_Raise(Text) {
	throw Error(Text)
}

; Creates the named artifacts in the temporary folder; returns the entry.
_LRC_Artifacts(Entry, Keys) {
	for Key in Keys {
		Entry[Key] := A_Temp . "\lrc_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . "_" . Key
		FileAppend("private", Entry[Key])
	}
	return Entry
}

_LRC_Left(Entry, Keys) {
	Left := ""
	for Key in Keys {
		if FileExist(Entry[Key]) {
			Left .= Key . " "
			FileDelete(Entry[Key])
		}
	}
	return Left
}





; ================================
; ================================
; ======= 3/ State at load =======
; ================================
; ================================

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
