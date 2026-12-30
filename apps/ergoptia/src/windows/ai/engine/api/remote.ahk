; ai/engine/api/remote.ahk

; ==============================================================================
; MODULE: LLM API — Remote API Backend
; DESCRIPTION:
; Synchronous HTTP client for remote LLM APIs (OpenAI, Anthropic, Google Gemini,
; and any OpenAI-Chat-Completions-compatible endpoint such as Groq, OpenRouter,
; LM Studio, vLLM, llama.cpp's HTTP server, …). Sits next to ollama.ahk and
; exposes the same async surface as ollama.ahk.
;
; FEATURES & RATIONALE:
; 1. Provider catalogue defines per-provider base URL + auth scheme + request
;    formatter + response parser. Adding a new provider = one entry in the
;    catalogue; the prediction engine and tray UI stay unchanged.
; 2. Sync WinHTTP, same as Ollama — keeps the wire protocol single-threaded and
;    the AHK main loop predictable. The engine-level rate-limit floor
;    (``LLM_BACKEND_MIN_REQUEST_INTERVAL_MS["api"] = 500``) is what protects
;    paid providers from token-burn on a per-keystroke debounce.
; 3. No async streaming yet — every call is request/response, which keeps error
;    handling trivial and matches the rest of the AHK LLM pipeline. Streaming
;    can be layered on later without changing the public signature.
;    Backboard (assistant/thread API, key in X-API-Key) and the decisions
;    providers (TypeSafe's Jev, typed questions only) go through the same curl
;    transport; their shapes live in remote_formats.ahk, and a decisions
;    provider is never sent a chat request.
; ==============================================================================

#Requires AutoHotkey v2.0




; =======================================
; =======================================
; ======= 1/ Provider Catalogue =========
; =======================================
; =======================================

; Loaded from _shared/ai/data/api_providers.json at boot (see _LLMRemote_LoadCatalog).
; Each provider ID maps to Label / BaseUrl / DefaultModel / Format — same
; schema as the HS twin. Adding a provider = one entry in api_providers.json
; plus (optionally) a new Format branch in _LLMRemoteBuildPayload /
; _LLMRemoteParseResponse.
global LLM_API_PROVIDERS := Map()
global LLM_LOCAL_API_SERVERS := Map()
; Server id -> validated discovery descriptor of local_servers.json; a server
; without one is never probed (local_server_ports.ahk)
global LLM_LOCAL_SERVER_DISCOVERY := Map()
; Server id -> its address group and fingerprint (LocalServerFingerprintParse).
global LLM_LOCAL_SERVER_IDENTITIES := Map()
; Server id -> where the last port scan found it (LocalServersOwner publishes it)
global LLM_LOCAL_SERVER_SCANS := Map()
global LLM_API_PROVIDER_ORDER := []

; The formats a catalogue provider may declare, each with what it serves:
; "chat" (text in, text out), "images" (a chat that also reads a screenshot).
; "perplexity_agent" chats through Perplexity's Agent API, whose image input
; takes a URL only, so no screenshot. "backboard" chats through Backboard's
; assistant/thread API and
; "decisions" answers typed questions only (TypeSafe's Jev): see
; ai/engine/api/remote_formats.ahk for their shapes.
global LLM_REMOTE_CATALOG_FORMATS := Map(
    "openai",    Map("chat", true,  "images", true),
    "anthropic", Map("chat", true,  "images", true),
    "gemini",    Map("chat", true,  "images", true),
    "perplexity_agent", Map("chat", true, "images", false),
    "backboard", Map("chat", true,  "images", false),
    "decisions", Map("chat", false, "images", false))

; The formats whose answer is read whole by remote_formats.ahk, not as a chat
; completion: their classified text is the JSON body itself.
global LLM_REMOTE_RAW_FORMATS := Map("backboard", true, "decisions", true)

; Backboard assistant id per base URL and key, created by the first request
; with that key and kept for the session. A failed creation stores nothing, so
; the next request tries again.
global _LLM_Remote_BackboardAssistants := Map()

; Test seam, 0 in production: the transport of the Backboard and decisions
; requests, with LLM_RemotePostBody_Async's signature.
global _LLM_Remote_PostBodyFn := 0

; The shared decisions probe of the Test-API action (api_providers.json
; decisions_test): Map("state", "questions"). Empty until the catalogue
; validates it; the action then refuses a decisions entry loudly.
global LLM_REMOTE_DECISIONS_TEST := Map()

; Shared Test-API probe (system/user prompt, temperature, token budget) from
; api_providers.json test_request — the exact request both drivers send
; verbatim for the Test-active-entry action. Empty until _LLMRemote_LoadCatalog
; validates the section; the menu refuses loudly while it is empty instead of
; inventing probe values (single-source contract, see test-llm-test-request).
global LLM_REMOTE_TEST_REQUEST := Map()

global LLM_REMOTE_TIMEOUT_MS := 0   ; sentinel — sourced at boot by LLMApiLoadTimings ([llm] request_timeout_ms)




; ============================================
; ============================================
; ======= 2/ Public API =====================
; ============================================
; ============================================



; =========================
; ===== Async surface =====
; =========================

; Registry of in-flight async remote requests (parallel to _LLM_Ollama_Async).
global _LLM_Remote_Async := Map()
; Continuous cancellation handles for the two-stage Backboard exchange.
global _LLM_Remote_BackboardExchanges := Map()
global _LLM_Remote_AsyncCounter := 0
; Single source for the owned-probe kind: the Test-selected-API action tags its
; reservation with this, and the engine cancel paths spare it. Without the tag
; every keystroke during the probe (ResetPredictions, per-keystroke
; CancelInflight) silently kills it — the poller sees a missing reservation
; and fires neither callback, so the click ends with no log and no popup.
global LLM_REMOTE_KIND_API_TEST := "api_test"
global LLM_REMOTE_POLL_MS := 0   ; sentinel — sourced at boot by LLMApiLoadTimings ([llm] poll_interval_ms)
global LLM_REMOTE_MAX_INFLIGHT := 16
; WinHttpRequest does the DNS resolve + TCP connect SYNCHRONOUSLY on the message-loop
; thread (its "async" mode only makes the RESPONSE wait async), so a stalled remote host
; freezes typing for the whole connect. This caps the resolve+connect phase so the worst-
; case freeze is bounded; the COMPLETE fix is to move the POST onto a curl child process
; (mirror _LLM_Ollama_DispatchAsync) - see remote-generate-connect-blocks (needs a live
; remote-API key to validate end-to-end).
global LLM_REMOTE_CONNECT_TIMEOUT_MS := 5000

/**
 * Non-blocking remote LLM generation. Mirrors hs.http.asyncPost on
 * the HS side: fire-and-forget dispatch, callbacks fire when ready. See
 * LLM_OllamaGenerate_Async for the polling model — both share the same
 * WinHTTP-async + SetTimer-poll pattern.
 *
 * @param {Map|Object} Entry        - Active API entry record.
 * @param {string}     SystemPrompt - Resolved system prompt.
 * @param {string}     UserText     - User context.
 * @param {number}     Temperature  - Sampling temperature.
 * @param {function}   on_success   - Called with the generated text.
 * @param {function}   on_fail      - Called on HTTP / parse failure.
 * @param {string}     Kind         - Reservation kind; LLM_REMOTE_KIND_API_TEST
 *   exempts the request from the engine's keystroke cancels.
 * @param {number}     TimeoutMs    - Override for this request only (0 keeps
 *   the shared prediction timeout). The API test passes its own longer
 *   budget: cold models need more than 30 s.
 * @param {Func|Integer} CurrentFn - Original requester admission, or 0 for a standalone request.
 * @returns {Integer}  Request id, usable with LLM_RemoteCancelAsync.
 */
LLM_RemoteGenerate_Async(Entry, SystemPrompt, FullText, Temperature, on_success, on_fail, TailText := "", max_tokens := "", Kind := "", TimeoutMs := 0, CurrentFn := 0) {
    global _LLM_Remote_Async, _LLM_Remote_AsyncCounter, LLM_REMOTE_TIMEOUT_MS
    if !_LLMRemote_RequesterCurrent(CurrentFn)
        return 0

    _LLM_Remote_AsyncCounter += 1
    req_id := _LLM_Remote_AsyncCounter
    timeout_ms := (TimeoutMs > 0) ? TimeoutMs
        : ((LLM_REMOTE_TIMEOUT_MS > 0) ? LLM_REMOTE_TIMEOUT_MS : 30000)
    ; A provider refusing a thinking field gets the request once more without
    ; it: the state is filled once the payload is built
    OriginalSuccess := on_success
    Retry := Map("retried", false, "added", [], "body", "")
    on_fail := _LLMRemoteThinkingRetryFail.Bind(Retry, on_fail)
    reservation := _LLMRemote_ReserveRequest(req_id, on_success, on_fail,
        timeout_ms, A_TickCount, 0, CurrentFn)
    on_success := reservation["on_success"], on_fail := reservation["on_fail"]
    reservation["kind"] := Kind

    resolved := _LLMRemoteResolveEntry(Entry)
    if (resolved == "") {
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return req_id
    }
    reservation["format"] := resolved["Format"]
    reservation["model_id_at_dispatch"] := resolved["Model"]
    if !LLM_RemoteFormatServes(resolved["Format"], "chat") {
        try LoggerWarn("LLM.remote",
            "Remote generation refused: '{1}' answers typed questions only, it is not a chat model.",
            resolved["Provider"])
        _LLMRemote_FailReserved(req_id, reservation, on_fail, "not_chat")
        return req_id
    }

    req := _LLMRemote_BuildRequestContext(SystemPrompt, FullText, TailText)
    if (resolved["Format"] == "backboard") {
        ; Backboard's own two-step exchange owns its requests from here
        _LLMRemote_DeleteOwned(req_id, reservation)
        return LLM_RemoteBackboardChat_Async(resolved, req["system"], req["user"],
            on_success, on_fail, Kind, timeout_ms, CurrentFn)
    }
    Url     := _LLMRemoteBuildUrl(resolved["BaseUrl"], resolved["Format"], resolved["Token"], resolved["Model"])
    Payload := _LLMRemoteApplyThinkingOff(resolved,
        _LLMRemoteBuildPayload(resolved["Format"], resolved["Model"], req["system"], req["user"], Temperature, max_tokens,
            resolved.Has("Extras") ? resolved["Extras"] : Map(),
            resolved.Has("RequestFields") ? resolved["RequestFields"] : Map()), &Added)
    Retry["resolved"] := resolved, Retry["added"] := Added, Retry["body"] := Payload
    Retry["send"] := (Body, Fail) => _LLMRemoteRetryOf(req_id, LLM_RemotePostBody_Async(resolved, Url, Body,
        OriginalSuccess, Fail, timeout_ms, Kind, 0, CurrentFn))

    ; A key exchanged for an access token waits for it, reservation held: the
    ; first request never reaches the provider without one
    if resolved.Has("StoredKey") && _LLMRemote_NeedsAccess(resolved) {
        _LLMRemote_WaitForAccess(req_id, reservation, resolved, on_fail,
            _LLMRemote_DispatchCurl.Bind(req_id, resolved, Url, Payload, on_success, on_fail, timeout_ms, 0, reservation))
        return req_id
    }

    ; The managed worker (WinHTTP in its own process) is the only production
    ; transport: the WinHTTP COM object would put DNS/connect/Send back on the
    ; cooperative AHK thread.
    if (_LLMRemote_DispatchCurl(req_id, resolved, Url, Payload, on_success,
            on_fail, timeout_ms, 0, reservation))
        return req_id
    try LoggerError("LLM.remote",
        "Remote generation refused because the managed non-blocking transport is unavailable.")
    _LLMRemote_FailReserved(req_id, reservation, on_fail)
    return req_id
}

/**
 * Non-blocking POST of a request body the caller wrote whole (the screen
 * reading's image request), through the same curl transport, reservation and
 * response classifier as LLM_RemoteGenerate_Async. The credential still
 * travels in the curl config file only.
 *
 * @param {Map}      Resolved   - _LLMRemoteResolveEntry's record.
 * @param {string}   Url        - Endpoint, from _LLMRemoteBuildUrl.
 * @param {string}   Payload    - JSON body in the provider's dialect.
 * @param {function} on_success - Called with the completion text and usage.
 * @param {function} on_fail    - Called with _LLMRemote_FailInfo's Map.
 * @param {number}   TimeoutMs  - Override for this request (0 keeps the shared one).
 * @param {string}   Kind       - Reservation kind, as LLM_RemoteGenerate_Async's.
 * @param {Map|Integer} ExchangeStage - Internal Backboard stage, or 0 for other callers.
 * @param {Func|Integer} CurrentFn - Original requester admission, or 0 for a standalone request.
 * @returns {Integer} Request id, usable with LLM_RemoteCancelAsync.
 */
LLM_RemotePostBody_Async(Resolved, Url, Payload, on_success, on_fail, TimeoutMs := 0, Kind := "", ExchangeStage := 0, CurrentFn := 0, TransportPort := 0) {
    global _LLM_Remote_AsyncCounter, LLM_REMOTE_TIMEOUT_MS
    if !(Resolved is Map)
        throw TypeError("LLM_RemotePostBody_Async needs a resolved entry.")
    if !_LLMRemote_RequesterCurrent(CurrentFn)
        return 0
    ExchangeOwner := ExchangeStage is Map ? ExchangeStage.Get("owner", 0) : 0
    _LLM_Remote_AsyncCounter += 1
    req_id := _LLM_Remote_AsyncCounter
    timeout_ms := (TimeoutMs > 0) ? TimeoutMs
        : ((LLM_REMOTE_TIMEOUT_MS > 0) ? LLM_REMOTE_TIMEOUT_MS : 30000)
    reservation := _LLMRemote_ReserveRequest(req_id, on_success, on_fail,
        timeout_ms, A_TickCount, Resolved, CurrentFn)
    on_success := reservation["on_success"], on_fail := reservation["on_fail"]
    reservation["kind"] := Kind
    if ExchangeStage is Map && !_LLMRemote_BackboardBindChild(ExchangeOwner, ExchangeStage,
            req_id, reservation, on_success, on_fail) {
        reservation["cancelled"] := true
        _LLMRemote_DeleteOwned(req_id, reservation)
        return req_id
    }
    ; Re-read the access slot even when it is already usable: NeedsAccess also
    ; replaces a stale token retained by a thinking retry or screen-reading body.
    if Resolved.Has("StoredKey") && _LLMRemote_NeedsAccess(Resolved) {
        _LLMRemote_WaitForAccess(req_id, reservation, Resolved, on_fail,
            _LLMRemote_DispatchCurl.Bind(req_id, Resolved, Url, Payload, on_success, on_fail,
                timeout_ms, TransportPort, reservation))
        return req_id
    }
    if (_LLMRemote_DispatchCurl(req_id, Resolved, Url, Payload, on_success,
            on_fail, timeout_ms, TransportPort, reservation))
        return req_id
    try LoggerError("LLM.remote",
        "Remote request refused because the managed non-blocking transport is unavailable.")
    _LLMRemote_FailReserved(req_id, reservation, on_fail)
    return req_id
}



; ===================================
; ===== Backboard and decisions =====
; ===================================

/**
 * Tells whether a catalogue format serves a capability.
 * @param {String} Fmt A provider's format.
 * @param {String} Capability "chat" or "images".
 * @returns {Boolean} False for an unknown format.
 */
LLM_RemoteFormatServes(Fmt, Capability) {
    global LLM_REMOTE_CATALOG_FORMATS
    if !(Fmt is String) || !LLM_REMOTE_CATALOG_FORMATS.Has(Fmt)
        return false
    return LLM_REMOTE_CATALOG_FORMATS[Fmt].Get(Capability, false) ? true : false
}

/**
 * The format of a catalogue provider.
 * @param {String} ProviderId The provider.
 * @returns {String} Its format, "" for an unknown provider.
 */
LLM_RemoteProviderFormat(ProviderId) {
    global LLM_API_PROVIDERS
    if !(ProviderId is String) || !LLM_API_PROVIDERS.Has(ProviderId)
        return ""
    return LLM_API_PROVIDERS[ProviderId]["Format"]
}

/**
 * Tells whether the save-time reachability ping knows a provider's format:
 * the chat APIs list their models, Backboard and the decisions endpoints have
 * no such verified route, and only the Test action probes them.
 * @param {String} ProviderId The provider.
 * @returns {Boolean}
 */
LLM_RemoteHasReadyPing(ProviderId) {
    Fmt := LLM_RemoteProviderFormat(ProviderId)
    return Fmt == "openai" || Fmt == "anthropic" || Fmt == "gemini" || Fmt == LLM_AGENT_FORMAT
}

/**
 * Names the top-level keys of a decoded answer, never its values: what a log
 * may say about an answer whose shape was not the expected one.
 * @param {Any} Response The decoded answer.
 * @returns {String} The keys, comma-separated, or the answer's type.
 */
LLM_RemoteTopLevelKeys(Response) {
    if !(Response is Map)
        return "(" . Type(Response) . ")"
    Keys := ""
    for Key in Response
        Keys .= (Keys == "" ? "" : ", ") . Key
    return (Keys == "") ? "(none)" : Keys
}

#Include remote_backboard_exchange.ahk
#Include token_exchange.ahk

/**
 * Sends one Backboard message and hands its decoded answer on. The first
 * request with a key creates the driver's assistant; its id is kept for the
 * session, and a failed creation fails this request, the next one trying again.
 * Backboard's message API takes no temperature and no token budget.
 * @param {Map}      Resolved   - _LLMRemoteResolveEntry's record of a backboard provider.
 * @param {Map}      Spec       - Map("model", "system", "text"[, "questions"]).
 * @param {Func}     on_success - Called with the decoded answer Map and the usage.
 * @param {Func}     on_fail    - Called with _LLMRemote_FailInfo's Map.
 * @param {String}   Kind       - Reservation kind of every request of the exchange.
 * @param {Integer}  TimeoutMs  - Override per request (0 keeps the shared one).
 * @param {Func|Integer} CurrentFn - Original requester admission, or 0 for a standalone exchange.
 * @returns {Integer} Stable exchange id usable with LLM_RemoteCancelAsync, or 0.
 */
LLM_RemoteBackboard_Async(Resolved, Spec, on_success, on_fail, Kind := "", TimeoutMs := 0, CurrentFn := 0) {
    global _LLM_Remote_BackboardAssistants
    if !(Resolved is Map) || Resolved["Format"] != "backboard"
        throw ValueError("LLM_RemoteBackboard_Async needs a resolved backboard entry.")
    if !(LLM_RemoteFormats_BackboardSplitModel(Spec["model"]) is Map) {
        try LoggerWarn("LLM.remote",
            "Backboard request refused: the model '{1}' names no provider (expected <llm_provider>/<model_name>).",
            Spec["model"])
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("invalid_model"))
        return 0
    }
    Exchange := _LLMRemote_BackboardBegin(on_success, on_fail, Kind, CurrentFn)
    try {
        on_success := _LLMRemote_BackboardSucceeded.Bind(Exchange)
        on_fail := _LLMRemote_BackboardFailed.Bind(Exchange)
        Key := _LLMRemote_BackboardKey(Resolved)
        if _LLM_Remote_BackboardAssistants.Has(Key)
            return _LLMRemote_BackboardMessage(Exchange, Resolved, _LLM_Remote_BackboardAssistants[Key], Spec,
                on_success, on_fail, Kind, TimeoutMs)
        Request := LLM_RemoteFormats_BackboardAssistantRequest(RTrim(Resolved["BaseUrl"], "/"))
        try LoggerInfo("LLM.remote", "Backboard: creating the driver's assistant for this key.")
        return _LLMRemote_BackboardPost(Exchange, Resolved, Request["url"], LLM_RemoteFormats_Encode(Request["body"]),
            _LLMRemote_OnBackboardAssistant.Bind(Exchange, Resolved, Key, Spec, on_success, on_fail, Kind, TimeoutMs),
            _LLMRemote_OnBackboardAssistantFail.Bind(on_fail), TimeoutMs, Kind)
    } catch as Err {
        _LLMRemote_BackboardRetire(Exchange, true)
        throw Err
    }
}

/**
 * Sends one chat message through Backboard: the entry's model answers the
 * system prompt and the text, and on_success gets the answer's text.
 * @param {Map}     Resolved   - _LLMRemoteResolveEntry's record of a backboard provider.
 * @param {String}  System     - The system prompt.
 * @param {String}  Text       - The user turn.
 * @param {Func}    on_success - Called with the answer text and the usage.
 * @param {Func}    on_fail    - Called with _LLMRemote_FailInfo's Map.
 * @param {String}  Kind       - Reservation kind.
 * @param {Integer} TimeoutMs  - Override per request (0 keeps the shared one).
 * @param {Func|Integer} CurrentFn - Original requester admission, or 0 for a standalone exchange.
 * @returns {Integer} Stable exchange id usable with LLM_RemoteCancelAsync, or 0.
 */
LLM_RemoteBackboardChat_Async(Resolved, System, Text, on_success, on_fail, Kind := "", TimeoutMs := 0, CurrentFn := 0) {
    return LLM_RemoteBackboard_Async(Resolved,
        Map("model", Resolved["Model"], "system", System, "text", Text),
        _LLMRemote_OnBackboardChat.Bind(on_success, on_fail), on_fail, Kind, TimeoutMs, CurrentFn)
}

/**
 * Asks a decisions provider typed questions about a state. The provider's
 * base_url is the full endpoint and the key travels as a Bearer header.
 * @param {Map}        Resolved   - _LLMRemoteResolveEntry's record of a decisions provider.
 * @param {String|Map} State      - What the questions are about.
 * @param {Map}        Questions  - question_id -> Map("type", "instructions"[, "criteria"]).
 * @param {Func}       on_success - Called with the decoded answers and the usage.
 * @param {Func}       on_fail    - Called with _LLMRemote_FailInfo's Map.
 * @param {String}     Kind       - Reservation kind.
 * @param {Integer}    TimeoutMs  - Override (0 keeps the shared one).
 * @param {Func|Integer} CurrentFn - Original requester admission, or 0 for a standalone request.
 * @returns {Integer} Request id.
 */
LLM_RemoteDecisions_Async(Resolved, State, Questions, on_success, on_fail, Kind := "", TimeoutMs := 0, CurrentFn := 0) {
    if !(Resolved is Map) || Resolved["Format"] != "decisions"
        throw ValueError("LLM_RemoteDecisions_Async needs a resolved decisions entry.")
    Body := LLM_RemoteFormats_Encode(LLM_RemoteFormats_DecisionsBody(Resolved["Model"], State, Questions))
    Url := _LLMRemoteBuildUrl(Resolved["BaseUrl"], Resolved["Format"], Resolved["Token"], Resolved["Model"])
    return _LLMRemote_PostBody(Resolved, Url, Body,
        _LLMRemote_OnJsonObject.Bind(_LLMRemote_OnDecisions.Bind(on_success, on_fail), on_fail),
        on_fail, TimeoutMs, Kind, CurrentFn)
}

; The original requester reaches the genuine managed reservation. The legacy
; observation port keeps its seven-argument ABI and guarded callback delivery.
_LLMRemote_PostBody(Resolved, Url, Payload, on_success, on_fail, TimeoutMs, Kind, CurrentFn := 0) {
    global _LLM_Remote_PostBodyFn
    if !_LLMRemote_RequesterCurrent(CurrentFn)
        return 0
    if HasMethod(_LLM_Remote_PostBodyFn, "Call") {
        if HasMethod(CurrentFn, "Call") {
            on_success := _LLMRemote_InvokeRequesterCurrent.Bind(CurrentFn, on_success, "on_success")
            on_fail := _LLMRemote_InvokeRequesterCurrent.Bind(CurrentFn, on_fail, "on_fail")
        }
        return _LLM_Remote_PostBodyFn.Call(Resolved, Url, Payload, on_success, on_fail, TimeoutMs, Kind)
    }
    return LLM_RemotePostBody_Async(Resolved, Url, Payload, on_success, on_fail,
        TimeoutMs, Kind, 0, CurrentFn)
}

; The assistant cache key: one assistant per address and key.
_LLMRemote_BackboardKey(Resolved) {
    return RTrim(Resolved["BaseUrl"], "/") . "`n" . Resolved["Token"]
}

; Sends the message of a Backboard exchange once the assistant is known.
_LLMRemote_BackboardMessage(Exchange, Resolved, AssistantId, Spec, on_success, on_fail, Kind, TimeoutMs) {
    MessageSpec := Map("assistant_id", AssistantId, "model", Spec["model"],
        "system", Spec["system"], "text", Spec["text"])
    if Spec.Has("questions")
        MessageSpec["questions"] := Spec["questions"]
    Request := LLM_RemoteFormats_BackboardMessageRequest(RTrim(Resolved["BaseUrl"], "/"), MessageSpec)
    return _LLMRemote_BackboardPost(Exchange, Resolved, Request["url"], LLM_RemoteFormats_Encode(Request["body"]),
        _LLMRemote_OnJsonObject.Bind(on_success, on_fail), on_fail, TimeoutMs, Kind)
}

; The assistant was created: keep its id, then send the message.
_LLMRemote_OnBackboardAssistant(Exchange, Resolved, Key, Spec, on_success, on_fail, Kind, TimeoutMs, Body, Usage := "") {
    global _LLM_Remote_BackboardAssistants
    Response := _LLMRemote_DecodeObject(Body)
    Id := LLM_RemoteFormats_BackboardAssistantId(Response)
    if (Id == "") {
        try LoggerWarn("LLM.remote",
            "Backboard assistant creation failed: the answer carries no assistant_id (keys: {1}); the next request tries again.",
            LLM_RemoteTopLevelKeys(Response))
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("backboard_assistant"))
        return
    }
    PreviousCritical := Critical("On")
    try {
        if !_LLMRemote_BackboardCurrent(Exchange)
            return
        _LLM_Remote_BackboardAssistants[Key] := Id
    } finally Critical(PreviousCritical)
    try LoggerInfo("LLM.remote", "Backboard assistant created, kept for this session.")
    _LLMRemote_BackboardMessage(Exchange, Resolved, Id, Spec, on_success, on_fail, Kind, TimeoutMs)
}

; The assistant creation failed: nothing is cached, the request fails.
_LLMRemote_OnBackboardAssistantFail(on_fail, Info := "") {
    Reason := (Info is Map) ? Info.Get("reason", "unknown") : "unknown"
    try LoggerWarn("LLM.remote", "Backboard assistant creation failed ({1}); the next request tries again.", Reason)
    _LLM_InvokeCallback(on_fail, "on_fail", (Info is Map) ? Info : _LLMRemote_FailInfo("backboard_assistant"))
}

; A Backboard chat answer: its text, or a failure when it carries none.
_LLMRemote_OnBackboardChat(on_success, on_fail, Response, Usage := "") {
    if !LLM_RemoteFormats_BackboardText(Response, &Text) || Text == "" {
        Status := Response.Get("status", "")
        try LoggerWarn("LLM.remote", "Backboard answer carried no text (status: {1}).",
            (Status is String) ? Status : "none")
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("canonical_empty"))
        return
    }
    _LLM_InvokeCallback(on_success, "on_success", Text, Usage)
}

; A decisions answer: its answers, or a failure naming the keys it holds.
_LLMRemote_OnDecisions(on_success, on_fail, Response, Usage := "") {
    Answers := LLM_RemoteFormats_DecisionsAnswers(Response)
    if !IsObject(Answers) {
        try LoggerWarn("LLM.remote", "Decisions answer carried no answers (keys: {1}).",
            LLM_RemoteTopLevelKeys(Response))
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("unsupported_shape"))
        return
    }
    _LLM_InvokeCallback(on_success, "on_success", Answers, Usage)
}

; Decodes the JSON object a raw-format request answered, then hands it on.
_LLMRemote_OnJsonObject(on_success, on_fail, Body, Usage := "") {
    Response := _LLMRemote_DecodeObject(Body)
    if !(Response is Map) {
        try LoggerWarn("LLM.remote", "Remote answer is not a JSON object ({1} character(s)).",
            (Body is String) ? StrLen(Body) : 0)
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("unsupported_json_root"))
        return
    }
    _LLM_InvokeCallback(on_success, "on_success", Response, Usage)
}

; @returns {Map|String} The decoded JSON object, "" when Body is not one.
_LLMRemote_DecodeObject(Body) {
    if !(Body is String) || Body == ""
        return ""
    try Decoded := JsonParse(Body)
    catch
        return ""
    return (Decoded is Map) ? Decoded : ""
}

_LLMRemote_ReserveRequest(req_id, on_success, on_fail, timeout_ms, start_tick,
        Resolved := 0, CurrentFn := 0) {
    global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT
    if !HasMethod(CurrentFn, "Call") && !(CurrentFn is Integer && CurrentFn == 0)
        throw TypeError("Remote requester admission must be callable or 0.")
    if HasMethod(CurrentFn, "Call") {
        on_success := _LLMRemote_InvokeRequesterCurrent.Bind(CurrentFn, on_success, "on_success")
        on_fail := _LLMRemote_InvokeRequesterCurrent.Bind(CurrentFn, on_fail, "on_fail")
    }
    ResolvedFormat := Resolved is Map ? Resolved["Format"] : ""
    ResolvedModel := Resolved is Map ? Resolved["Model"] : ""
    reservation := Map(
        "transport", "pending",
        "format", ResolvedFormat,
        "model_id_at_dispatch", ResolvedModel,
        "on_success", on_success, "on_fail", on_fail,
        "cancelled", false, "start_tick", start_tick, "timeout_ms", timeout_ms,
        "requester_current", CurrentFn)
    ; Publish before trim or transport work so a reentrant CancelAll always sees
    ; this invocation. Critical closes the only gap between the capacity snapshot
    ; and ownership publication; trim callbacks run after the owner is visible.
    PreviousCritical := Critical("On")
    try {
        needs_trim := _LLM_Remote_Async.Count >= LLM_REMOTE_MAX_INFLIGHT
        _LLM_Remote_Async[req_id] := reservation
    } finally Critical(PreviousCritical)
    if needs_trim
        _LLMRemote_TrimAsyncRegistry()
    return reservation
}

_LLMRemote_RequestOwns(req_id, reservation) {
    global _LLM_Remote_Async
    return _LLM_Remote_Async.Has(req_id)
        && ObjPtr(_LLM_Remote_Async[req_id]) == ObjPtr(reservation)
}

_LLMRemote_DeleteOwned(req_id, reservation, DeliveryPending := false) {
    global _LLM_Remote_Async, _LLM_Remote_RetryOf
    Deleted := false
    PreviousCritical := Critical("On")
    try {
        if (_LLM_Remote_Async.Has(req_id)
                and ObjPtr(_LLM_Remote_Async[req_id]) == ObjPtr(reservation)) {
            _LLM_Remote_Async.Delete(req_id)
            Originals := []
            for Original, Child in _LLM_Remote_RetryOf
                if Child == req_id
                    Originals.Push(Original)
            for Original in Originals
                _LLM_Remote_RetryOf.Delete(Original)
            Deleted := true
        }
    } finally Critical(PreviousCritical)
    if Deleted
        _LLMRemote_StopAccessDeadline(reservation)
    if Deleted && (!DeliveryPending || reservation["cancelled"])
        _LLMRemote_BackboardChildRetired(req_id, reservation)
    return Deleted
}

; Builds the failure payload every remote on_fail receives: a machine reason,
; the HTTP status (0 when no response arrived) and the provider's own error
; text ("" when none). Callers accept it as an optional trailing argument,
; so zero-arg closures keep working where the info is not threaded yet.
_LLMRemote_FailInfo(Reason, Status := 0, Message := "", NetworkReport := 0) {
    Info := Map("reason", Reason, "status", Status, "message", Message)
    if NetworkReport is Map
        Info["network_report"] := NetworkReport
    return Info
}

; Keeps with a reservation the credential its request carries, the only place the
; answer's classifier can read it from: the provider may repeat it in a refusal.
_LLMRemote_KeepSentSecret(Reservation, Resolved) {
    Reservation["sent_secrets"] := [Resolved["Token"]]
}

_LLMRemote_FailReserved(req_id, reservation, on_fail, Reason := "dispatch") {
    if reservation.Has("proxy_deadline")
        SetTimer(reservation["proxy_deadline"], 0)
    if !_LLMRemote_DeleteOwned(req_id, reservation, true)
        return false
    if !reservation["cancelled"]
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo(Reason))
    return true
}

_LLMRemote_CancelCurlReservation(req_id, reservation, Port := 0) {
    _LLM_CurlReleaseEntryProcess(reservation, true, Port)
    _LLMRemote_CurlCleanup(reservation)
    _LLMRemote_DeleteOwned(req_id, reservation)
}

_LLMRemote_QueueCurlReservationCancel(req_id, reservation, Port := 0) {
    if reservation.Get("cancel_cleanup_queued", false)
        return
    reservation["cancel_cleanup_queued"] := true
    LLM_DeferCancelKills([Map("cancel",
        _LLMRemote_CancelCurlReservation.Bind(req_id, reservation, Port))])
}

_LLMRemote_DispatchWinHttp(req_id, resolved, Url, Payload, on_success, on_fail,
        timeout_ms, Port := 0, Reservation := 0) {
    global LLM_REMOTE_CONNECT_TIMEOUT_MS, LLM_REMOTE_TIMEOUT_MS
    CreateHttpFn := _LLM_CurlArtifactPortFn(Port, "create_http",
        (*) => ComObject("WinHttp.WinHttpRequest.5.1"))
    PollFn := _LLM_CurlArtifactPortFn(Port, "poll", _LLMRemote_PollRequest)
    TickFn := _LLM_CurlArtifactPortFn(Port, "tick", _LLM_CurlArtifactTick)
    reservation := Reservation is Map ? Reservation
        : _LLMRemote_ReserveRequest(req_id, on_success, on_fail,
            timeout_ms, TickFn.Call(), resolved)
    if !_LLMRemote_RequestOwns(req_id, reservation)
        return false
    if reservation["cancelled"] {
        _LLMRemote_DeleteOwned(req_id, reservation)
        return true
    }
    _LLMRemote_KeepSentSecret(reservation, resolved)
    try {
        http := CreateHttpFn.Call()
        reservation["transport"] := "winhttp"
        reservation["http"] := http
        if reservation["cancelled"] or !_LLMRemote_RequestOwns(req_id, reservation) {
            _LLMRemote_DeleteOwned(req_id, reservation)
            return true
        }
        Route := _SystemProxy_OverrideRoute(Url)
        if Route is Map {
            if !Route["ok"]
                return _LLMRemote_FailReserved(req_id, reservation, on_fail, "proxy_resolution")
            ; WinHttpRequest SetProxy: 1 is direct, 2 names a server without its scheme.
            if Route["proxy"] == ""
                http.SetProxy(1)
            else
                http.SetProxy(2, RegExReplace(Route["proxy"], "i)^https?://"))
        }
        http.Open("POST", Url, true)
        http.SetTimeouts(LLM_REMOTE_CONNECT_TIMEOUT_MS, LLM_REMOTE_CONNECT_TIMEOUT_MS,
            LLM_REMOTE_TIMEOUT_MS, LLM_REMOTE_TIMEOUT_MS)
        http.SetRequestHeader("Content-Type", "application/json")
        _LLMRemoteSetAuthHeaders(http, resolved["Format"], resolved["Token"])
        if reservation["cancelled"] or !_LLMRemote_RequestOwns(req_id, reservation) {
            _LLMRemote_DeleteOwned(req_id, reservation)
            return true
        }
        http.Send(Payload)
    } catch as err {
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return true
    }
    if !_LLMRemote_RequestOwns(req_id, reservation) or reservation["cancelled"] {
        _LLMRemote_DeleteOwned(req_id, reservation)
        return true
    }
    PollFn.Call(req_id)
    return true
}

; True iff curl.exe is present and can stop an unknown-length response while it
; is still being received.
_LLMRemote_CurlAvailable() {
    CurlExe := A_WinDir . "\System32\curl.exe"
    return FileExist(CurlExe) != ""
        && _HTTP_CurlRuntimeLimitSupported(CurlExe)
}

/**
 * Validates and normalizes one remote provider base URL, as the shared
 * _shared/ai/engine/api/base_url.lua does on macOS and Linux: userinfo, a query
 * or fragment, whitespace, a control character or a backslash could smuggle a
 * credential or change every endpoint appended to it, and a bracketed IPv6
 * host keeps its port apart. The reason never quotes the URL.
 * @param {Any} Raw - Candidate base URL.
 * @returns {Map} "url" (scheme in lower case, no trailing slash; "" when
 *   refused) and "reason" ("ok" or the privacy-safe refusal).
 */
LLM_RemoteBaseUrlNormalize(Raw) {
    Refuse(Reason) => Map("url", "", "reason", Reason)
    if !(Raw is String) || Raw == ""
        return Refuse("base URL is empty")
    if RegExMatch(Raw, "[\x00-\x20\x7F\\]")
        return Refuse("base URL contains whitespace, a control character or a backslash")
    if !RegExMatch(Raw, "^([A-Za-z][A-Za-z0-9+.\-]*)://([^/?#]+)(.*)$", &Parts)
        return Refuse("base URL must include a scheme and host")
    Scheme := StrLower(Parts[1]), Authority := Parts[2], Suffix := Parts[3]
    if (Scheme != "http" && Scheme != "https")
        return Refuse("base URL scheme must be http or https")
    if InStr(Authority, "@")
        return Refuse("base URL must not contain userinfo")
    if RegExMatch(Suffix, "[?#]")
        return Refuse("base URL must not contain a query or fragment")
    Port := ""
    if RegExMatch(Authority, "^(\[[0-9A-Fa-f:.]+\]):([0-9]+)$", &HostPort)
            || RegExMatch(Authority, "^([^:]+):([0-9]+)$", &HostPort)
        Host := HostPort[1], Port := HostPort[2]
    else
        Host := Authority
    if !RegExMatch(Host, "^[A-Za-z0-9._\-]+$") && !RegExMatch(Host, "^\[[0-9A-Fa-f:.]+\]$")
        return Refuse("base URL host is invalid")
    ; Leading zeros are read as Lua's tonumber reads them; more significant
    ; digits than 65535 has are out of range before any integer conversion.
    Digits := LTrim(Port, "0")
    if (Port != "" && (Digits == "" || StrLen(Digits) > 5 || Integer(Digits) > 65535))
        return Refuse("base URL port is outside 1..65535")
    return Map("url", RegExReplace(Scheme . "://" . Authority . Suffix, "/+$"), "reason", "ok")
}

; Quotes a value for a curl config file. curl unescapes `\\` and `\"` inside a
; quoted value, so both have to be escaped here — an unescaped backslash or quote
; in a provider token would truncate the header and ship a malformed credential.
_LLMRemote_ConfigScalarIsSafe(Value) {
    return Value is String
        && !RegExMatch(Value, "[\x00-\x1F\x7F-\x9F]")
}

_LLMRemote_CurlConfQuote(Value) {
    Escaped := StrReplace(Value, '\', '\\')
    Escaped := StrReplace(Escaped, '"', '\"')
    return '"' . Escaped . '"'
}

; Builds the curl config-file text carrying the request URL and every auth header,
; mirroring _LLMRemoteSetAuthHeaders for the child-process transport.
;
; The credential must never travel on the command line: Win32_Process.CommandLine
; is readable by any same-user process with no elevation, and process-creation
; telemetry (Sysmon event 1, EDR, several AV products) copies argv verbatim into
; logs the driver does not control. A file in the per-PID temp directory is the
; same boundary the request payload already accepted, and it is deleted on every
; completion path.
_LLMRemote_BuildCurlConfig(Format, Token, Url) {
    global LLM_BACKBOARD_KEY_HEADER, LLM_DECISIONS_KEY_HEADER
    if !_LLMRemote_ConfigScalarIsSafe(Format)
            || !_LLMRemote_ConfigScalarIsSafe(Token)
            || !_LLMRemote_ConfigScalarIsSafe(Url)
        return ""
    ; Gemini carries the key inside the URL, which is why the URL travels through
    ; this file too rather than being spliced into the command line.
    cfg := "url = " . _LLMRemote_CurlConfQuote(Url) . "`n"
    cfg .= "header = " . _LLMRemote_CurlConfQuote("Content-Type: application/json") . "`n"
    if (Format == "anthropic") {
        if (Token != "")
            cfg .= "header = " . _LLMRemote_CurlConfQuote("x-api-key: " . Token) . "`n"
        cfg .= "header = " . _LLMRemote_CurlConfQuote("anthropic-version: 2023-06-01") . "`n"
        return cfg
    }
    if (Format == "gemini")
        return cfg
    if (Format == "backboard") {
        if (Token != "")
            cfg .= "header = " . _LLMRemote_CurlConfQuote(LLM_BACKBOARD_KEY_HEADER . ": " . Token) . "`n"
        return cfg
    }
    if (Format == "decisions") {
        if (Token != "")
            cfg .= "header = " . _LLMRemote_CurlConfQuote(LLM_DECISIONS_KEY_HEADER . ": "
                . LLM_RemoteFormats_DecisionsKeyValue(Token)) . "`n"
        return cfg
    }
    if (Token != "")
        cfg .= "header = " . _LLMRemote_CurlConfQuote("Authorization: Bearer " . Token) . "`n"
    return cfg
}

; Removes the per-request temp files (the payload carries the user's typed PII and
; the config file carries the provider token, so neither must linger). A locked
; artifact transfers to the shared retry owner instead of becoming an orphan.
_LLMRemote_CurlCleanup(entry) {
    Paths := [entry["tmp_payload"], entry["tmp_stdout"]]
    if entry.Has("tmp_status")
        Paths.Push(entry["tmp_status"])
    if entry.Has("tmp_exit")
        Paths.Push(entry["tmp_exit"])
    ; The token lives in tmp_config; it has to be reaped on the cancelled, deadline,
    ; trim and completion paths alike, which all funnel through here.
    if entry.Has("tmp_config")
        Paths.Push(entry["tmp_config"])
    return LLM_CurlCleanupPaths(Paths)
}

_LLMRemote_CleanupPrePollArtifacts(tmp_payload, tmp_stdout, tmp_config, terminal, DeleteFn) {
    return LLM_CurlCleanupPaths(
        [tmp_payload, tmp_stdout, tmp_config, terminal["status"], terminal["exit"]], DeleteFn)
}

; Dispatch the POST through a curl child process so the connect happens in curl's own
; process — the AHK message loop only polls its durable terminal sidecar. Mirrors
; _LLM_Ollama_DispatchAsync.
; Returns true once it owns the request (dispatched, or failed and fired on_fail); returns
; false ONLY when curl is unavailable, so the caller falls back to WinHTTP.
_LLMRemote_DispatchCurl(req_id, resolved, Url, Payload, on_success, on_fail,
        timeout_ms, Port := 0, Reservation := 0, ProxySelection := 0) {
    global _LLM_Remote_Async
    FileExistsFn := _LLM_CurlArtifactPortFn(Port, "file_exists", FileExist)
    TempDirFn := _LLM_CurlArtifactPortFn(Port, "temp_dir", _LLM_Ollama_TempDir)
    WriteFn := _LLM_CurlArtifactPortFn(Port, "write", FSWrite)
    DeleteFn := _LLM_CurlArtifactPortFn(Port, "delete", FSDelete)
    RunFn := _LLM_CurlArtifactPortFn(Port, "run", _LLM_CurlArtifactRun)
    PollFn := _LLM_CurlArtifactPortFn(Port, "poll", _LLMRemote_PollCurl)
    TickFn := _LLM_CurlArtifactPortFn(Port, "tick", _LLM_CurlArtifactTick)
    SweepFn := _LLM_CurlArtifactPortFn(Port, "schedule_orphan_sweep",
        _LLM_Ollama_ScheduleOrphanSweep)
    ; Asked first: AutoHotkey names have no case, so the next line replaces the
    ; caller's own argument.
    owns_fallback_reservation := !(Reservation is Map)
    reservation := Reservation is Map ? Reservation
        : _LLMRemote_ReserveRequest(req_id, on_success, on_fail,
            timeout_ms, TickFn.Call(), resolved)
    if !_LLMRemote_RequestOwns(req_id, reservation)
        return true
    Remaining := _HTTP_CurlRemaining(reservation["start_tick"], reservation["timeout_ms"], TickFn)
    if Remaining <= 0
        return _LLMRemote_FailReserved(req_id, reservation, on_fail, "timeout")
    timeout_ms := Remaining
    _LLMRemote_KeepSentSecret(reservation, resolved)
    ; The managed request uses the Windows HTTP stack: it needs no curl binary.
    if !(Port is Map) || Port.Has("managed_settings")
        return _LLMRemote_DispatchManagedCurl(req_id, reservation, resolved, Url, Payload, Port)
    ; Below is the injected fixed-route test seam, the only user of curl.exe here.
    curl_exe := A_WinDir . "\System32\curl.exe"
    if !FileExistsFn.Call(curl_exe) {
        if owns_fallback_reservation
            _LLMRemote_DeleteOwned(req_id, reservation)
        return false
    }
    if !_HTTP_CurlRuntimeLimitSupported(curl_exe) {
        try LoggerWarn("LLM.remote", "curl cannot enforce the live response-size limit.")
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return true
    }
    reservation["transport"] := "curl"
    config_image := _LLMRemote_BuildCurlConfig(
        resolved["Format"], resolved["Token"], Url)
    if (config_image == "") {
        try LoggerWarn("LLM.remote", "Rejected curl config input containing control characters.")
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return true
    }
    if !(ProxySelection is Map) {
        reservation["proxy_resolution_done"] := false
        DeadlineFn := _LLMRemote_ProxyDeadline.Bind(req_id, reservation, on_fail)
        reservation["proxy_deadline"] := DeadlineFn
        SetTimer(DeadlineFn, -Max(1, TimerRequireDelayMs(timeout_ms, "LLM remote proxy deadline")))
        ResolveFn := _LLM_CurlArtifactPortFn(Port, "resolve_proxy", SystemProxy_ResolveCurlAsync)
        ContinueFn := _LLMRemote_ContinueProxyDispatch.Bind(req_id, reservation, resolved,
            Url, Payload, on_success, on_fail, timeout_ms, Port)
        try {
            if !ResolveFn.Call(Url, ContinueFn)
                _LLMRemote_FailReserved(req_id, reservation, on_fail, "proxy_resolution")
        } catch {
            try LoggerError("LLM.remote", "System proxy admission failed.")
            _LLMRemote_FailReserved(req_id, reservation, on_fail, "proxy_resolution")
        }
        return true
    }
    if !ProxySelection.Get("inherit", false) {
        ; This injected fixed-route seam cannot authenticate a proxy: the managed
        ; WinHTTP transport owns that. Only an explicit DIRECT selection is served.
        Proxy := ProxySelection.Get("proxy", "")
        if !(Proxy is String) || Proxy != ""
            return _LLMRemote_FailReserved(req_id, reservation, on_fail, "proxy_resolution")
        config_image .= "proxy = " . _LLMRemote_CurlConfQuote("") . "`n"
    }
    ; Remote-only users never enter either Ollama dispatcher. Schedule the same
    ; bounded common reaper here so a prior crash cannot retain provider tokens,
    ; typed payloads, bodies or terminal sidecars indefinitely.
    try SweepFn.Call()
    uid := req_id . "_" . TickFn.Call() . "_" . _HTTP_CurlNextRequestId()
    try tmp_dir := TempDirFn.Call()
    catch as err {
        try LoggerWarn("LLM.remote", "Private curl directory unavailable: {1}.", err.Message)
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return true
    }
    tmp_payload := tmp_dir . "\ergopti_remote_" . uid . ".json"
    tmp_stdout  := tmp_dir . "\ergopti_remote_" . uid . ".out"
    tmp_config  := tmp_dir . "\ergopti_remote_" . uid . ".conf"
    terminal    := _LLM_CurlTerminalPaths(tmp_stdout)
    reservation["tmp_payload"] := tmp_payload
    reservation["tmp_stdout"] := tmp_stdout
    reservation["tmp_config"] := tmp_config
    reservation["tmp_status"] := terminal["status"]
    reservation["tmp_exit"] := terminal["exit"]
    if !WriteFn.Call(tmp_payload, Payload) {
        _LLMRemote_CleanupPrePollArtifacts(tmp_payload, tmp_stdout, tmp_config, terminal, DeleteFn)
        try LoggerWarn("LLM.remote", "Failed to write curl payload file.")
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return true
    }
    if reservation["cancelled"] or !_LLMRemote_RequestOwns(req_id, reservation) {
        _LLMRemote_CleanupPrePollArtifacts(tmp_payload, tmp_stdout, tmp_config, terminal, DeleteFn)
        _LLMRemote_DeleteOwned(req_id, reservation)
        return true
    }
    if !WriteFn.Call(tmp_config, config_image) {
        _LLMRemote_CleanupPrePollArtifacts(tmp_payload, tmp_stdout, tmp_config, terminal, DeleteFn)
        try LoggerWarn("LLM.remote", "Failed to write curl config file — request abandoned rather than sent with the token on the command line.")
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return true
    }
    if reservation["cancelled"] or !_LLMRemote_RequestOwns(req_id, reservation) {
        _LLMRemote_CleanupPrePollArtifacts(tmp_payload, tmp_stdout, tmp_config, terminal, DeleteFn)
        _LLMRemote_DeleteOwned(req_id, reservation)
        return true
    }
    CurrentFn := ProxySelection.Get("current", 0)
    try Current := !IsObject(CurrentFn) || CurrentFn.Call()
    catch
        Current := false
    Remaining := _HTTP_CurlRemaining(reservation["start_tick"], reservation["timeout_ms"], TickFn)
    if !Current || Remaining <= 0 {
        Cleaned := _LLMRemote_CleanupPrePollArtifacts(tmp_payload, tmp_stdout, tmp_config, terminal, DeleteFn)
        if Remaining <= 0 || !Cleaned
            return _LLMRemote_FailReserved(req_id, reservation, on_fail, Remaining <= 0 ? "timeout" : "dispatch")
        return _LLMRemote_DispatchCurl(req_id, resolved, Url, Payload, on_success,
            on_fail, Remaining, Port, reservation)
    }
    ; URL and auth headers come from --config, never from argv (see
    ; _LLMRemote_BuildCurlConfig): argv has no ACL for a same-user reader.
    curlCmd := '"' . curl_exe . '" --disable -s -S -m '
        . Format("{:.3f}", Remaining / 1000) . ' '
        . _LLM_CurlMaxFileSizeArg() . '-X POST '
        . '--config ' . _Q(tmp_config) . ' '
        . '--data-binary @' . _Q(tmp_payload) . ' '
        . '-o ' . _Q(tmp_stdout)
    cmdLine := _LLM_CurlOwnedCommand(curlCmd, terminal["status"], terminal["exit"])
    try {
        PreviousCritical := Critical("On")
        try {
            process_owner := _LLM_CurlRunOwned(RunFn, cmdLine, "", "Hide", &pid, Port)
            reservation["pid"] := pid
            reservation["process_owner"] := process_owner
        } finally Critical(PreviousCritical)
    } catch as err {
        ; A launch that raises has already released what it started.
        _LLMRemote_CleanupPrePollArtifacts(tmp_payload, tmp_stdout, tmp_config, terminal, DeleteFn)
        try LoggerWarn("LLM.remote", "curl launch failed: {1}.", err.Message)
        _LLMRemote_FailReserved(req_id, reservation, on_fail)
        return true
    }
    if reservation["cancelled"] or !_LLMRemote_RequestOwns(req_id, reservation) {
        _LLMRemote_QueueCurlReservationCancel(req_id, reservation, Port)
        return true
    }
    PollFn.Call(req_id)
    return true
}

_LLMRemote_RequesterCurrent(Current) {
    if Current is Integer && Current == 0
        return true
    Valid := Current.Call()
    return (Valid is Integer) && Valid == true
}

_LLMRemote_InvokeRequesterCurrent(Current, Callback, Kind, Args*) {
    if _LLMRemote_RequesterCurrent(Current)
        _LLM_InvokeCallback(Callback, Kind, Args*)
}

; The exact reservation remains physically cancellable after its caller's
; logical source has been withdrawn, including during native worker staging.
_LLMRemote_RequestAdmitted(Id, Entry) {
    if !_LLMRemote_RequestOwns(Id, Entry) || Entry["cancelled"] || A_IsSuspended
        return false
    if !_LLMRemote_RequesterCurrent(Entry["requester_current"])
        return false
    Exchange := Entry.Get("backboard_exchange", 0)
    Admitted := !(Exchange is Map) || _LLMRemote_BackboardAdmitted(Exchange)
    return Admitted && _LLMRemote_RequestOwns(Id, Entry) && !Entry["cancelled"] && !A_IsSuspended
}

; The native worker owns PAC, capability/auth and transport as one exact Job.
; Publish the HTTP facade before staging, Send or any native callback can reenter.
_LLMRemote_DispatchManagedCurl(req_id, reservation, resolved, Url, Payload, Port := 0) {
    global LLM_REMOTE_CONNECT_TIMEOUT_MS
    if !_LLMRemote_RequestOwns(req_id, reservation) || reservation["cancelled"] || A_IsSuspended
        return false
    CreateFn := _LLM_CurlArtifactPortFn(Port, "create_http", () => CurlAsyncRequest())
    Http := CreateFn.Call()
    reservation["transport"] := "managed_curl"
    reservation["http"] := Http
    try {
        SettingsReader := Port is Map ? Port.Get("managed_settings", 0) : 0
        Http.SetManagedRouting(SettingsReader, () => _LLMRemote_RequestAdmitted(req_id, reservation))
        Http.SetDeadline(reservation["start_tick"], reservation["timeout_ms"])
        Http.ConnectTimeoutMs := LLM_REMOTE_CONNECT_TIMEOUT_MS
        Http.RevocationBestEffort := false
        Http.Open("POST", Url, true)
        Http.SetRequestHeader("Content-Type", "application/json")
        _LLMRemoteSetAuthHeaders(Http, resolved["Format"], resolved["Token"])
        if !_LLMRemote_RequestAdmitted(req_id, reservation) {
            Http.Abort()
            _LLMRemote_DeleteOwned(req_id, reservation)
            return true
        }
        if !Http.Send(Payload)
            throw Error("The owned managed transport refused dispatch.")
    } catch {
        Http.Abort()
        _LLMRemote_FailReserved(req_id, reservation, reservation["on_fail"], "transport")
        return true
    }
    if !_LLMRemote_RequestOwns(req_id, reservation) || reservation["cancelled"] {
        Http.Abort()
        _LLMRemote_DeleteOwned(req_id, reservation)
        return true
    }
    _LLMRemote_PollRequest(req_id)
    return true
}

; The resolver can yield to pause, cancellation, trim or a replacement owner.
; Revalidate the captured request before allocating any credential artifacts.
_LLMRemote_ContinueProxyDispatch(req_id, reservation, resolved, Url, Payload,
        on_success, on_fail, timeout_ms, Port, ProxySelection) {
    if !_LLMRemote_RequestOwns(req_id, reservation)
        return false
    if reservation["cancelled"] || A_IsSuspended {
        _LLMRemote_DeleteOwned(req_id, reservation)
        return false
    }
    if reservation.Get("proxy_resolution_done", false)
        return false
    reservation["proxy_resolution_done"] := true
    if reservation.Has("proxy_deadline")
        SetTimer(reservation["proxy_deadline"], 0)
    TickFn := _LLM_CurlArtifactPortFn(Port, "tick", _LLM_CurlArtifactTick)
    Elapsed := TickElapsed64(reservation["start_tick"], TickFn.Call())
    if Elapsed >= reservation["timeout_ms"]
        return _LLMRemote_FailReserved(req_id, reservation, on_fail, "timeout")
    if !(ProxySelection is Map) || !ProxySelection.Get("ok", false)
        return _LLMRemote_FailReserved(req_id, reservation, on_fail, "proxy_resolution")
    return _LLMRemote_DispatchCurl(req_id, resolved, Url, Payload, on_success,
        on_fail, reservation["timeout_ms"], Port, reservation, ProxySelection)
}

_LLMRemote_ProxyDeadline(req_id, reservation, on_fail) {
    if !_LLMRemote_RequestOwns(req_id, reservation) || reservation.Get("proxy_resolution_done", false)
        return false
    reservation["proxy_resolution_done"] := true
    return _LLMRemote_FailReserved(req_id, reservation, on_fail, "timeout")
}

; Polls the curl child WITHOUT blocking the message loop. Mirrors _LLM_Ollama_PollCurl.
; Secrets holds what the request sent (_LLMRemote_KeepSentSecret), masked in the
; provider's own message.
_LLMRemoteClassifyTerminal(Format, Terminal, Model := "", Secrets := []) {
    global LLM_REMOTE_RAW_FORMATS
    if !_LLM_CurlTerminalOk(Terminal) {
        ; The readable body still goes through classification (never promotion:
        ; error content cannot become completion text) so a 4xx provider
        ; verdict reaches the user instead of a bare transport failure. The
        ; transport reason stays for curl-level failures and unread bodies;
        ; an answered non-2xx keeps the classifier's own reason.
        ReadBody := (Terminal.Has("body_read") && Terminal["body_read"]
            && Terminal.Has("body")) ? Terminal["body"] : ""
        Result := _LLMRemoteClassifyResponse(Format, ReadBody, Model, Secrets)
        Result["terminal_ok"] := false
        ; A Backboard or decisions body is handed on whole, so a readable
        ; non-2xx one classifies as a completion: it is the provider's verdict
        if (Result["reason"] == "completion" && LLM_REMOTE_RAW_FORMATS.Has(Format))
            Result["reason"] := "provider_error"
        if (Terminal["exit"] != 0 || !Terminal["body_read"])
            Result["reason"] := "transport"
        return Result
    }
    Result := _LLMRemoteClassifyResponse(Format, Terminal["body"], Model, Secrets)
    Result["terminal_ok"] := true
    return Result
}

_LLMRemote_PollCurl(req_id, Port := 0) {
    global _LLM_Remote_Async, LLM_REMOTE_POLL_MS
    ReadTerminalFn := _LLM_CurlArtifactPortFn(Port, "read_terminal", _LLM_CurlReadTerminal)
    CleanupFn := _LLM_CurlArtifactPortFn(Port, "cleanup", _LLMRemote_CurlCleanup)
    if !_LLM_Remote_Async.Has(req_id)
        return
    entry := _LLM_Remote_Async[req_id]
    terminal := ReadTerminalFn.Call(entry["tmp_status"], entry["tmp_exit"], entry["tmp_stdout"])
    ; Receipt reads and cleanup can yield to cancellation or registry trimming.
    ; Only exact-owner retirement after the last I/O may authorize delivery.
    ; The exit sidecar is written last by _LLM_CurlOwnedCommand. Resolve that
    ; durable receipt before cancellation, deadline or PID state: the numeric PID
    ; may already name an unrelated process by the time this timer runs.
    if _LLM_CurlTerminalComplete(terminal) {
        _LLM_CurlReleaseEntryProcess(entry, false, Port)
        if entry["cancelled"] {
            CleanupFn.Call(entry)
            _LLMRemote_DeleteOwned(req_id, entry)
            return
        }
        on_success := entry["on_success"]
        on_fail    := entry["on_fail"]
        fmt        := entry["format"]
        model_id   := entry.Has("model_id_at_dispatch") ? entry["model_id_at_dispatch"] : ""
        body := terminal["body"]
        Classified := _LLMRemoteClassifyTerminal(fmt, terminal, model_id, entry.Get("sent_secrets", []))
        if !Classified["terminal_ok"] {
            try LoggerWarn("LLM.remote", "curl terminal failure req_id={1} exit={2} status={3} body_chars={4} reason={5} server_msg={6}.",
                req_id, terminal["exit"], terminal["status"], StrLen(body), Classified["reason"], Classified["server_message"])
            CleanupFn.Call(entry)
            if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
                return
            _LLM_InvokeCallback(on_fail, "on_fail",
                _LLMRemote_FailInfo(Classified["reason"], terminal["status"], Classified["server_message"]))
            return
        }
        if !Classified["ok"] {
            try LoggerWarn("LLM.remote", "curl response for req_id={1} carried no completion (reason={2}, status={3}, body_chars={4}, server_msg={5}).",
                req_id, Classified["reason"], terminal["status"], StrLen(body), Classified["server_message"])
            CleanupFn.Call(entry)
            if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
                return
            _LLM_InvokeCallback(on_fail, "on_fail",
                _LLMRemote_FailInfo(Classified["reason"], terminal["status"], Classified["server_message"]))
            return
        }
        CleanupFn.Call(entry)
        if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
            return
        _LLM_InvokeCallback(on_success, "on_success", Classified["text"], Classified["usage"])
        return
    }
    if entry["cancelled"] {
        _LLM_CurlReleaseEntryProcess(entry, true, Port)
        CleanupFn.Call(entry)
        _LLMRemote_DeleteOwned(req_id, entry)
        return
    }
    if (_LLM_DeadlineExpired(entry["start_tick"], entry["timeout_ms"])) {
        ; Hoisted above the Delete so the wrapper still has the callback, matching
        ; the sibling branches in _LLMRemote_PollRequest.
        on_fail := entry["on_fail"]
        _LLM_CurlReleaseEntryProcess(entry, true, Port)
        CleanupFn.Call(entry)
        if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
            return
        try LoggerWarn("LLM.remote", "curl poll deadline exceeded for req_id={1} - aborting.", req_id)
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("timeout"))
        return
    }
    ; No terminal receipt yet. Poll the receipt itself until its bounded deadline;
    ; ProcessExist(pid) cannot distinguish the original child from a recycled PID.
    SetTimer(() => _LLMRemote_PollCurl(req_id, Port), -LLM_REMOTE_POLL_MS)
}

LLM_RemoteCancelAsync(req_id) {
    global _LLM_Remote_Async, _LLM_Remote_BackboardExchanges, _LLM_Remote_RetryOf
    ; A prediction sent once more after a refused thinking field
    if _LLM_Remote_RetryOf.Has(req_id)
        LLM_RemoteCancelAsync(_LLM_Remote_RetryOf.Delete(req_id))
    if _LLM_Remote_BackboardExchanges.Has(req_id) {
        _LLMRemote_BackboardRetire(_LLM_Remote_BackboardExchanges[req_id], true)
        return
    }
    if !_LLM_Remote_Async.Has(req_id)
        return
    entry := _LLM_Remote_Async[req_id]
    ; Flip the flag inline — the poll tick reads it — but release the transport
    ; off-thread, exactly as the plural sibling does. This is reached from the
    ; per-keystroke Critical, where both a blocking TerminateProcess and a WinHTTP
    ; Abort (a cross-apartment COM call) starve the keyboard hook while the
    ; message pump is suspended. The poll tick still cleans up the curl temp files
    ; carrying request PII on its next iteration, exactly as before.
    entry["cancelled"] := true
    Kills := []
    if (entry.Has("transport") and entry["transport"] == "curl") {
        if entry.Has("process_owner")
            Kills.Push(Map("cancel", _LLM_CurlReleaseProcess.Bind(
                entry["process_owner"], true)))
    } else if entry.Has("http") {
        Kills.Push(Map("http", entry["http"]))
    }
    LLM_DeferCancelKills(Kills)
}

; @param {string} SpareKind - Reservation kind to leave running (the engine
;   passes LLM_REMOTE_KIND_API_TEST so typing never kills an explicit user
;   probe). Empty keeps the historical blanket semantics.
LLM_RemoteCancelAllAsync(SpareKind := "") {
    global _LLM_Remote_Async
    ; Flip the flags inline — the per-request poll ticks read them — but snapshot
    ; the transports and release them off-thread. This is reached from the
    ; per-keystroke Critical, where both a blocking TerminateProcess and a WinHTTP
    ; Abort (a cross-apartment COM call) starve the keyboard hook while the
    ; message pump is suspended. The poll tick still performs the temp-file
    ; cleanup on its next iteration, exactly as before.
    Kills := []
    for _id, entry in _LLM_Remote_Async {
        if (SpareKind != "" && entry.Has("kind") && entry["kind"] == SpareKind)
            continue
        entry["cancelled"] := true
        if (entry.Has("transport") and entry["transport"] == "curl") {
            if entry.Has("process_owner")
                Kills.Push(Map("cancel", _LLM_CurlReleaseProcess.Bind(
                    entry["process_owner"], true)))
        } else if entry.Has("http") {
            Kills.Push(Map("http", entry["http"]))
        }
    }
    LLM_DeferCancelKills(Kills)
    _LLMRemote_BackboardCancelAll(SpareKind)
}

_LLMRemote_PollRequest(req_id) {
    global _LLM_Remote_Async, LLM_REMOTE_POLL_MS
    if !_LLM_Remote_Async.Has(req_id)
        return
    entry := _LLM_Remote_Async[req_id]
    ; Abort is a yielding COM boundary: a queued cancellation or eviction may
    ; retire this owner before it returns. Revalidate exact custody afterward.
    if entry["cancelled"] {
        ; Abort the in-flight WinHTTP request before dropping our reference.
        ; Without this the COM object + its socket stay resident until WinHTTP's
        ; own receive timeout fires — a provider that accepts the connection but
        ; never responds keeps the request alive far longer than intended.
        if entry.Has("http")
            try entry["http"].Abort()
        _LLMRemote_DeleteOwned(req_id, entry)
        return
    }
    ; Wrap-safe deadline guard: if the response never arrives (CDN silent drop,
    ; network change mid-request), the poll loop would run forever without this
    ; cap. Uses elapsed-delta arithmetic via _LLM_DeadlineExpired so the guard
    ; remains correct across the 32-bit A_TickCount wrap (~49.7 days uptime).
    if _LLM_DeadlineExpired(entry["start_tick"], entry["timeout_ms"]) {
        on_fail := entry["on_fail"]
        ; Abort the stalled request so the COM object + socket are released now
        ; rather than lingering until WinHTTP's internal receive timeout fires.
        if entry.Has("http")
            try entry["http"].Abort()
        if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
            return
        try LoggerWarn("LLM.remote", "Poll deadline exceeded for req_id={1} — aborting.", req_id)
        if entry.Has("http") && HasProp(entry["http"], "ManagedSteps") && entry["http"].ManagedSteps != ""
            try LoggerWarn("LLM.remote", "The network worker of req_id={1} went through: {2}.", req_id, entry["http"].ManagedSteps)
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("timeout"))
        return
    }
    http := entry["http"]
    ; A COM exception from WaitForResponse (connection dropped mid-request: WiFi cut,
    ; provider socket reset, VPN flap) must abort the dead request immediately rather than
    ; swallow the error and keep waking the message loop every poll interval for the full
    ; deadline. Mirrors the Ollama fix (ollama-com-exception-busy-loop), which the remote
    ; twin never received.
    try {
        ready := http.WaitForResponse(0)
    } catch as com_err {
        on_fail := entry["on_fail"]
        try http.Abort()
        if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
            return
        try LoggerWarn("LLM.remote", "WaitForResponse COM error for req_id={1}: {2} — aborting.", req_id, com_err.Message)
        ComMsg := SubStr(com_err.Message, 1, 120)
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("transport", 0, ComMsg))
        return
    }
    ; WaitForResponse and each response property may pump cancellation. Keep
    ; the exact reservation until the last read and classification have finished.
    if !_LLMRemote_RequestOwns(req_id, entry) || entry["cancelled"] {
        _LLMRemote_DeleteOwned(req_id, entry)
        return
    }
    if !ready {
        SetTimer(() => _LLMRemote_PollRequest(req_id), -LLM_REMOTE_POLL_MS)
        return
    }
    on_success := entry["on_success"]
    on_fail    := entry["on_fail"]
    entryFormat := entry["format"]
    NetworkReport := ManagedNetworkFailureWindows_FromTransport(http,
        () => _LLMRemote_RequestOwns(req_id, entry) && !entry["cancelled"])
    if !_LLMRemote_RequestOwns(req_id, entry) || entry["cancelled"] {
        _LLMRemote_DeleteOwned(req_id, entry)
        return
    }
    try {
        status := http.Status
        if !_LLMRemote_RequestOwns(req_id, entry) || entry["cancelled"] {
            _LLMRemote_DeleteOwned(req_id, entry)
            return
        }
        body := http.ResponseText
    } catch {
        if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
            return
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("transport"))
        return
    }
    if !_LLMRemote_RequestOwns(req_id, entry) || entry["cancelled"] {
        _LLMRemote_DeleteOwned(req_id, entry)
        return
    }
    ; The managed facade repairs malformed UTF-8 into U+FFFD while reading the
    ; body; repaired bytes must never become a successful JSON completion.
    if entry.Has("transport") && entry["transport"] == "managed_curl" && !http.ResponseEncodingValid {
        if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
            return
        try LoggerWarn("LLM.remote", "Response body for req_id={1} is not valid UTF-8 — rejected.", req_id)
        _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_FailInfo("invalid_encoding", status, "", NetworkReport))
        return
    }
    ; Status 0 is no HTTP answer at all: that stays a transport failure. Only an
    ; answered response may hand its provider verdict to the classifier.
    Classified := _LLMRemoteClassifyTerminal(entryFormat,
        Map("exit", 0, "status", status, "body_read", (status is Integer) && status > 0, "body", body),
        entry.Has("model_id_at_dispatch") ? entry["model_id_at_dispatch"] : "", entry.Get("sent_secrets", []))
    if !_LLMRemote_DeleteOwned(req_id, entry, true) || entry["cancelled"]
        return
    if !Classified["terminal_ok"] {
        _LLM_InvokeCallback(on_fail, "on_fail",
            _LLMRemote_FailInfo(Classified["reason"], status, Classified["server_message"], NetworkReport))
        return
    }
    if !Classified["ok"] {
        _LLM_InvokeCallback(on_fail, "on_fail",
            _LLMRemote_FailInfo(Classified["reason"], status, Classified["server_message"], NetworkReport))
        return
    }
    _LLM_InvokeCallback(on_success, "on_success", Classified["text"], Classified["usage"])
}

; Token + cost extraction. Each provider exposes the same numeric fields
; under a top-level ``usage`` block (OpenAI / Anthropic / Cohere / Mistral
; / xAI / Cerebras / DeepSeek) or under ``usageMetadata`` (Gemini). We
; pull prompt + completion + total when present and compute an estimated
; cost in USD from the per-model price table below.
_LLMRemoteEmptyUsage() {
    return Map("prompt_tokens", 0, "completion_tokens", 0, "total_tokens", 0, "est_cost_usd", 0.0)
}

; Usage counters cross the signed native Integer boundary. A finite JSON
; float can still be outside that domain; casting it would produce MININT.
_LLMRemoteUsageCount(Value) {
    if Value is Integer
        return Value >= 0 ? Value : 0
    ; The Integer maximum rounds to 2^63 in a Float comparison. That exact
    ; boundary must be excluded; the next representable Float below it is safe.
    if Value is Float && Value >= 0 && Value < 0x7FFFFFFFFFFFFFFF
        return Integer(Value)
    return 0
}

_LLMRemoteExtractUsageRoot(format, root, model) {
    out := _LLMRemoteEmptyUsage()
    if !(root is Map)
        return out
    usageKey := format == "gemini" ? "usageMetadata" : "usage"
    if !root.Has(usageKey) or !(root[usageKey] is Map)
        return out
    usage := root[usageKey]
    promptKey := format == "gemini" ? "promptTokenCount"
        : ((format == "anthropic" || format == LLM_AGENT_FORMAT) ? "input_tokens" : "prompt_tokens")
    completionKey := format == "gemini" ? "candidatesTokenCount"
        : ((format == "anthropic" || format == LLM_AGENT_FORMAT) ? "output_tokens" : "completion_tokens")
    totalKey := format == "gemini" ? "totalTokenCount" : "total_tokens"
    out["prompt_tokens"] := _LLMRemoteUsageCount(usage.Get(promptKey, 0))
    out["completion_tokens"] := _LLMRemoteUsageCount(usage.Get(completionKey, 0))
    out["total_tokens"] := _LLMRemoteUsageCount(usage.Get(totalKey, 0))
    ; An unrepresentable inferred total stays unknown (zero), like any invalid
    ; field. Keep the individually valid counters and the completion intact.
    if out["total_tokens"] == 0 && out["prompt_tokens"] <= 0x7FFFFFFFFFFFFFFF - out["completion_tokens"]
        out["total_tokens"] := out["prompt_tokens"] + out["completion_tokens"]
    out["est_cost_usd"] := _LLMRemoteEstimateCost(model, out["prompt_tokens"], out["completion_tokens"])
    return out
}

_LLMRemoteExtractUsage(format, body, model) {
    out := _LLMRemoteEmptyUsage()
    if (body == "")
        return out
    try root := JsonParse(body)
    catch
        return out
    return _LLMRemoteExtractUsageRoot(format, root, model)
}

; Per-model USD price table (per 1M tokens) — loaded from api_providers.json.
global LLM_REMOTE_MODEL_PRICES := Map()

; Keeps the price rows whose in and out are valid; another row is logged and skipped.
; @param {Map} prices The catalogue's model_prices.
; @returns {Map} Model -> Map of "in" and "out".
_LLMRemoteAdmitPrices(prices) {
    admitted := Map()
    for model, row in prices {
        validModel := Type(model) = "String" and model != ""
        validRow := row is Map and row.Has("in") and row.Has("out")
        if validRow
            validRow := _LLMRemote_CatalogPriceIsValid(row["in"])
                and _LLMRemote_CatalogPriceIsValid(row["out"])
        if (!validModel or !validRow) {
            try LoggerWarn("LLM.remote", "api_providers.json: invalid price row '{1}' skipped.", model)
            continue
        }
        admitted[model] := Map("in", row["in"], "out", row["out"])
    }
    return admitted
}

_LLMRemoteEstimateCost(model, in_tokens, out_tokens) {
    global LLM_REMOTE_MODEL_PRICES
    if (model == "" or !LLM_REMOTE_MODEL_PRICES.Has(model))
        return 0.0
    p := LLM_REMOTE_MODEL_PRICES[model]
    ; Counters are native nonnegative Integers. Scale them first: multiplying
    ; a large finite price before division can overflow even for a finite USD
    ; result; scaling a tiny price first could instead underflow it to zero.
    Cost := (Float(in_tokens) / 1000000.0) * p["in"] + (Float(out_tokens) / 1000000.0) * p["out"]
    return _LLMRemote_CatalogPriceIsValid(Cost) ? Cost : 0.0
}

_LLMRemote_TrimAsyncRegistry() {
    global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT
    if (_LLM_Remote_Async.Count < LLM_REMOTE_MAX_INFLIGHT)
        return
    oldest_id := 0x7FFFFFFFFFFFFFFF
    for id in _LLM_Remote_Async {
        if (id < oldest_id)
            oldest_id := id
    }
    if !_LLM_Remote_Async.Has(oldest_id)
        return
    oldest_entry := _LLM_Remote_Async[oldest_id]
    ; Detach before cleanup or callbacks: either boundary can re-enter dispatch,
    ; and the terminated owner must no longer participate in successor trimming.
    if !_LLMRemote_DeleteOwned(oldest_id, oldest_entry, true)
        return
        ; Abort the live WinHTTP request so the COM object + socket are
        ; released now rather than lingering until WinHTTP's own timeout.
        if oldest_entry.Has("http")
            try oldest_entry["http"].Abort()
        if (oldest_entry.Has("transport") and oldest_entry["transport"] == "curl") {
            _LLM_CurlReleaseEntryProcess(oldest_entry, true)
            _LLMRemote_CurlCleanup(oldest_entry)
        }
        ; Honour the async contract: exactly one of on_success / on_fail must
        ; fire. Without this the caller (e.g. the prediction engine slot state
        ; machine) hangs forever waiting for a callback that will never arrive.
        if !oldest_entry["cancelled"] and oldest_entry.Has("on_fail") and oldest_entry["on_fail"] is Func
            _LLM_InvokeCallback(oldest_entry["on_fail"], "on_fail",
                _LLMRemote_FailInfo("trimmed"))
        return
}

; The address of an entry stored without one: where the last port scan found
; a local server, else the provider's catalogue address.
_LLMRemote_DefaultBaseUrl(ProviderId, Provider) {
    global LLM_LOCAL_SERVER_SCANS
    Scan := LLM_LOCAL_SERVER_SCANS.Get(ProviderId, 0)
    if (Scan is Map) && Scan["running"]
        return Scan["base_url"]
    return Provider["BaseUrl"]
}

; Resolves an entry record to a normalised Map(Provider, Format, BaseUrl,
; Token, Model). Returns "" when the entry is unusable (missing token /
; model / unknown provider) so the caller can fail cleanly on a single
; check instead of repeating the same six guards everywhere.
_LLMRemoteResolveEntry(Entry) {
    global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS
    ProviderId := _LLMRemoteEntryGet(Entry, "Provider", "openai_compat")
    if !LLM_API_PROVIDERS.Has(ProviderId)
        return ""
    Provider := LLM_API_PROVIDERS[ProviderId]
    ProvFmt  := Provider["Format"]
    BaseUrl  := _LLMRemoteEntryGet(Entry, "BaseUrl", "")
    if (BaseUrl == "")
        BaseUrl := _LLMRemote_DefaultBaseUrl(ProviderId, Provider)
    ; A per-account address is filled when the entry is added; its template never leaves
    if ApiUrlTemplateHasPlaceholder(BaseUrl) {
        try LoggerError("LLM.remote", "API entry of provider '{1}' has no account address: add it again from the provider list.", ProviderId)
        return ""
    }
    Checked := LLM_RemoteBaseUrlNormalize(BaseUrl)
    if (Checked["url"] == "")
        return ""
    BaseUrl := Checked["url"]
    Token := _LLMRemoteStoredKey(Entry)
    ; A key DPAPI could not decrypt here is no key (LLM_ApiToken_Unusable).
    if LLM_ApiToken_Unusable(Token)
            || !LocalServerAuthEntryTokenAllowed(ProviderId, Token, BaseUrl, LLM_LOCAL_API_SERVERS)
        return ""
    Model := LLM_RemoteEntryModel(Entry)
    if (Model == "")
        return ""
    for Scalar in [ProviderId, ProvFmt, BaseUrl, Token, Model] {
        if !_LLMRemote_ConfigScalarIsSafe(Scalar)
            return ""
    }
    ModelExtras := Provider.Has("ModelExtras") ? Provider["ModelExtras"] : Map()
    Extras := (ModelExtras is Map && ModelExtras.Has(Model)) ? ModelExtras[Model] : Map()
    RequestFields := Provider.Has("RequestFields") ? Provider["RequestFields"] : Map()
    Resolved := Map("Provider", ProviderId, "Format", ProvFmt, "BaseUrl", BaseUrl, "Token", Token, "Model", Model,
        "Extras", Extras, "RequestFields", RequestFields, "ThinkingDialect", Provider.Get("ThinkingDialect", Map()))
    ; The stored key never travels as a credential: Token holds the access token
    ; once it is usable, and stays empty until _LLMRemote_WithAccess has it
    if Provider.Get("Auth", "") is Map {
        Resolved["StoredKey"] := Token
        Resolved["Token"] := ""
    }
    return Resolved
}

/**
 * The model an entry is answered by: its own, else its provider's default.
 * @param {Map|Object} Entry An API entry record.
 * @returns {String} The model, "" for an unknown provider.
 */
LLM_RemoteEntryModel(Entry) {
    global LLM_API_PROVIDERS
    ProviderId := _LLMRemoteEntryGet(Entry, "Provider", "openai_compat")
    if !LLM_API_PROVIDERS.Has(ProviderId)
        return ""
    return _LLMRemoteEntryGet(Entry, "Model", LLM_API_PROVIDERS[ProviderId]["DefaultModel"])
}

; The key an entry record stores: a resolved record of a token-exchange provider
; keeps it apart from the access token its Token field carries.
_LLMRemoteStoredKey(Entry) {
    return (Entry is Map && Entry.Has("StoredKey")) ? Entry["StoredKey"] : _LLMRemoteEntryGet(Entry, "Token", "")
}

/**
 * Tells whether a resolved record must wait for its access token. A usable one is
 * written to its Token field, so the record is ready to send when this says no.
 * @param {Map} Resolved _LLMRemoteResolveEntry's record.
 * @returns {Boolean}
 */
_LLMRemote_NeedsAccess(Resolved) {
    global LLM_API_PROVIDERS
    if !Resolved.Has("StoredKey")
        return false
    ProviderId := Resolved["Provider"]
    Token := LLM_TokenExchange_Current(ProviderId, LLM_API_PROVIDERS[ProviderId]["Auth"], Resolved["StoredKey"])
    Resolved["Token"] := Token
    return Token == ""
}

/**
 * Runs OnReady once a resolved record carries its access token: at once for a
 * provider sending its key as is or a fresh token, else when the exchange settles.
 * @param {Map} Resolved _LLMRemoteResolveEntry's record.
 * @param {Func} OnReady OnReady(Ok, Failure); see LLM_TokenExchange_Prepare.
 */
_LLMRemote_WithAccess(Resolved, OnReady) {
    global LLM_API_PROVIDERS
    if !_LLMRemote_NeedsAccess(Resolved) {
        OnReady.Call(true, 0)
        return
    }
    ProviderId := Resolved["Provider"]
    LLM_TokenExchange_Prepare(ProviderId, LLM_API_PROVIDERS[ProviderId]["Auth"], Resolved["StoredKey"],
        _LLMRemote_OnAccess.Bind(Resolved, OnReady))
}

_LLMRemote_OnAccess(Resolved, OnReady, Ok, Failure) {
    if Ok
        _LLMRemote_NeedsAccess(Resolved)
    OnReady.Call(Ok, Failure)
}

; The failure every waiting request reports for a refused exchange. Its reason
; stays in the log: the menu's Test action words it through the locale.
_LLMRemote_AccessFailInfo(Failure) {
    Report := Failure is Map ? Failure.Get("network_report", 0) : 0
    return _LLMRemote_FailInfo("token_exchange", Failure is Map ? Failure.Get("status", 0) : 0, "", Report)
}

; The shared exchange can outlive any one requester. Its own transport budget
; must not extend this reservation's original deadline while access is pending.
_LLMRemote_WaitForAccess(req_id, reservation, Resolved, on_fail, Dispatch) {
    if !_LLMRemote_RequestAdmitted(req_id, reservation) {
        _LLMRemote_DeleteOwned(req_id, reservation)
        return
    }
    Remaining := _HTTP_CurlRemaining(reservation["start_tick"], reservation["timeout_ms"])
    if Remaining <= 0 {
        _LLMRemote_FailReserved(req_id, reservation, on_fail, "timeout")
        return
    }
    try {
        Delay := TimerRequireDelayMs(Remaining, "LLM access wait deadline")
        Deadline := _LLMRemote_AccessDeadline.Bind(req_id, reservation, on_fail)
        PreviousCritical := Critical("On")
        try {
            if !_LLMRemote_RequestOwns(req_id, reservation)
                return
            reservation["access_deadline"] := Deadline
            TimerSetCallback(Deadline, -Max(1, Integer(Round(Delay))))
        } finally Critical(PreviousCritical)
    } catch as Err {
        ; Invalid/native-refused timer preparation cannot leave an unpublished
        ; request in the registry. The shared credential lease remains intact.
        _LLMRemote_DeleteOwned(req_id, reservation)
        throw Err
    }
    if !_LLMRemote_RequestAdmitted(req_id, reservation) {
        _LLMRemote_DeleteOwned(req_id, reservation)
        return
    }
    _LLMRemote_WithAccess(Resolved,
        _LLMRemote_ResumeAfterAccess.Bind(req_id, reservation, on_fail, Dispatch))
}

; One access wait owns one timer per reservation. Removing the field also breaks
; the bound callback's reference cycle; no shared exchange is cancelled here.
_LLMRemote_StopAccessDeadline(reservation) {
    PreviousCritical := Critical("On")
    try {
        if !reservation.Has("access_deadline")
            return false
        Deadline := reservation.Delete("access_deadline")
        TimerSetCallback(Deadline, 0)
        return true
    } finally Critical(PreviousCritical)
}

_LLMRemote_AccessDeadline(req_id, reservation, on_fail) {
    if !_LLMRemote_RequestOwns(req_id, reservation) || !reservation.Has("access_deadline")
        return
    if !_LLMRemote_RequestAdmitted(req_id, reservation) {
        _LLMRemote_DeleteOwned(req_id, reservation)
        return
    }
    Remaining := _HTTP_CurlRemaining(reservation["start_tick"], reservation["timeout_ms"])
    if Remaining > 0 {
        Delay := TimerRequireDelayMs(Remaining, "LLM access wait deadline")
        PreviousCritical := Critical("On")
        try {
            if _LLMRemote_RequestOwns(req_id, reservation) && reservation.Has("access_deadline")
                TimerSetCallback(reservation["access_deadline"], -Max(1, Integer(Round(Delay))))
        } finally Critical(PreviousCritical)
        return
    }
    _LLMRemote_FailReserved(req_id, reservation, on_fail, "timeout")
}

; A reserved request resumes once its access token settled, unless it was
; cancelled, trimmed or retired meanwhile.
_LLMRemote_ResumeAfterAccess(req_id, reservation, on_fail, Dispatch, Ok, Failure) {
    _LLMRemote_StopAccessDeadline(reservation)
    if !_LLMRemote_RequestAdmitted(req_id, reservation) {
        _LLMRemote_DeleteOwned(req_id, reservation)
        return
    }
    if _LLM_DeadlineExpired(reservation["start_tick"], reservation["timeout_ms"]) {
        _LLMRemote_FailReserved(req_id, reservation, on_fail, "timeout")
        return
    }
    if !Ok {
        if _LLMRemote_DeleteOwned(req_id, reservation, true)
            _LLM_InvokeCallback(on_fail, "on_fail", _LLMRemote_AccessFailInfo(Failure))
        return
    }
    Dispatch.Call()
}

; Per-phase timeout (ms) for the readiness ping. Same value the sync path
; used, but here it is non-blocking: curl runs in its own process and we poll
; for completion, so even a hung connect never freezes
; the main message pump.
global LLM_REMOTE_READY_PING_TIMEOUT_MS := 2000
; Whole-request readiness budget, loaded by LLMApiLoadTimings from the shared
; remote request timing. Native discovery and acknowledged retirement belong
; to the same absolute clock as transport; connect retains its own short cap.
global LLM_REMOTE_READY_PING_DEADLINE_MS := 0
; Poll cadence (ms) for the readiness ping. A reachability check does not need
; sub-100 ms reactivity, so a relaxed cadence keeps timer pressure off the
; message loop (mirrors LLM_OllamaIsRunning_Async's 500 ms).
global LLM_REMOTE_READY_PING_POLL_MS := 250

/**
 * Probes the provider /models endpoint in a tree-owned curl child, so the caller
 * (the tray
 * save path) returns immediately and the message pump keeps running. Invokes
 * ``on_result(bool)`` from a polling tick once the ping resolves, times out,
 * or fails. Mirrors LLM_OllamaIsRunning_Async.
 *
 * @param {Map|Object} Entry     - API entry record (Provider / BaseUrl / Token).
 * @param {function}   on_result - Callback receiving the boolean reachability.
 */
_LLMRemote_ReadyOwnerIsCurrent(Owner) {
    return Owner is Map && LLM_AuxIsCurrent(Owner)
}

_LLMRemote_CompleteReady(Owner, on_result, reachable) {
    if !_LLMRemote_ReadyOwnerIsCurrent(Owner)
        return false
    try _LLM_InvokeCallback(on_result, "on_result", reachable)
    finally LLM_AuxFinish(Owner)
    return true
}

LLM_RemoteIsReady_Async(Entry, on_result, Owner := 0, Port := 0) {
    NetworkStart := A_TickCount
    global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS
    global LLM_REMOTE_READY_PING_TIMEOUT_MS, LLM_REMOTE_READY_PING_DEADLINE_MS
    if !IsSet(LLM_REMOTE_READY_PING_DEADLINE_MS) || !(LLM_REMOTE_READY_PING_DEADLINE_MS is Integer)
            || LLM_REMOTE_READY_PING_DEADLINE_MS <= 0 || LLM_REMOTE_READY_PING_DEADLINE_MS > 0x7fffffff
        throw Error("Readiness requires an initialized canonical request budget.")
    NetworkTimeout := LLM_REMOTE_READY_PING_DEADLINE_MS

    ProviderId := _LLMRemoteEntryGet(Entry, "Provider", "openai_compat")
    if !(Owner is Map) {
        EntryId := _LLMRemoteEntryGet(Entry, "Id", "")
        OwnerKind := EntryId != "" ? "api_validation:" . EntryId : "remote_ready"
        Owner := LLM_AuxBegin(OwnerKind, Map(
            "backend", "api",
            "endpoint", _LLMRemoteEntryGet(Entry, "BaseUrl", ""),
            "identity", EntryId))
    }
    if !LLM_API_PROVIDERS.Has(ProviderId) {
        _LLMRemote_CompleteReady(Owner, on_result, false)
        return Owner
    }
    Provider := LLM_API_PROVIDERS[ProviderId]
    BaseUrl  := _LLMRemoteEntryGet(Entry, "BaseUrl", "")
    if (BaseUrl == "")
        BaseUrl := _LLMRemote_DefaultBaseUrl(ProviderId, Provider)
    Token    := _LLMRemoteStoredKey(Entry)
    BaseUrl  := LLM_RemoteBaseUrlNormalize(BaseUrl)["url"]
    if !_LLMRemote_ConfigScalarIsSafe(BaseUrl) || BaseUrl == ""
            || LLM_ApiToken_Unusable(Token)
            || !LocalServerAuthEntryTokenAllowed(ProviderId, Token, BaseUrl, LLM_LOCAL_API_SERVERS)
            || !_LLMRemote_ConfigScalarIsSafe(Token) {
        _LLMRemote_CompleteReady(Owner, on_result, false)
        return Owner
    }

    Owner["network_start_tick"] := NetworkStart
    Owner["network_timeout_ms"] := NetworkTimeout
    LLM_AuxSchedule(Owner, _LLMRemote_ReadyDeadline.Bind(Owner, on_result),
        -Owner["network_timeout_ms"])
    Owner["local_server"] := LocalServerAuthEntryTokenAllowed(ProviderId, "", BaseUrl, LLM_LOCAL_API_SERVERS)
    ProvFmt := Provider["Format"]
    if Provider.Get("Auth", "") is Map {
        LLM_TokenExchange_Prepare(ProviderId, Provider["Auth"], Token, _LLMRemote_ReadyOnAccess.Bind(
            Owner, on_result, ProviderId, Provider["Auth"], Token, BaseUrl, ProvFmt, Port))
        return Owner
    }
    return _LLMRemote_ReadySend(Owner, on_result, BaseUrl, ProvFmt, Token, Port)
}

; The token service's verdict is what a save validates: an access token proves the
; key, and no provider of this kind promises a model list to every account. Only a
; listing goes on, with the token. A key the service refused reads as HTTP 401.
_LLMRemote_ReadyOnAccess(Owner, on_result, ProviderId, Auth, Key, BaseUrl, ProvFmt, Port, Ok, Failure) {
    if !_LLMRemote_ReadyOwnerIsCurrent(Owner)
        return
    ; The token wait consumes this readiness owner's original whole-request
    ; budget even when its due deadline timer has not been delivered yet.
    if _LLM_DeadlineExpired(Owner["network_start_tick"], Owner["network_timeout_ms"]) {
        _LLMRemote_CompleteReady(Owner, on_result, false)
        return
    }
    if !Ok {
        Owner["http_status"] := Failure.Get("key_refused", false) ? 401 : Failure.Get("status", 0)
        _LLMRemote_CompleteReady(Owner, on_result, false)
        return
    }
    if !Owner.Get("listing", false) {
        _LLMRemote_CompleteReady(Owner, on_result, true)
        return
    }
    _LLMRemote_ReadySend(Owner, on_result, BaseUrl, ProvFmt, LLM_TokenExchange_Current(ProviderId, Auth, Key), Port)
}

; Sends the readiness probe of an entry whose credential is known.
; @returns {Map} Owner.
_LLMRemote_ReadySend(Owner, on_result, BaseUrl, ProvFmt, Token, Port) {
    PingUrl := ""
    if (ProvFmt == "openai" or ProvFmt == "anthropic" or ProvFmt == LLM_AGENT_FORMAT) {
        PingUrl := RTrim(BaseUrl, "/") . "/models"
    } else if (ProvFmt == "gemini") {
        PingUrl := RTrim(BaseUrl, "/") . "/models?key=" . Token
    }
    if (PingUrl == "") {
        _LLMRemote_CompleteReady(Owner, on_result, false)
        return Owner
    }
    ; A capability listing asks for its largest page (thinking_off.json page_query)
    if (Owner.Get("listing_query", "") != "")
        PingUrl .= (InStr(PingUrl, "?") ? "&" : "?") . Owner["listing_query"]

    if !(Port is Map) || Port.Has("managed_settings") {
        _LLMRemote_DispatchManagedReady(Owner, on_result, PingUrl, ProvFmt, Token, Port)
        return Owner
    }

    ResolveFn := _LLM_CurlArtifactPortFn(Port, "resolve_proxy", SystemProxy_ResolveCurlAsync)
    CreateFn := _LLM_CurlArtifactPortFn(Port, "create_http", () => CurlAsyncRequest())
    BindFn := (Http) => LLM_AuxBindResources(Owner, Map("cancel", (*) => Http.Abort()))
    try {
        if !ResolveFn.Call(PingUrl, _LLMRemote_DispatchReady.Bind(
                Owner, on_result, PingUrl, ProvFmt, Token, Port, CreateFn, BindFn, ResolveFn))
            _LLMRemote_CompleteReady(Owner, on_result, false)
    } catch {
        try LoggerError("LLM.remote", "Readiness proxy admission failed.")
        _LLMRemote_CompleteReady(Owner, on_result, false)
    }
    return Owner
}

; Readiness retains its configured original budget across native discovery/auth.
_LLMRemote_DispatchManagedReady(Owner, on_result, PingUrl, ProvFmt, Token, Port := 0) {
    global LLM_REMOTE_READY_PING_TIMEOUT_MS
    if !_LLMRemote_ReadyOwnerIsCurrent(Owner) || A_IsSuspended
        return false
    CreateFn := _LLM_CurlArtifactPortFn(Port, "create_http", () => CurlAsyncRequest())
    Http := CreateFn.Call()
    if !LLM_AuxBindResources(Owner, Map("cancel", (*) => Http.Abort()))
        return false
    try {
        Http.SetManagedRouting(Port is Map ? Port.Get("managed_settings", 0) : 0, () => _LLMRemote_ReadyOwnerIsCurrent(Owner))
        Http.SetDeadline(Owner["network_start_tick"], Owner["network_timeout_ms"])
        Http.ConnectTimeoutMs := LLM_REMOTE_READY_PING_TIMEOUT_MS
        Http.Open("GET", PingUrl, true)
        _LLMRemoteSetAuthHeaders(Http, ProvFmt, Token)
        if !_LLMRemote_ReadyOwnerIsCurrent(Owner) || A_IsSuspended {
            Http.Abort()
            return false
        }
        if !Http.Send()
            throw Error("The exact readiness Job refused dispatch.")
    } catch {
        Http.Abort()
        return _LLMRemote_CompleteReady(Owner, on_result, false)
    }
    _LLMRemote_PollReady(Http, on_result, Owner["network_start_tick"], Owner["network_timeout_ms"], Owner)
    return true
}

; Only the still-current auxiliary owner may create or send the readiness child.
_LLMRemote_DispatchReady(Owner, on_result, PingUrl, ProvFmt, Token, Port, CreateFn, BindFn, ResolveFn, ProxySelection) {
    global LLM_REMOTE_READY_PING_TIMEOUT_MS
    if !_LLMRemote_ReadyOwnerIsCurrent(Owner)
        return false
    if _HTTP_CurlRemaining(Owner["network_start_tick"], Owner["network_timeout_ms"]) <= 0
        return _LLMRemote_CompleteReady(Owner, on_result, false)
    if A_IsSuspended || !(ProxySelection is Map) || !ProxySelection.Get("ok", false)
        return _LLMRemote_CompleteReady(Owner, on_result, false)
    if Owner.Get("proxy_admitted", false)
        return false
    Owner["proxy_admitted"] := true
    try {
        Http := CreateFn.Call()
        if !BindFn.Call(Http)
            return false
        Http.Open("GET", PingUrl, true)
        Http.SetTimeouts(LLM_REMOTE_READY_PING_TIMEOUT_MS, LLM_REMOTE_READY_PING_TIMEOUT_MS,
                        LLM_REMOTE_READY_PING_TIMEOUT_MS, LLM_REMOTE_READY_PING_TIMEOUT_MS)
        if !ProxySelection.Get("inherit", false)
            Http.SetProxy(ProxySelection.Get("proxy", ""))
        if HasMethod(Http, "SetDeadline")
            Http.SetDeadline(Owner["network_start_tick"], Owner["network_timeout_ms"])
        if HasMethod(Http, "SetProxyAdmission")
            Http.SetProxyAdmission(ProxySelection, ResolveFn)
        _LLMRemoteSetAuthHeaders(Http, ProvFmt, Token)
        if !_LLMRemote_ReadyOwnerIsCurrent(Owner) || A_IsSuspended {
            Http.Abort()
            return false
        }
        Http.Send()
    } catch {
        if IsSet(Http)
            try Http.Abort()
        _LLMRemote_CompleteReady(Owner, on_result, false)
        return false
    }
    PollFn := _LLM_CurlArtifactPortFn(Port, "poll_ready", _LLMRemote_PollReady)
    PollFn.Call(Http, on_result, Owner["network_start_tick"], Owner["network_timeout_ms"], Owner)
    return true
}

_LLMRemote_ReadyDeadline(Owner, on_result) {
    return _LLMRemote_CompleteReady(Owner, on_result, false)
}

; Polling tick for LLM_RemoteIsReady_Async. Re-arms itself on a relaxed cadence
; until the response is ready or the elapsed time exceeds timeout_ms, then aborts
; the in-flight request and reports the result exactly once. Uses wrap-safe
; elapsed-delta arithmetic via _LLM_DeadlineExpired.
_LLMRemote_PollReady(Http, on_result, start_tick, timeout_ms, Owner := 0) {
    global LLM_REMOTE_READY_PING_POLL_MS
    if !_LLMRemote_ReadyOwnerIsCurrent(Owner) {
        try Http.Abort()
        return
    }
    try {
        ready := Http.WaitForResponse(0)
    } catch as com_err {
        ; The last uncovered site of the ollama-com-exception invariant. A COM
        ; exception means the connection dropped; the bare `try` this replaces
        ; swallowed it and re-armed the poll, so a dead readiness ping kept
        ; polling to its deadline against a socket that would never answer, with
        ; nothing in the log to say why the backend looked unreachable.
        try LoggerWarn("LLM.remote", "PollReady WaitForResponse threw COM error — abandoning: {1}", com_err.Message)
        try Http.Abort()
        _LLMRemote_CompleteReady(Owner, on_result, false)
        return
    }
    if !ready {
        if _LLM_DeadlineExpired(start_tick, timeout_ms) {
            ; Abort the stalled request so the COM object + socket are released
            ; now rather than lingering until WinHTTP's own timeout fires.
            try Http.Abort()
            _LLMRemote_CompleteReady(Owner, on_result, false)
            return
        }
        LLM_AuxSchedule(Owner,
            () => _LLMRemote_PollReady(Http, on_result, start_tick,
                timeout_ms, Owner), -LLM_REMOTE_READY_PING_POLL_MS)
        return
    }
    status := 0
    try status := Http.Status
    ; A validation caller tells a refused key (401/403) from a silent endpoint.
    Owner["http_status"] := status
    if (Owner is Map) && Owner.Get("listing", false) {
        ; A model listing reads the body the probe already holds; malformed
        ; source bytes are no listing.
        if Http is CurlAsyncRequest && !Http.ResponseEncodingValid {
            _LLMRemote_CompleteReady(Owner, on_result, false)
            return
        }
        Body := ""
        try Body := Http.ResponseText
        _LLMRemote_CompleteReady(Owner, on_result, Map("status", status, "body", Body))
        return
    }
    if (Owner is Map) && Owner.Get("local_server", false) {
        ; Managed JSON must reject malformed source bytes before parsing the
        ; generic facade's repaired text. Legacy readiness adapters stay typed.
        if Http is CurlAsyncRequest && !Http.ResponseEncodingValid {
            _LLMRemote_CompleteReady(Owner, on_result, false)
            return
        }
        Body := ""
        try Body := Http.ResponseText
        Models := LocalServerAuthModelsReceipt(Map("ok", status == 200, "status", status, "body", Body))
        _LLMRemote_CompleteReady(Owner, on_result, Models is Array)
        return
    }
    _LLMRemote_CompleteReady(Owner, on_result, status >= 200 and status < 300)
}




; ============================================
; ============================================
; ======= 3/ Internal helpers ===============
; ============================================
; ============================================

; The shape of the shared prompt_builder_core.build_messages, as _LLM_Ollama_BuildMessages:
; the instructions, with an empty {context}, are the system turn and the typed
; text the user turn, last in the prompt, so a provider's prompt cache keeps the
; instruction block across triggers. The raw profile ("{context}") has no system turn.
_LLMRemote_BuildRequestContext(system_prompt, full_text, tail_text) {
    sys := system_prompt
    user := full_text
    if (InStr(sys, "PREFIX") and InStr(sys, "TAIL")) {
        user := Format('PREFIX: "{1}"`nTAIL: "{2}"', full_text, tail_text)
    } else if InStr(sys, "{context}") {
        sys := StrReplace(sys, "{context}", "")
    }
    if Trim(sys, " `t`r`n") == ""
        sys := ""
    return Map("system", sys, "user", user)
}

_LLMRemoteEntryGet(Entry, Key, Default := "") {
    if (Entry is Map) {
        return Entry.Has(Key) ? Entry[Key] : Default
    }
    try {
        return Entry.%Key%
    } catch {
        return Default
    }
}

; URL builder. Gemini bakes the model + API key into the path (no Authorization
; header), so it needs a custom shape. OpenAI / Anthropic / OpenAI-compat all
; use POST against a fixed endpoint with the model in the JSON payload.
_LLMRemoteBuildUrl(BaseUrl, Fmt, Token, Model) {
    Trimmed := RTrim(BaseUrl, "/")
    if (Fmt == "anthropic") {
        return Trimmed . "/messages"
    }
    if (Fmt == LLM_AGENT_FORMAT)
        return Trimmed . LLM_AGENT_PATH
    if (Fmt == "decisions") {
        ; A decisions provider's base_url is its full endpoint.
        return BaseUrl
    }
    if (Fmt == "backboard") {
        ; Backboard's routes (/assistants, /threads/messages) hang off the
        ; base; remote_formats.ahk writes each one.
        return Trimmed
    }
    if (Fmt == "gemini") {
        ; Gemini's path is /models/<model>:generateContent?key=<token>.
        ; Google API keys are alphanumeric + dash + underscore (URL-safe by
        ; construction), so we send the token raw. An earlier version tried
        ; to call ``Shlwapi\UrlEscapeW`` with a broken signature AND then
        ; used ``Token`` instead of the (never-produced) escaped value — the
        ; whole branch was dead code that fortunately happened to do the
        ; right thing in practice. Replaced by an explicit comment so the
        ; intent is obvious to future readers.
        return Trimmed . "/models/" . Model . ":generateContent?key=" . Token
    }
    ; Default OpenAI Chat Completions shape.
    return Trimmed . "/chat/completions"
}

; Sets the per-provider auth headers on a WinHTTP request. Gemini's auth is in
; the query string; everything else uses a header.
_LLMRemoteSetAuthHeaders(Http, Format, Token) {
    global LLM_BACKBOARD_KEY_HEADER, LLM_DECISIONS_KEY_HEADER
    if (Format == "anthropic") {
        if (Token != "")
            Http.SetRequestHeader("x-api-key", Token)
        Http.SetRequestHeader("anthropic-version", "2023-06-01")
        return
    }
    if (Format == "gemini") {
        ; Token is in the URL; nothing to set on the header.
        return
    }
    if (Format == "backboard") {
        if (Token != "")
            Http.SetRequestHeader(LLM_BACKBOARD_KEY_HEADER, Token)
        return
    }
    if (Format == "decisions") {
        if (Token != "")
            Http.SetRequestHeader(LLM_DECISIONS_KEY_HEADER, LLM_RemoteFormats_DecisionsKeyValue(Token))
        return
    }
    ; OpenAI / OpenAI-compatible all use bearer auth.
    if (Token != "") {
        Http.SetRequestHeader("Authorization", "Bearer " . Token)
    }
}

; Build the JSON payload for the chosen provider format. Each branch produces a
; minimal-but-correct body: a single system message + a single user message,
; plus the temperature. Streaming is intentionally OFF so the call is a single
; request/response round-trip (matches Ollama's non-streaming path).
; The parameter is named ``Fmt`` (not ``Format``) on purpose: AHK v2 lets a
; parameter name shadow the built-in ``Format()`` function, and we need the
; built-in available below to render the JSON payload templates. Using
; ``Format`` as a parameter would silently break every API request — the
; call ``Format("{:.2f}", ...)`` would try to invoke the parameter (a
; string, e.g. "openai") as a function and throw at runtime.
; @param {Map} Extras - Per-model body fields from the catalogue
;   (model_extras), merged into OpenAI-shape payloads only. Anthropic and
;   Gemini branches never receive them: an unknown field can fail those
;   endpoints, and each extra is documented for one provider model.
; @param {Map} RequestFields - Body fields of a local server (local_servers.json
;   request_fields, name -> validated JSON source text), merged into
;   OpenAI-shape payloads after the extras and never over a field already set.
_LLMRemoteBuildPayload(Fmt, Model, SystemPrompt, UserText, Temperature, max_tokens := "", Extras := Map(), RequestFields := Map()) {
    SysEsc  := _LLMRemoteJsonEscape(SystemPrompt)
    UserEsc := _LLMRemoteJsonEscape(UserText)
    ModelEsc := _LLMRemoteJsonEscape(Model)
    ; Messages sampling has a narrower protocol domain than the shared
    ; diversity policy; a valid configured temperature must still fit its wire.
    SamplingTemperature := Fmt == "anthropic" ? Min(1.0, Max(0.0, Temperature)) : Temperature
    Temp := Format("{:.2f}", SamplingTemperature)
    ; Output-token cap threaded from the shared PromptBuilder budget. The number
    ; is never re-declared here: an unset ("") or out-of-range value resolves to
    ; PB_DEFAULT_MAX_TOKENS — the single shared constant (codegen'd from the
    ; domain DEFAULT_MAX_TOKENS) the engine also threads. One source, no literal.
    MaxTok := (max_tokens is Number and max_tokens > 0) ? Integer(max_tokens) : PB_DEFAULT_MAX_TOKENS

    if (Fmt == "anthropic") {
        ; Anthropic Messages API: top-level ``system`` field, ``messages`` is
        ; user/assistant turns only. ``max_tokens`` is REQUIRED by Anthropic.
        SysField := (SystemPrompt != "") ? Format('"system":"{1}",', SysEsc) : ""
        return Format('{"model":"{1}",{2}"messages":[{"role":"user","content":"{3}"}],"max_tokens":{5},"temperature":{4}}',
            ModelEsc, SysField, UserEsc, Temp, MaxTok)
    }
    if (Fmt == "gemini") {
        ; Gemini wraps the system instruction in ``systemInstruction`` and the
        ; user turn in ``contents.parts.text``.
        SysField := (SystemPrompt != "") ? Format('"systemInstruction":{"parts":[{"text":"{1}"}]},', SysEsc) : ""
        return "{" . SysField . Format('"contents":[{"role":"user","parts":[{"text":"{1}"}]}],"generationConfig":{"temperature":{2},"maxOutputTokens":{3}}}',
            UserEsc, Temp, MaxTok)
    }
    if (Fmt == LLM_AGENT_FORMAT)
        return LLM_RemoteFormats_AgentBody(Model, SystemPrompt, UserText, MaxTok, Temp)
    ; OpenAI Chat Completions shape — covers OpenAI itself plus every
    ; OpenAI-compatible endpoint (Groq, OpenRouter, LM Studio, vLLM, …).
    ; Catalogue extras render generically from data: no per-model literal may
    ; ever be restated here (single-sourced in api_providers.json).
    ExtraFrag := ""
    if (Extras is Map) {
        for Field, Val in Extras {
            if (Type(Field) != "String" || !RegExMatch(Field, "^[A-Za-z_][A-Za-z0-9_]*$"))
                continue
            if (Val is String)
                ExtraFrag .= Format(',"{1}":"{2}"', Field, _LLMRemoteJsonEscape(Val))
            else if (Val is Number)
                ExtraFrag .= Format(',"{1}":{2}', Field, Val)
        }
    }
    if (RequestFields is Map) {
        for Field, Source in RequestFields {
            Taken := (Extras is Map && Extras.Has(Field))
            for Fixed in ["model", "messages", "temperature", "max_tokens", "stream"]
                Taken := Taken || (Field == Fixed)
            if !Taken
                ExtraFrag .= "," . JsonStringLiteral(Field) . ":" . Source
        }
    }
    SysMessage := (SystemPrompt != "") ? Format('{"role":"system","content":"{1}"},', SysEsc) : ""
    return Format('{"model":"{1}","messages":[{2}{"role":"user","content":"{3}"}],"temperature":{4},"max_tokens":{5},"stream":false{6}}',
        ModelEsc, SysMessage, UserEsc, Temp, MaxTok, ExtraFrag)
}

; The reasoning control of every model family (thinking_off.json), loaded with
; the catalogue. An unreadable table is logged and turns nothing off: no guess.
global LLM_THINKING_FAMILIES := []

; Fields a provider refused for a model (HTTP 400 naming them), by
; "<provider>|<model>" -> Map of field names: later requests never send them.
; Read from the local state store at the first request (0 until then).
global _LLM_ThinkingRefused := 0

; Storage key of the refused thinking fields, in the local state store
global LLM_THINKING_REFUSED_KEY := "llm_thinking_refused"

; Prediction ids whose request was sent once more after a refused thinking
; field: original id -> the retry's id, so a cancel reaches the retry
global _LLM_Remote_RetryOf := Map()

; Epoch seconds, the clock the refusal store is stamped with.
_LLMRemoteEpochNow() {
    return DateDiff(A_NowUTC, "19700101000000", "Seconds")
}

; The refusal store, read from the local state store on first use.
_LLMRemoteThinkingRefused() {
    global _LLM_ThinkingRefused, LLM_THINKING_REFUSED_KEY
    if (_LLM_ThinkingRefused is Map)
        return _LLM_ThinkingRefused
    Stored := ""
    try Stored := ST_Get(LLM_THINKING_REFUSED_KEY, "")
    catch as Err
        try LoggerError("LLM.remote", "The refused thinking fields could not be read ({1}); they are learned again.", Err.Message)
    global LLM_THINKING_FAMILIES
    ; No families table: nothing is remembered
    Expiry := LLM_THINKING_FAMILIES.HasOwnProp("ExpirySec") ? LLM_THINKING_FAMILIES.ExpirySec : 0
    _LLM_ThinkingRefused := LLM_ThinkingOffRefusalsParse(Stored, _LLMRemoteEpochNow(), Expiry, &Dropped)
    if (Dropped > 0)
        try LoggerWarn("LLM.remote", "{1} malformed refused thinking field entr(ies) dropped.", Dropped)
    return _LLM_ThinkingRefused
}

_LLMRemote_LoadThinkingFamilies() {
    global LLM_THINKING_FAMILIES, _SharedDir
    try LLM_THINKING_FAMILIES := LLM_ThinkingOffParseFamilies(
        FileRead(_SharedDir . "\ai\data\thinking_off.json", "UTF-8"))
    catch as Err {
        LLM_THINKING_FAMILIES := []
        try LoggerError("LLM.remote", "thinking_off.json is unreadable ({1}) — no request turns thinking off.", Err.Message)
    }
}

; The think value of an Ollama chat body for a model (thinking_off.json): false,
; or the effort level of a family that ignores false (gpt-oss).
; @param {String} Model The Ollama model tag.
; @returns {String} Its JSON source: false or a quoted level.
LLM_OllamaThink(Model) {
    global LLM_THINKING_FAMILIES
    Think := LLM_ThinkingOffOllamaThink(LLM_THINKING_FAMILIES, String(Model))
    if (Think != "false")
        try LoggerDebug("LLM.remote", "Ollama think for model {1}: {2}.", Model, Think)
    return Think
}

; The capability listings by provider id (model_capabilities.ahk cache)
global _LLM_RemoteCapabilities := Map()

; The capability check of one provider's model for the resolver.
; @param {String} ProviderId
; @param {String} Model
; @returns {Func|Integer} (Kind, Level, Template) -> Boolean, 0 when the
;     provider has no listing or the listing says nothing of the model.
_LLMRemoteCapabilityLacks(ProviderId, Model) {
    global LLM_THINKING_FAMILIES, _LLM_RemoteCapabilities
    if !LLM_THINKING_FAMILIES.HasOwnProp("Capability")
            || !LLM_THINKING_FAMILIES.Capability["providers"].Has(ProviderId)
        return 0
    Record := LLM_ModelCapsRecord(LLM_ModelCapsRecords(_LLM_RemoteCapabilities, ProviderId), Model)
    if !(Record is Map)
        return 0
    return _LLMRemoteCapabilityLacksOne.Bind(Record, ProviderId, Model)
}

_LLMRemoteCapabilityLacksOne(Record, ProviderId, Model, Kind, Level, Template) {
    Lacking := LLM_ModelCapsLacks(Record, Kind, Level, Template)
    if Lacking
        try LoggerDebug("LLM.remote", "Model {1} of provider '{2}' lacks the {3} control (its listing): skipped.",
            Model, ProviderId, Kind)
    return Lacking
}

; Fetches a provider's capability listing when it is missing or stale: from a
; one-shot timer and with its own auxiliary owner, so the request that asked
; for it is never delayed. A failed fetch keeps the old listing.
; @param {Map} Resolved _LLMRemoteResolveEntry's record (provider, address, key).
; @returns {Boolean} True when a fetch was scheduled.
_LLMRemoteRefreshCapabilities(Resolved) {
    global LLM_THINKING_FAMILIES, _LLM_RemoteCapabilities
    ProviderId := Resolved.Get("Provider", "")
    if !LLM_THINKING_FAMILIES.HasOwnProp("Capability")
        return false
    Config := LLM_THINKING_FAMILIES.Capability
    if !Config["providers"].Has(ProviderId)
            || !LLM_ModelCapsNeedsFetch(_LLM_RemoteCapabilities, ProviderId, _LLMRemoteEpochNow(), Config["ttl_sec"])
        return false
    Listing := Config["providers"][ProviderId]
    LLM_ModelCapsBegin(_LLM_RemoteCapabilities, ProviderId)
    SetTimer(_LLMRemoteFetchCapabilities.Bind(Resolved.Clone(), ProviderId, Listing,
        Config["page_query"].Get(Listing, "")), -1)
    return true
}

_LLMRemoteFetchCapabilities(Resolved, ProviderId, Listing, Query) {
    LoggerInfo("LLM.remote", "Capability listing of provider {1} requested.", ProviderId)
    try {
        Owner := LLM_AuxBegin("api_capabilities:" . ProviderId, Map("backend", "api",
            "endpoint", Resolved.Get("BaseUrl", ""), "identity", ProviderId))
        Owner["listing"] := true
        Owner["listing_query"] := Query
        LLM_RemoteIsReady_Async(Resolved, _LLMRemoteCapabilitiesDone.Bind(ProviderId, Listing), Owner)
    } catch as Err {
        LoggerWarn("LLM.remote", "Capability listing of provider {1} could not be sent ({2}).", ProviderId, Err.Message)
        LLM_ModelCapsFinish(_LLM_RemoteCapabilities, ProviderId, "", _LLMRemoteEpochNow())
    }
}

; Stores the listing answer the readiness poll delivered (false on any failure).
_LLMRemoteCapabilitiesDone(ProviderId, Listing, Answer) {
    global _LLM_RemoteCapabilities
    Records := ""
    Status := Answer is Map ? Answer.Get("status", 0) : 0
    if !(Status is Integer) || Status < 200 || Status >= 300 {
        LoggerWarn("LLM.remote", "Capability listing of provider {1} unavailable (status={2}): kept the old one.",
            ProviderId, Status)
    } else {
        Decoded := 0
        try Decoded := JsonParse(Answer.Get("body", ""))
        Records := LLM_ModelCapsParse(Listing, Decoded, &Reason)
        if (Records is Map)
            LoggerInfo("LLM.remote", "Capability listing of provider {1}: {2} model(s) described.",
                ProviderId, Records.Count)
        else
            LoggerWarn("LLM.remote", "Capability listing of provider {1} could not be read ({2}).", ProviderId, Reason)
    }
    LLM_ModelCapsFinish(_LLM_RemoteCapabilities, ProviderId, Records, _LLMRemoteEpochNow())
}

; Turns the model's reasoning off in a request body: its family's control
; (thinking_off.json) through the provider's thinking_dialect
; (_shared/ai/data/thinking_off.ahk). A field the body already sets wins.
; @param {Map} Resolved _LLMRemoteResolveEntry's record.
; @param {String} Body The JSON body.
; @param {VarRef} Added Receives the paths added, for _LLMRemoteThinkingRefusal.
; @returns {String} The body.
_LLMRemoteApplyThinkingOff(Resolved, Body, &Added := "") {
    global LLM_THINKING_FAMILIES, _LLM_ThinkingRefused
    Model := Resolved.Get("Model", "")
    Provider := Resolved.Get("Provider", "")
    Result := LLM_ThinkingOffApply(LLM_THINKING_FAMILIES, Resolved.Get("ThinkingDialect", Map()), Model, Body,
        _LLMRemoteThinkingRefused().Get(Provider . "|" . Model, ""), &Family, &Kind, &Added,
        _LLMRemoteCapabilityLacks(Provider, Model))
    _LLMRemoteRefreshCapabilities(Resolved)
    if (Added.Length > 0)
        try LoggerDebug("LLM.remote", "Thinking off: family {1} applies to model {2} through provider '{3}' ({4}).",
            Family, Model, Provider, Kind)
    ; These models answer HTTP 400 to any temperature but the default
    if LLM_ThinkingOffDefaultSamplingOnly(LLM_THINKING_FAMILIES, Model)
            && JsonObjectMemberSpans(Result).Has("temperature") {
        Result := LLM_ThinkingOffStrip(Result, [["temperature"]], "temperature")
        try LoggerDebug("LLM.remote", "Model {1} accepts only the default sampling: no temperature is sent.", Model)
    }
    return Result
}

; When a provider answered HTTP 400 naming a field _LLMRemoteApplyThinkingOff
; added, remembers that field as refused for the provider and model and
; removes it from the body, so the caller can send the request once more.
; @param {Map} Resolved The request's resolved entry.
; @param {Map} Info _LLMRemote_FailInfo's record.
; @param {Array} Added The paths added.
; @param {VarRef} Body The JSON body, rewritten without the field.
; @returns {Boolean} True when a refused field was removed.
_LLMRemoteThinkingRefusal(Resolved, Info, Added, &Body) {
    global LLM_THINKING_REFUSED_KEY
    if !(Info is Map)
        return false
    Field := LLM_ThinkingOffRefusedField(Info.Get("status", 0), Info.Get("message", ""), Added)
    if (Field == "")
        return false
    Refused := _LLMRemoteThinkingRefused()
    Provider := Resolved.Get("Provider", ""), Model := Resolved.Get("Model", "")
    if !LLM_ThinkingOffRecordRefusal(Refused, Provider, Model, Field, _LLMRemoteEpochNow()) {
        ; Skipped for this session all the same; only the restart forgets it
        Refused[Provider . "|" . Model] := Map(Field, _LLMRemoteEpochNow())
        try LoggerWarn("LLM.remote", "The refused thinking fields are full: '{1}' for model {2} is not remembered.", Field, Model)
    } else {
        Saved := false
        try Saved := ST_Set(LLM_THINKING_REFUSED_KEY, Refused)
        if !Saved
            try LoggerError("LLM.remote", "The refused thinking fields could not be saved; they hold until the next restart.")
    }
    Body := LLM_ThinkingOffStrip(Body, Added, Field)
    try LoggerWarn("LLM.remote", "Provider '{1}' refused the thinking field '{2}' for model {3}: sent once more without it, and never again.",
        Resolved.Get("Provider", ""), Field, Resolved.Get("Model", ""))
    return true
}

; Remembers that a prediction was sent once more, so cancelling its original id
; cancels the retry too.
; @param {Integer} Original The prediction's id.
; @param {Integer} Retry The retry's id.
_LLMRemoteRetryOf(Original, Retry) {
    global _LLM_Remote_RetryOf, _LLM_Remote_Async
    ; Dispatch may complete or cancel inline, before it returns its child id.
    ; Only a still-live child can acquire new cancellation custody.
    PreviousCritical := Critical("On")
    try {
        if Retry && _LLM_Remote_Async.Has(Retry) && !_LLM_Remote_Async[Retry]["cancelled"]
            _LLM_Remote_RetryOf[Original] := Retry
    } finally Critical(PreviousCritical)
    return Retry
}

; A request's failure callback that first gives a refused thinking field one
; more chance: State holds "resolved", "added", "body", "send" (Body, Fail)
; and "retried".
_LLMRemoteThinkingRetryFail(State, OriginalFail, Args*) {
    if !State["retried"] && State["body"] != "" && Args.Length > 0 {
        Body := State["body"]
        if _LLMRemoteThinkingRefusal(State["resolved"], Args[1], State["added"], &Body) {
            State["retried"] := true
            State["send"].Call(Body, OriginalFail)
            return
        }
    }
    if HasMethod(OriginalFail, "Call")
        OriginalFail.Call(Args*)
}

; Completes a body its caller wrote whole (the screen reading, the AI agent)
; as a prediction's: a local server's request_fields of local_servers.json
; (OpenAI shape), then the model family's thinking control. Bodies of other
; formats (Backboard, decisions) are not chat bodies and pass unchanged.
; @param {Map} Resolved _LLMRemoteResolveEntry's record.
; @param {String} Body The JSON body.
; @param {VarRef} Added Receives the paths the thinking control added.
; @returns {String} The body.
_LLMRemoteCompleteBody(Resolved, Body, &Added := "") {
    Added := []
    Fmt := Resolved.Get("Format", "")
    if (Fmt != "openai" && Fmt != "anthropic" && Fmt != "gemini")
        return Body
    Fields := Resolved.Get("RequestFields", Map())
    if (Fmt == "openai" && Fields is Map && Fields.Count > 0) {
        Source := ""
        for Name, Value in Fields
            Source .= (Source == "" ? "" : ",") . JsonStringLiteral(Name) . ":" . Value
        Body := LLM_ThinkingOffMerge(Body, "{" . Source . "}")
    }
    return _LLMRemoteApplyThinkingOff(Resolved, Body, &Added)
}

; Parse one immutable provider root and classify both the completion and usage
; owned by that root. Canonical containers own an empty result too: falling back
; after ``content:null`` or an empty parts array would promote reasoning/metadata
; decoys that are not assistant output. Compatibility extraction is allowed only
; for valid JSON maps that carry no canonical container and no provider error.
_LLMRemoteClassifyResponse(Format, Body, Model := "", Secrets := []) {
    global LLM_REMOTE_RAW_FORMATS
    Result := Map(
        "ok", false, "valid_json", false, "recognized", false,
        "text", "", "usage", _LLMRemoteEmptyUsage(), "reason", "empty_body",
        "server_message", "")
    if (Body == "")
        return Result
    try Root := JsonParse(Body)
    catch {
        Result["reason"] := "malformed_json"
        return Result
    }
    Result["valid_json"] := true
    if !(Root is Map) {
        Result["reason"] := "unsupported_json_root"
        return Result
    }
    ; Provider error text for the user: error.message (OpenAI / Anthropic /
    ; Gemini shape), else a top-level message (Cerebras error shape). Content
    ; decoys are never messages. Trimmed: a popup is not a log viewer. A provider
    ; may repeat the key it refuses: it is masked before the message is kept.
    ServerMsg := ""
    if (Root.Has("error") && Root["error"] is Map && Root["error"].Has("message")
        && Root["error"]["message"] is String)
        ServerMsg := Root["error"]["message"]
    else if (Root.Has("message") && Root["message"] is String)
        ServerMsg := Root["message"]
    else if (LLM_REMOTE_RAW_FORMATS.Has(Format) && Root.Has("detail") && Root["detail"] is String)
        ServerMsg := Root["detail"]
    ServerMsg := Redact_MaskSent(ServerMsg, Secrets)
    if (StrLen(ServerMsg) > 200)
        ServerMsg := TextHeadWithinUnits(ServerMsg, 200) . "..."
    Result["server_message"] := ServerMsg
    ; Backboard and decisions answers are no chat completion: the caller reads
    ; the decoded object (remote_formats.ahk), so the body itself is the text.
    if LLM_REMOTE_RAW_FORMATS.Has(Format) {
        Result["recognized"] := true
        if Root.Has("error") {
            Result["reason"] := "provider_error"
            return Result
        }
        Result["text"] := Body
        Result["ok"] := true
        Result["reason"] := "completion"
        return Result
    }
    State := _LLMRemoteParseStructuredRootState(Format, Root)
    Result["recognized"] := State["recognized"]
    Result["usage"] := _LLMRemoteExtractUsageRoot(Format, Root, Model)
    if State["recognized"]
        Result["text"] := State["text"]
    else
        Result["text"] := _LLMRemoteParseResponseRegex(Format, Body)
    Result["ok"] := Result["text"] != ""
    Result["reason"] := Result["ok"] ? "completion"
        : (State["recognized"] ? State["reason"] : "unsupported_shape")
    ; A body carrying a provider message is a provider verdict, not an
    ; unknown shape — even without an "error" envelope (Cerebras 4xx).
    if (!Result["ok"] && Result["reason"] == "unsupported_shape"
        && Result["server_message"] != "")
        Result["reason"] := "provider_error"
    return Result
}

_LLMRemoteParseResponse(Format, Body) {
    return _LLMRemoteClassifyResponse(Format, Body)["text"]
}

_LLMRemoteParseStructuredRootState(Format, Root) {
    if (Format == LLM_AGENT_FORMAT) {
        if LLM_RemoteFormats_AgentFailed(Root)
            return Map("recognized", true, "text", "", "reason", "provider_error")
        if !LLM_RemoteFormats_AgentText(Root, &AgentText)
            return Map("recognized", false, "text", "", "reason", "unsupported_shape")
        return Map("recognized", true, "text", AgentText, "reason", "canonical_empty")
    }
    if Root.Has("error")
        return Map("recognized", true, "text", "", "reason", "provider_error")
    if (Format == "anthropic") {
        if !Root.Has("content")
            return Map("recognized", false, "text", "", "reason", "unsupported_shape")
        if Root["content"] is Array {
            Text := ""
            for _, Block in Root["content"] {
                if !(Block is Map)
                    return Map("recognized", true, "text", "", "reason", "canonical_empty")
                Kind := Block.Get("type", 0)
                if !(Kind is String) || StrCompare(Kind, "text", true) != 0
                    continue
                if Type(Block.Get("text", 0)) != "String"
                    return Map("recognized", true, "text", "", "reason", "canonical_empty")
                Text .= Block["text"]
            }
            return Map("recognized", true, "text", Text, "reason", "canonical_empty")
        }
        return Map("recognized", true, "text", "", "reason", "canonical_empty")
    }
    if (Format == "gemini") {
        if !Root.Has("candidates")
            return Map("recognized", false, "text", "", "reason", "unsupported_shape")
        if Root["candidates"] is Array and Root["candidates"].Length {
            Candidate := Root["candidates"][1]
            if (Candidate is Map) and Candidate.Has("content") and (Candidate["content"] is Map) {
                Content := Candidate["content"]
                if Content.Has("parts") and (Content["parts"] is Array) {
                    Text := ""
                    for _, Part in Content["parts"] {
                        if !(Part is Map)
                            return Map("recognized", true, "text", "", "reason", "canonical_empty")
                        if Part.Has("thought") && Part["thought"] == true
                            continue
                        if !Part.Has("text")
                            continue
                        if Type(Part["text"]) != "String"
                            return Map("recognized", true, "text", "", "reason", "canonical_empty")
                        Text .= Part["text"]
                    }
                    return Map("recognized", true, "text", Text, "reason", "canonical_empty")
                }
            }
        }
        return Map("recognized", true, "text", "", "reason", "canonical_empty")
    }
    if !Root.Has("choices")
        return Map("recognized", false, "text", "", "reason", "unsupported_shape")
    if Root["choices"] is Array and Root["choices"].Length {
        Choice := Root["choices"][1]
        if (Choice is Map) and Choice.Has("message") and (Choice["message"] is Map) {
            Message := Choice["message"]
            if Message.Has("content") {
                Content := Message["content"]
                Text := Type(Content) == "String" ? Content : ""
                if Content is Array {
                    ; Mistral's assistant content is a sequence: its ordinary
                    ; text chunks concatenate verbatim; thinking is separate.
                    ; A malformed text chunk cannot authorize a partial answer.
                    for Chunk in Content {
                        if !(Chunk is Map)
                            return Map("recognized", true, "text", "", "reason", "canonical_empty")
                        Kind := Chunk.Get("type", 0)
                        if !(Kind is String) || StrCompare(Kind, "text", true) != 0
                            continue
                        if Type(Chunk.Get("text", 0)) != "String"
                            return Map("recognized", true, "text", "", "reason", "canonical_empty")
                        Text .= Chunk["text"]
                    }
                }
                return Map("recognized", true, "text", Text, "reason", "canonical_empty")
            }
        }
    }
    return Map("recognized", true, "text", "", "reason", "canonical_empty")
}

; Compatibility extraction is intentionally limited to syntactically valid
; JSON maps without a canonical response container or provider-error envelope.
; The texts repeat possessively: one that can be tried again keeps one level of
; memory for each character, and a long answer raises « PCRE execution error ».
_LLMRemoteParseResponseRegex(Format, Body) {
    ; An Agent API answer without its output array holds no answer anywhere.
    if (Format == LLM_AGENT_FORMAT)
        return ""
    if (Format == "anthropic") {
        ; { "content": [ { "type": "text", "text": "..." } ], ... }
        if RegExMatch(Body, 'm)"text"\s*:\s*"((?:[^"\\]++|\\.)*+)"', &m)
            return _LLMRemoteJsonUnescape(m[1])
        return ""
    }
    if (Format == "gemini") {
        ; { "candidates": [ { "content": { "parts": [ { "text": "..." } ] } } ] }
        if RegExMatch(Body, 'm)"text"\s*:\s*"((?:[^"\\]++|\\.)*+)"', &m)
            return _LLMRemoteJsonUnescape(m[1])
        return ""
    }
    ; OpenAI shape: { "choices": [ { "message": { "content": "..." } } ] }
    if RegExMatch(Body, 'm)"content"\s*:\s*"((?:[^"\\]++|\\.)*+)"', &m)
        return _LLMRemoteJsonUnescape(m[1])
    return ""
}

; Escapes a string for embedding between caller-owned JSON quotes.
_LLMRemoteJsonEscape(s) {
    return JsonStringContents(s)
}

; Decodes captured contents from a valid provider JSON string token.
_LLMRemoteJsonUnescape(s) {
    return JsonStringDecodeContents(s)
}

; ============================================
; ======= 4/ Shared catalogue loader =========
; ============================================

_LLMRemote_CatalogDescriptorIsValid(providerId, desc) {
    global LLM_REMOTE_CATALOG_FORMATS
    if !(desc is Map)
        return false
    for req in ["label", "base_url", "default_model", "format"] {
        if (!desc.Has(req) or Type(desc[req]) != "String")
            return false
    }

    label := desc["label"]
    baseUrl := desc["base_url"]
    defaultModel := desc["default_model"]
    descFormat := desc["format"]
    if (Trim(label) = "" or !LLM_REMOTE_CATALOG_FORMATS.Has(descFormat))
        return false

    ; The compatibility row is a user-supplied endpoint/model template. Every
    ; shipped concrete provider must be immediately usable from the catalogue,
    ; except that a per-account address (a template the add-entry form fills)
    ; leaves the model to the user.
    Template := ApiUrlTemplateFields(baseUrl)
    if !Template["valid"]
        return false
    if (providerId != "openai_compat" and (Trim(baseUrl) = ""
            or (Template["fields"].Length = 0 and Trim(defaultModel) = "")))
        return false
    if (baseUrl != "" and !RegExMatch(baseUrl, "i)^https?://[^[:space:]]+$"))
        return false
    return true
}


_LLMRemote_CatalogPriceIsValid(value) {
    ; JsonParse normally produces finite doubles, but keep the publication
    ; boundary explicit so an alternate decoder/test port cannot inject NaN or
    ; infinity into the later arithmetic callback.
    return value is Number and value >= 0 and value <= 1.7976931348623157e308
}

; Projects local_servers.json request_fields into name -> exact JSON source.
; The source text travels verbatim because JsonParse decodes JSON booleans as
; 0/1, and a chat template's enable_thinking must stay the literal false.
; Documentation keys start with _; a field that is not plain JSON (arrays,
; null, empty objects) is dropped alone, as the shared Lua policy does. A
; missing or non-object request_fields projects no field.
; @param {Map} Document JsonParseWithMemberSpans(local_servers.json text, []):
;     each field's source comes from its span and its value from the decoded
;     root, so no slice of the text is walked again.
_LLMRemote_LocalRequestFields(Document) {
    Fields := Map()
    Members := Document["members"]
    if !(Members is Map) || !Members.Has("request_fields") || Members["request_fields"]["kind"] != "object"
        return Fields
    ; Both keep the last of two equal keys, so a name has one value in each
    Decoded := Document["root"]["request_fields"]
    for Name, Span in Members["request_fields"]["members"] {
        if !RegExMatch(Name, "^[A-Za-z][A-Za-z0-9_]*$")
            continue
        if _LLMRemote_RequestValueIsPlain(Decoded[Name])
            Fields[Name] := Span["text"]
    }
    return Fields
}

; True for a JSON scalar or a non-empty object of identifier keys holding them.
_LLMRemote_RequestValueIsPlain(Value) {
    if (Value is String || Value is Number)
        return true
    if !(Value is Map) || Value.Count == 0
        return false
    for Key, Nested in Value {
        if (Type(Key) != "String" || !RegExMatch(Key, "^[A-Za-z_][A-Za-z0-9_]*$"))
            return false
        if !_LLMRemote_RequestValueIsPlain(Nested)
            return false
    }
    return true
}

; Normalizes the optional per-provider model_extras section (Map model id ->
; Map field -> value) into publishable tables. Fail-closed per piece: doc
; keys, non-map models, non-scalar values and field names that would break
; JSON are dropped with the provider still loading — a bad extra must never
; disable a whole provider. Values are strings or numbers (JsonParse decodes
; JSON booleans as 0/1, which travel as numbers).
_LLMRemote_NormalizeModelExtras(Raw) {
    Norm := Map()
    if !(Raw is Map)
        return Norm
    for Model, Fields in Raw {
        if (Type(Model) != "String" || Model == "" || SubStr(Model, 1, 1) == "_")
            continue
        if !(Fields is Map)
            continue
        Kept := Map()
        for Field, Val in Fields {
            if (Type(Field) != "String" || !RegExMatch(Field, "^[A-Za-z_][A-Za-z0-9_]*$"))
                continue
            if (Val is String || Val is Number)
                Kept[Field] := Val
        }
        if (Kept.Count > 0)
            Norm[Model] := Kept
    }
    return Norm
}

/**
 * Loads provider descriptors + model prices from _shared/ai/data/api_providers.json.
 * Fail-fast when the file is missing or malformed — same contract as the HS twin.
 */
; Validates the shared Test-API probe section. Soft-degrade like the HS twin:
; a malformed section disables only the Test-API action (loud refusal at
; click time), never the remote backend and its predictions.
_LLMRemote_CatalogTestRequestIsValid(req) {
    if !(req is Map)
        return false
    if !(req.Has("system_prompt") and req["system_prompt"] is String)
        return false
    if !(req.Has("user_text") and req["user_text"] is String)
        return false
    if (req["system_prompt"] == "" or req["user_text"] == "")
        return false
    if !(req.Has("temperature") and (req["temperature"] is Integer or req["temperature"] is Float))
        return false
    if (req["temperature"] < 0 or req["temperature"] > 2)
        return false
    if !(req.Has("max_tokens") and (req["max_tokens"] is Integer))
        return false
    if (req["max_tokens"] < 1 or req["max_tokens"] > 64)
        return false
    return true
}

; Validates the shared decisions probe section: a non-empty state and at least
; one question, each with a type and instructions. Soft-degrade like
; test_request: a malformed section disables only the Test action of a
; decisions entry.
_LLMRemote_CatalogDecisionsTestIsValid(Section) {
    if !(Section is Map)
        return false
    State := Section.Get("state", "")
    if !(State is String) || State == ""
        return false
    Questions := Section.Get("questions", "")
    if !(Questions is Map) || Questions.Count == 0
        return false
    for QuestionId, Question in Questions {
        if !(Question is Map)
            return false
        for Field in ["type", "instructions"] {
            Value := Question.Get(Field, "")
            if !(Value is String) || Value == ""
                return false
        }
    }
    return true
}

_LLMRemote_LoadCatalog() {
    global LLM_API_PROVIDERS, LLM_API_PROVIDER_ORDER, LLM_REMOTE_MODEL_PRICES, LLM_REMOTE_TEST_REQUEST, _SharedDir
    global LLM_LOCAL_API_SERVERS, LLM_LOCAL_SERVER_DISCOVERY, LLM_LOCAL_SERVER_IDENTITIES
    global LLM_REMOTE_DECISIONS_TEST
    path := _SharedDir . "\ai\data\api_providers.json"
    if !FileExist(path)
        throw Error("api_providers.json not found at " . path)
    ; One decode validates the text and finds each provider's source: thinking_off
    ; travels as JSON source (JsonParse decodes booleans as 0/1), and walking the
    ; text again for it cost about 50 ms of the boot (perf-ai-catalogue-walks-2026-11-18).
    try {
        text := FileRead(path, "UTF-8")
        Document := JsonParseWithMemberSpans(text, ["providers"])
    } catch as err {
        throw Error("api_providers.json parse failed: " . err.Message)
    }
    root := Document["root"]
    if !(root is Map)
        throw Error("api_providers.json root must be an object")
    order := root.Has("provider_order") ? root["provider_order"] : ""
    providers := root.Has("providers") ? root["providers"] : ""
    prices := root.Has("model_prices") ? root["model_prices"] : ""
    if !(order is Array) or order.Length = 0
        throw Error("api_providers.json: provider_order must be a non-empty array")
    if !(providers is Map) or providers.Count = 0
        throw Error("api_providers.json: providers must be a non-empty object")
    if !(prices is Map)
        throw Error("api_providers.json: model_prices must be an object")

    candidateProviders := Map()
    candidateOrder := []
    seenProviders := Map()
    ; The checks above make providers an object, so the walk found its members
    ProviderSpans := Document["members"]
    for _, pid in order {
        if (Type(pid) != "String" or Trim(pid) = "")
            continue
        if seenProviders.Has(pid) {
            try LoggerWarn("LLM.remote", "api_providers.json: duplicate provider_order entry '{1}' skipped.", pid)
            continue
        }
        seenProviders[pid] := true
        if !providers.Has(pid) {
            try LoggerWarn("LLM.remote", "api_providers.json: unknown provider '{1}' skipped.", pid)
            continue
        }
        desc := providers[pid]
        if !_LLMRemote_CatalogDescriptorIsValid(pid, desc) {
            try LoggerWarn("LLM.remote", "api_providers.json: provider '{1}' has an invalid descriptor and was skipped.", pid)
            continue
        }
        try {
            Dialect := LLM_ThinkingOffParseDialectSpan(ProviderSpans[pid]["members"].Get("thinking_dialect", ""))
        } catch as ThinkingErr {
            ; A half-read dialect would let some models think: refuse the provider whole
            try LoggerError("LLM.remote", "api_providers.json: providers.{1}.thinking_dialect is invalid ({2}) — skipped.",
                pid, ThinkingErr.Message)
            continue
        }
        ; An auth block exchanges the key for a short-lived access token. A refused
        ; block refuses the provider whole: its key would go out as a Bearer. The
        ; address of a gemini-format request holds the credential and is written
        ; before the token arrives, so no such provider can exchange its key.
        Auth := ""
        if desc.Has("auth") {
            Auth := LLM_TokenExchange_Parse(desc["auth"], &AuthReason)
            if (AuthReason == "" && desc["format"] == "gemini")
                AuthReason := "a gemini-format provider cannot exchange its key"
            if (AuthReason != "") {
                try LoggerError("LLM.remote", "api_providers.json: providers.{1}.auth is invalid ({2}) — skipped.", pid, AuthReason)
                continue
            }
        }
        ; A refused block refuses the provider whole: its form could not ask the field.
        OptionalAddress := desc.Get("optional_address", "")
        OptionalProblem := ApiUrlTemplateOptionalProblem(OptionalAddress)
        if (OptionalProblem != "") {
            try LoggerError("LLM.remote", "api_providers.json: providers.{1}.optional_address is invalid ({2}) — skipped.", pid, OptionalProblem)
            continue
        }
        candidateProviders[pid] := Map(
            "Auth", Auth,
            "OptionalAddress", OptionalAddress,
            "ThinkingDialect", Dialect,
            "Label", desc["label"],
            "BaseUrl", desc["base_url"],
            "DefaultModel", desc["default_model"],
            "Format", desc["format"],
            "ModelExtras", _LLMRemote_NormalizeModelExtras(
                desc.Has("model_extras") ? desc["model_extras"] : Map()))
        candidateOrder.Push(pid)
    }

    LocalCatalogue := Map("order", [], "servers", Map())
    LocalRoot := 0
    LocalRequestFields := Map()
    LocalDialect := Map()
    try {
        LocalText := FSReadUtf8Exact(_SharedDir . "\ai\data\local_servers.json")
        ; One decode also returns every member's source: request_fields and
        ; thinking_dialect travel as JSON source, and validating the text whole
        ; twice more for them walked it three times (perf-ai-catalogue-walks-2026-11-18)
        LocalDocument := JsonParseWithMemberSpans(LocalText, [])
        LocalRoot := LocalDocument["root"]
        LocalCatalogue := LocalServerAuthCatalogue(LocalRoot, candidateProviders)
        LocalRequestFields := _LLMRemote_LocalRequestFields(LocalDocument)
        ; The family controls a local server carries, on top of request_fields
        try {
            LocalSpans := JsonDocumentMembers(LocalDocument)
            LocalDialect := LLM_ThinkingOffParseDialectSpan(LocalSpans.Get("thinking_dialect", ""))
        } catch as DialectErr {
            try LoggerError("LLM.remote", "local_servers.json thinking_dialect is invalid ({1}); only request_fields apply.", DialectErr.Message)
        }
    } catch as Err
        try LoggerError("LLM.remote", "The local API catalogue is unavailable; optional authentication is refused.")
    LocalDiscovery := Map()
    for Id in LocalCatalogue["order"] {
        Verdict := LocalServerPortsDescriptor(Id, LocalRoot["servers"][Id].Get("discovery", 0))
        if Verdict["descriptor"] is Map
            LocalDiscovery[Id] := Verdict["descriptor"]
        else
            try LoggerError("LLM.remote", "local_servers.json: {1}; that server is never probed.", Verdict["problem"])
    }
    ; A refused fingerprint leaves its row to its address's default row
    LocalFingerprints := LocalServerFingerprintParse(LocalRoot, LocalCatalogue["order"])
    for Reason in LocalFingerprints["errors"]
        try LoggerError("LLM.remote", "local_servers.json: {1}; that row is not fingerprinted.", Reason)
    LLM_LOCAL_SERVER_IDENTITIES := LocalFingerprints["identities"]
    for Id in LocalCatalogue["order"] {
        Desc := LocalCatalogue["servers"][Id]
        candidateProviders[Id] := Map("Label", Desc["label"], "BaseUrl", Desc["base_url"],
            ; local_servers.json request_fields turn every model's thinking off;
            ; its thinking_dialect adds a family's level on top
            "DefaultModel", "", "Format", "openai", "ModelExtras", Map(), "ThinkingDialect", LocalDialect,
            "RequestFields", LocalRequestFields)
        candidateOrder.Push(Id)
    }
    LLM_LOCAL_API_SERVERS := LocalCatalogue["servers"]
    LLM_LOCAL_SERVER_DISCOVERY := LocalDiscovery

    candidatePrices := _LLMRemoteAdmitPrices(prices)

    ; The probe section degrades soft, unlike the provider catalogue above:
    ; a missing or malformed test_request must disable only the Test-API
    ; action (which refuses loudly at click time), never the whole remote
    ; backend and its predictions.
    testReq := root.Has("test_request") ? root["test_request"] : ""
    candidateTestRequest := Map()
    if _LLMRemote_CatalogTestRequestIsValid(testReq) {
        candidateTestRequest := Map(
            "system_prompt", testReq["system_prompt"],
            "user_text", testReq["user_text"],
            "temperature", testReq["temperature"],
            "max_tokens", Integer(testReq["max_tokens"]))
    } else {
        try LoggerWarn("LLM.remote", "api_providers.json: test_request section missing or invalid — Test-API action disabled.")
    }

    DecisionsTest := root.Has("decisions_test") ? root["decisions_test"] : ""
    candidateDecisionsTest := Map()
    if _LLMRemote_CatalogDecisionsTestIsValid(DecisionsTest) {
        candidateDecisionsTest := Map(
            "state", DecisionsTest["state"],
            "questions", DecisionsTest["questions"])
    } else {
        try LoggerWarn("LLM.remote", "api_providers.json: decisions_test section missing or invalid — Test-API action disabled for decisions providers.")
    }

    ; Publish only the completely validated candidates. A failed/partial parse
    ; can never leak raw catalogue scalars to the menu or inference path.
    LLM_API_PROVIDERS := candidateProviders
    LLM_API_PROVIDER_ORDER := candidateOrder
    _LLMRemote_LoadThinkingFamilies()
    LLM_REMOTE_MODEL_PRICES := candidatePrices
    LLM_REMOTE_TEST_REQUEST := candidateTestRequest
    LLM_REMOTE_DECISIONS_TEST := candidateDecisionsTest
}

; AHK-05: a corrupt or user-edited api_providers.json must disable only the remote
; backend, not abort the whole driver boot. Mirror the graceful-degradation pattern
; used by _LLM_LoadPresets (../settings/models.ahk) and LLM_LoadProfilesJSON (../settings/profiles.ahk).
try _LLMRemote_LoadCatalog()
catch as _ApiProvidersLoadError {
	LLM_API_PROVIDERS := Map()
	LLM_API_PROVIDER_ORDER := []
	LLM_REMOTE_MODEL_PRICES := Map()
	LLM_REMOTE_TEST_REQUEST := Map()
	LLM_REMOTE_DECISIONS_TEST := Map()
	try LoggerError("LLM.remote", "api_providers.json load failed — remote API backend disabled: {1}.", _ApiProvidersLoadError.Message)
}





; =========================================
; =========================================
; ======= 5/ Provider Model Listing =======
; =========================================
; =========================================

; Bounds of the provider listings, pinned with _shared/ai/engine/api/model_listing.lua
; by _shared/tests/corpus/llm/api_model_listing_vectors.json (max_models,
; max_id_length, max_entries): a chosen id is written to the configuration and
; sent, and a page open lists at most max_entries entries, one at a time.
global LLM_API_LISTING_MAX_MODELS := 200
global LLM_API_LISTING_MAX_ID_LENGTH := 200
global LLM_API_LISTING_MAX_ENTRIES := 16

/**
 * Tells whether providers of one wire format list their models at <base>/models.
 * Port of api_model_listing.supported.
 * @param {String} Fmt Provider wire format.
 * @returns {Boolean}
 */
LLM_ApiListingSupported(Fmt) {
    return Fmt == "openai" || Fmt == "anthropic" || Fmt == "gemini" || Fmt == LLM_AGENT_FORMAT
}

/**
 * Tells whether one model id may become a page row: a non-empty string of at
 * most LLM_API_LISTING_MAX_ID_LENGTH UTF-8 bytes, without whitespace or
 * control characters. Port of api_model_listing.valid_id.
 * @param {Any} Id
 * @returns {Boolean}
 */
LLM_ApiListingValidId(Id) {
    global LLM_API_LISTING_MAX_ID_LENGTH
    return Id is String && Id != "" && StrPut(Id, "UTF-8") - 1 <= LLM_API_LISTING_MAX_ID_LENGTH
        && !RegExMatch(Id, "[\s\x00-\x1F\x7F]")
}

/**
 * Extracts the model ids of a decoded listing answer, sorted, unique and at
 * most LLM_API_LISTING_MAX_MODELS. Port of api_model_listing.model_ids.
 * @param {String} Fmt Provider wire format.
 * @param {Any} Decoded The JsonParse result of the answer.
 * @returns {Map} Map("ids", Array) or Map("reason", "unsupported"|"unreadable").
 */
LLM_ApiListingIds(Fmt, Decoded) {
    global LLM_API_LISTING_MAX_MODELS
    if !LLM_ApiListingSupported(Fmt)
        return Map("reason", "unsupported")
    Field := Fmt == "gemini" ? "models" : "data"
    List := Decoded is Map && Decoded.Has(Field) ? Decoded[Field] : 0
    if !(List is Array)
        return Map("reason", "unreadable")
    Seen := Map(), Joined := ""
    for Item in List {
        if !(Item is Map)
            continue
        Id := Item.Has("id") ? Item["id"] : (Item.Has("name") ? Item["name"] : 0)
        if (Fmt == "gemini" && Id is String && SubStr(Id, 1, 7) == "models/")
            Id := SubStr(Id, 8)
        if !LLM_ApiListingValidId(Id) || Seen.Has(Id)
            continue
        Seen[Id] := true
        Joined .= (Joined == "" ? "" : "`n") . Id
    }
    Ids := []
    for Id in StrSplit(Sort(Joined, "C"), "`n") {
        if Ids.Length >= LLM_API_LISTING_MAX_MODELS
            break
        Ids.Push(Id)
    }
    return Map("ids", Ids)
}

/**
 * Splits an entry's automatic name around its model, so each row of the entry
 * reads "<provider>/<row model><suffix>" and its typed-id row
 * "<provider><suffix>". Port of api_model_listing.name_parts.
 * @param {String} Name The entry's automatic name (_LLM_ApiEntryNames).
 * @param {String} Model The model its requests use.
 * @returns {Array} [Base, Suffix].
 */
LLM_ApiListingNameParts(Name, Model) {
    if (Model is String && Model != "") {
        At := InStr(Name, "/" . Model, true)
        if (At > 0) {
            Rest := SubStr(Name, At + StrLen(Model) + 1)
            if (Rest == "" || SubStr(Rest, 1, 2) == " (")
                return [SubStr(Name, 1, At - 1), Rest]
        }
    }
    return [Name, ""]
}

/**
 * The rows of one API entry: its provider's listed models, or the known ones
 * and a typed-id row with the listing's reason. Port of api_model_listing.plan.
 * @param {Map} View Map("model", configured, "default_model", provider default, "extras", Array,
 *     "format", provider wire format).
 * @param {Map|Integer} Listing 0 when never asked, else Map("state", "pending"|"listed"|"failed",
 *     "ids", Array, "reason", String).
 * @returns {Map} Map("models", Array of Map("model", "listed"), "typed_hint", String) — "" without a typed row.
 */
LLM_ApiListingPlan(View, Listing) {
    Models := [], Seen := Map()
    Add := (Id, Listed) => (LLM_ApiListingValidId(Id) && !Seen.Has(Id)
        ? (Seen[Id] := true, Models.Push(Map("model", Id, "listed", Listed))) : 0)
    Configured := View.Get("model", "")
    ; A decisions provider (Jev) answers typed questions, never a chat model.
    if (View.Get("format", "") == "decisions") {
        Add(Configured, false)
        return Map("models", Models, "typed_hint", "")
    }
    State := Listing is Map ? Listing.Get("state", "") : ""
    if (State == "listed" && Listing.Get("ids", 0) is Array && Listing["ids"].Length > 0) {
        Listed := Map()
        for Id in Listing["ids"]
            Listed[Id] := true
        if !(Configured is String) || !Listed.Has(Configured)
            Add(Configured, false)
        for Id in Listing["ids"]
            Add(Id, true)
        return Map("models", Models, "typed_hint", "")
    }
    Add(Configured, false)
    Add(View.Get("default_model", ""), false)
    Extras := ""
    for Id in View.Get("extras", [])
        if LLM_ApiListingValidId(Id)
            Extras .= (Extras == "" ? "" : "`n") . Id
    for Id in StrSplit(Sort(Extras, "C"), "`n")
        Add(Id, false)
    Reason := State == "pending" ? "pending"
        : (State == "failed" && Listing.Get("reason", "") == "refused" ? "refused" : "unavailable")
    return Map("models", Models, "typed_hint", "model_browser.hint_api_listing_" . Reason)
}

/**
 * Lists the models one entry's provider serves through the readiness probe's
 * own bounded GET of <base>/models (same budget, proxy and key rules). Invokes
 * OnDone with Map("state", "listed", "ids", Array) or Map("state", "failed",
 * "reason", …); the key never leaves the request headers or the gemini URL.
 * @param {Map|Object} Entry API entry record.
 * @param {Func} OnDone Receives the listing state.
 * @returns {Map} The auxiliary owner of the request.
 */
LLM_RemoteListModels_Async(Entry, OnDone) {
    EntryId := _LLMRemoteEntryGet(Entry, "Id", "")
    ProviderId := _LLMRemoteEntryGet(Entry, "Provider", "openai_compat")
    Fmt := LLM_RemoteProviderFormat(ProviderId)
    Owner := LLM_AuxBegin("api_listing:" . EntryId, Map("backend", "api",
        "endpoint", _LLMRemoteEntryGet(Entry, "BaseUrl", ""), "identity", EntryId))
    if !LLM_ApiListingSupported(Fmt) {
        LLM_AuxFinish(Owner)
        _LLM_InvokeCallback(OnDone, "on_listing", Map("state", "failed", "reason", "unsupported"))
        return Owner
    }
    Owner["listing"] := true
    LoggerInfo("LLM.remote", "Remote model listing requested (provider={1}).", ProviderId)
    return LLM_RemoteIsReady_Async(Entry, _LLMRemote_ListingDone.Bind(Fmt, ProviderId, OnDone), Owner)
}

; Reads the listing answer the readiness poll delivered (false on any failure).
_LLMRemote_ListingDone(Fmt, ProviderId, OnDone, Answer) {
    if !(Answer is Map) {
        LoggerInfo("LLM.remote", "Remote model listing unavailable (provider={1}).", ProviderId)
        return _LLM_InvokeCallback(OnDone, "on_listing", Map("state", "failed", "reason", "unavailable"))
    }
    Status := Answer.Get("status", 0)
    if !(Status is Integer) || Status < 200 || Status >= 300 {
        LoggerInfo("LLM.remote", "Remote model listing refused (provider={1}, status={2}).", ProviderId, Status)
        return _LLM_InvokeCallback(OnDone, "on_listing", Map("state", "failed", "reason", "refused"))
    }
    Decoded := 0
    try Decoded := JsonParse(Answer.Get("body", ""))
    Result := LLM_ApiListingIds(Fmt, Decoded)
    if !Result.Has("ids") {
        LoggerWarn("LLM.remote", "Remote model listing could not be read (provider={1}).", ProviderId)
        return _LLM_InvokeCallback(OnDone, "on_listing", Map("state", "failed", "reason", "unreadable"))
    }
    LoggerInfo("LLM.remote", "Remote model listing: {1} model(s) for provider {2}.", Result["ids"].Length, ProviderId)
    return _LLM_InvokeCallback(OnDone, "on_listing", Map("state", "listed", "ids", Result["ids"]))
}
