; ai/engine/prediction/exec.ahk

; ==============================================================================
; MODULE: LLM Prediction Engine — Prediction Execution
; DESCRIPTION:
; Fires LLM prediction requests after the debounce period, builds prompts via
; PromptBuilder, dispatches to the Ollama or remote API backends, and handles
; result display and caching.
;
; Included by ai/engine/prediction/engine.ahk after the keystroke-handler section.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\request_latency.ahk





; =======================================
; =======================================
; ======= 1/ Prediction Execution =======
; =======================================
; =======================================

; Per-prediction token slack added to every backend call. Mirrors the macOS
; api_*.lua ``+ num_predictions * 5`` overhead so the two drivers size the output
; budget identically.
global LLM_PRED_TOKEN_OVERHEAD := 5

/**
 * Validates the prompt override a request may carry: the profile a
 * llm_prompt_prediction binding names, and its own prediction count.
 * @param {Map|Integer} Override 0 for an ordinary request, else
 *     Map("profile_id", Id[, "num_predictions", 1..10][, "live", true]); "live"
 *     marks the automatic trigger of live mode (live.ahk).
 * @returns {Map|Integer} A detached, validated copy, or 0 for none.
 */
_LLM_Engine_NormalizePromptOverride(Override) {
	global LLM_PROMPT_ACTION_MIN_PREDICTIONS, LLM_PROMPT_ACTION_MAX_PREDICTIONS
	if (Override is Integer && Override == 0)
		return 0
	if !(Override is Map)
		throw TypeError("A prompt override must be a Map, got " . Type(Override) . ".")
	ProfileId := Override.Get("profile_id", "")
	if !(ProfileId is String) || ProfileId == ""
		throw ValueError("A prompt override must name a profile.")
	Count := Override.Get(ConfigLeaf.NUM_PREDICTIONS, 0)
	if !(Count is Integer) || (Count != 0
			&& (Count < LLM_PROMPT_ACTION_MIN_PREDICTIONS
				|| Count > LLM_PROMPT_ACTION_MAX_PREDICTIONS))
		throw ValueError("A prompt override's prediction count is out of range: " . String(Count) . ".")
	Live := Override.Get("live", false)
	if !(Live is Integer) || (Live != 0 && Live != 1)
		throw TypeError("A prompt override's live flag must be a Boolean.")
	Checked := Map("profile_id", ProfileId, ConfigLeaf.NUM_PREDICTIONS, Count, "live", Live ? true : false)
	if Override.Has("translation_target") {
		Target := Override["translation_target"]
		if (!(ProfileId == "translate") || !LLM_Translate_IsValid(Target))
			throw ValueError("A translation override must carry an admitted language target.")
		Checked["translation_target"] := Target
	}
	return Checked
}

/**
 * The configured llm.generation.sequential_mode, the plan input macOS and Linux
 * read too (PPT-03). Features carries the manifest default until config.toml
 * overrides it, so an absent or non-boolean value is a broken load and throws.
 * @returns {Integer} 1 or 0.
 */
LLM_Engine_SequentialMode() {
	global Features
	Generation := Features["llm"]["generation"]
	Value := Generation[ConfigLeaf.SEQUENTIAL_MODE]
	if !(Value is Integer) || (Value != 0 && Value != 1)
		throw ValueError(ConfigKey.LLM_GENERATION_SEQUENTIAL_MODE . " must be a boolean")
	return Value
}

/**
 * Per-call output-token budget for a backend request, the twin of
 * _shared/ai/engine/request_plan/token_budget.lua `for_call`: a call returning one
 * prediction keeps the base budget; a batch call returning N gets N * (base + 5),
 * the five being a variant's numbering and separator.
 * @param {integer} maxTokens     Shared PromptBuilder per-prediction budget (>= 1).
 * @param {integer} predsPerCall  Predictions produced by this one call (>= 1).
 * @returns {integer} The num_predict / max_tokens cap to send.
 */
_LLM_Engine_CallTokenBudget(maxTokens, predsPerCall) {
	global LLM_PRED_TOKEN_OVERHEAD
	if !(maxTokens is Integer) || maxTokens < 1
		throw ValueError("base_tokens must be a whole number from 1")
	if !(predsPerCall is Integer) || predsPerCall < 1
		throw ValueError("per_call must be a whole number from 1")
	return Max(5, predsPerCall == 1 ? maxTokens : predsPerCall * (maxTokens + LLM_PRED_TOKEN_OVERHEAD))
}

/**
 * Output token limit of a retried call: token_budget.lua `for_retry`.
 * @param {integer} callTokens   The failed call's budget (>= 1).
 * @param {integer} extraTokens  The retry policy's extra tokens (>= 0).
 * @returns {integer} The num_predict / max_tokens cap of the retry.
 */
_LLM_Engine_RetryTokenBudget(callTokens, extraTokens) {
	if !(callTokens is Integer) || callTokens < 1
		throw ValueError("call_tokens must be a whole number from 1")
	if !(extraTokens is Integer) || extraTokens < 0
		throw ValueError("extra_tokens must be a whole number from 0")
	return callTokens + extraTokens
}

/**
 * Arms the next attempt as a retry of the one that yielded nothing, with the
 * shared policy's extra room and temperature: a first answer cut short needs
 * room to finish, and repeating the same call would repeat its failure. The
 * attempt count stays the budget of inference.json, max_multiplier attempts per
 * requested prediction.
 * @param {Map} state The per-request state carried by the callback.
 */
_LLM_Engine_ArmRetry(state) {
	if !state.Has("sent_tokens")
		return
	Policy := LLM_ApiCommon_GetRetryPolicy()
	state["retry_call"] := Map(
		"tokens", _LLM_Engine_RetryTokenBudget(state["sent_tokens"], Policy[3]),
		"temp", Min(_LLM_Common_Cfg("diversity_temperature", "max_temperature"), state["sent_temp"] + Policy[2]))
}

; Return a detached, fail-closed acceptance-source snapshot. Timer callers pass
; the source captured with the keystroke that armed them; direct/manual callers
; omit it and capture the currently focused control at dispatch time.
_LLM_Engine_NormalizeAcceptSource(AcceptSource := unset) {
	if !IsSet(AcceptSource)
		return _LLM_Engine_CaptureAcceptSource()
	if !(AcceptSource is Map)
		return Map("hwnd", 0, "control", 0)
	Hwnd := AcceptSource.Get("hwnd", 0)
	ControlToken := AcceptSource.Get("control", 0)
	if !(Hwnd is Integer and Hwnd > 0
			and ControlToken is Integer and ControlToken > 0)
		return Map("hwnd", 0, "control", 0)
	Source := Map("hwnd", Hwnd, "control", ControlToken)
	if AcceptSource.Has("source_secure") {
		Secure := AcceptSource["source_secure"]
		Source["source_secure"] := !(Secure is Integer) || Secure != 0
	}
	return Source
}

; Resolve the source owned by the request whose tooltip is about to be painted.
; An id mismatch means the renderer cannot prove ownership and must publish an
; empty source, making Tab acceptance fail closed.
_LLM_Engine_RequestAcceptSourceForRender(RequestId := "") {
	global _LLM_Engine
	if (RequestId == "")
		return ""
	Source := _LLM_Engine.Get("request_accept_source", "")
	if !(Source is Map)
		return ""
	if (Source.Get("request_id", -1) != RequestId)
		return ""
	Hwnd := Source.Get("hwnd", 0)
	ControlToken := Source.Get("control", 0)
	if !(Hwnd is Integer and Hwnd > 0
			and ControlToken is Integer and ControlToken > 0)
		return ""
	return Map(
		"hwnd", Hwnd,
		"control", ControlToken,
		"request_id", Source.Get("request_id", 0),
		"app_name", Source.Get("app_name", "")
	)
}

_LLM_Engine_AppNameForAcceptSource(Source) {
	if !(Source is Map)
		return ""
	Hwnd := Source.Get("hwnd", 0)
	if !(Hwnd is Integer and Hwnd > 0)
		return ""
	AppName := ""
	try AppName := WinGetProcessName("ahk_id " . Hwnd)
	return AppName
}

; Pure consumer for the production privacy gate. Engine admission guarantees a
; flat string array; the defensive type check keeps the hot path fail-closed if
; a future internal writer bypasses that boundary.
_LLM_Engine_AppIsExcluded(AppId, Apps) {
	if !(AppId is String) || AppId == ""
		return true
	if !(Apps is Array)
		return true
	Needle := RegExReplace(StrLower(Trim(AppId)), "\.exe$", "")
	if (Needle = "")
		return true
	for App in Apps {
		if !(App is String) || Trim(App) == ""
			return true
		if (RegExReplace(StrLower(Trim(App)), "\.exe$", "") == Needle)
			return true
	}
	return false
}

; Owns the complete disabled-app privacy decision so the production caller and
; tests cannot disagree about invalid state, focus lookup, or name matching.
_LLM_Engine_ShouldSuppressForDisabledApps(FocusFn := 0, SourceAppId := unset) {
	global _LLM_Engine
	Apps := _LLM_Engine.Get(ConfigLeaf.DISABLED_APPS, [])
	if !(Apps is Array) {
		try LoggerError("LLM",
			"Prediction suppressed because disabled-app state is not a validated array.")
		return true
	}
	if (Apps.Length == 0)
		return false
	; Detach the validated policy before the focus adapter runs. Adapter calls can
	; yield to another AHK pseudo-thread; a concurrent menu mutation must not
	; replace the policy halfway through one irreversible dispatch decision.
	Policy := []
	for App in Apps {
		if !(App is String) || Trim(App) == "" {
			try LoggerError("LLM",
				"Prediction suppressed because disabled-app state contains an invalid entry.")
			return true
		}
		Policy.Push(App)
	}
	; A timer owns the origin's buffer, not the app that happens to be focused
	; when it fires. Unknown captured identity also refuses a nonempty policy.
	if IsSet(SourceAppId) && _LLM_Engine_AppIsExcluded(SourceAppId, Policy) {
		try LoggerInfo("LLM", "Prediction suppressed - captured source app is excluded or unavailable.")
		return true
	}
	Focused := 0
	try Focused := HasMethod(FocusFn, "Call") ? FocusFn.Call() : WIGetFocused()
	catch as err {
		try LoggerError("LLM",
			"Prediction suppressed because focused-app resolution failed: {1}.",
			err.Message)
		return true
	}
	AppId := (Focused is Map) ? Focused.Get("appId", "") : ""
	if !(AppId is String) || Trim(AppId) == "" {
		try LoggerError("LLM",
			"Prediction suppressed because focused-app identity is unavailable.")
		return true
	}
	if !_LLM_Engine_AppIsExcluded(AppId, Policy)
		return false
	try LoggerInfo("LLM", "Prediction suppressed - '{1}' is on the disabled-apps list.",
		RegExReplace(StrLower(AppId), "\.exe$", ""))
	return true
}

/**
 * The plan's floor decision for a request of this Override: a prompt action the
 * user triggered is explicit, live mode's automatic trigger is not.
 * @param {Map|Integer} Override FirePrediction's Override.
 * @param {Number} NowMs The monotonic clock in milliseconds.
 * @returns {Map} One send, or one defer.
 */
_LLM_Engine_DispatchDecision(Override, NowMs) {
	Explicit := Override is Map && !Override.Get("live", false)
	return _LLM_Engine_Plan().OnDispatch(Map("explicit", Explicit), NowMs)[1]
}

/**
 * Fires the actual LLM call after the debounce period expires.
 * Skips the call if context is identical to the last result's context.
 * @param {string} buffer - Full typed buffer captured at debounce arm time.
 * @param {Map} AcceptSource - HWND/control snapshot captured when armed.
 * @param {Map} Override - A prompt of this request's own (the
 *     llm_prompt_prediction action): Map("profile_id", Id, "num_predictions",
 *     Count or 0 for the menu's). It wins over the active and per-app profiles
 *     and never changes them. With "live" (live mode's automatic trigger) the
 *     minimum word count is live.json's, and the request always waits while a
 *     hotstring tooltip is shown. 0 for an ordinary request, which waits too
 *     unless llm.trigger.while_hotstring_tooltip is "both".
 */
LLM_Engine_FirePrediction(buffer, AcceptSource := unset, Override := 0) {
	global _LLM_Engine

	; A debounce timer outlives whatever armed it: it is scheduled with SetTimer
	; and fires from AHK's timer thread, long after the call site returned. If the
	; engine map has been replaced or torn down in the meantime, every read below
	; raises "Item has no value" from a timer thread — which no caller can catch,
	; so it kills the process rather than one prediction. Reading through .Has()
	; makes a stale timer a no-op, which is the only correct outcome: the state it
	; was armed for is gone.
	if (!(_LLM_Engine is Map) || !_LLM_Engine.Has("enabled")) {
		try LoggerWarn("LLM", "A debounce timer fired against a torn-down engine — prediction dropped.")
		return
	}
	_LLM_Engine["timer_active"] := false

	; Semantic configuration is validated, detached and signed by
	; LLM_Engine_Init. A fire consumes that immutable publication instead of
	; sorting and re-encoding the complete option graph on every debounce tick.

	; A debounce timer armed just before the user paused must not fire an HTTP
	; request or paint a prediction — « pause = tout éteint ».
	if A_IsSuspended
		return

	if !_LLM_Engine["enabled"] || buffer == ""
		return

	Override := _LLM_Engine_NormalizePromptOverride(Override)
	; The AI preview switch (hotstrings.preview_ai_enabled) governs the automatic
	; typing-triggered bubble on every driver. A request the user asked for by
	; name (a prompt action, live mode) carries an Override and is not a preview.
	if !(Override is Map) && !HSE_PreviewSwitchCurrent(ConfigLeaf.PREVIEW_AI_ENABLED) {
		try LoggerDebug("LLM", "Automatic prediction skipped: the AI preview switch is off.")
		return
	}
	IsLive := (Override is Map) && Override["live"]
	; Hotstring tooltips win: a prediction would replace the preview on the
	; shared surface and retire a hotstring that can still expand. The chain
	; armed when it closes asks again (llm.trigger.while_hotstring_tooltip).
	if _LLM_Engine_HotstringTooltipHolds(Override) {
		try LoggerDebug("LLM", "{1} prediction deferred: a hotstring tooltip is shown.",
			IsLive ? "Live" : "Automatic")
		return
	}
	AcceptSource := _LLM_Engine_NormalizeAcceptSource(AcceptSource?)

	; Honour the disable_password_fields user preference: skip prediction in
	; password/secure fields to avoid leaking typed credentials into the LLM
	; context. Gate is only active when the flag is on to avoid the OS call
	; on every keystroke when the user has not opted in.
	;
	; MUST be the platform/focus/secure_field_detector.ahk port contract function
	; (SFD_IsSecureField) — not the keystats's own KL_IsFocusedFieldPassword —
	; so this privacy gate has a single, directly-testable source of truth
	; shared with every other consumer of the SecureFieldDetector port instead
	; of duplicating Win32-class/style detection logic locally (MED-02: the
	; flag was stored from config but nothing ever consulted a detector at
	; prediction time, so enabling it in the tray menu had no effect).
	if (_LLM_Engine.Has("disable_password_fields") && _LLM_Engine["disable_password_fields"]) {
		; The adapter normally catches its own OS errors, but this keyboard-path
		; caller must still fail closed if a future port implementation throws.
		; Sending a password context is irreversible; suppressing one prediction
		; until the next safe buffer is always the correct privacy outcome.
		IsPw := AcceptSource.Get("source_secure", false)
		if !IsPw {
			IsPw := true
			try IsPw := SFD_IsSecureField()
		}
		if IsPw {
			try LoggerInfo("LLM", "Prediction suppressed — password field detected.")
			return
		}
	}

	; ── Bump the request id ──
	; Every async callback closes over the id it saw at dispatch time. If
	; the engine's current id has moved on, the callback bails — mirrors
	; the HS llm_request_counter pattern in modules/llm/prediction_engine.lua.
	;
	; Moved to the top so even deferred attempts (warmup, rate limit) or
	; short-context skips bump the id and invalidate stale in-flight results
	; from previous contexts.
	_LLM_Engine["request_id"] := (_LLM_Engine.Has("request_id") ? _LLM_Engine["request_id"] : 0) + 1
	this_request_id := _LLM_Engine["request_id"]
	_LLM_Engine["performance_request"] := {
		Id: this_request_id, Started: A_TickCount, Path: "preparing",
		FirstVisible: false, FinalLogged: false }
	RequestAcceptSource := AcceptSource.Clone()
	RequestAcceptSource["request_id"] := this_request_id
	RequestAcceptSource["app_name"] :=
		_LLM_Engine_AppNameForAcceptSource(RequestAcceptSource)
	_LLM_Engine["request_accept_source"] := RequestAcceptSource
	; The info bar names the prompt that answers THIS request. Keyed by the
	; request id so a later ordinary request never inherits an override's label.
	_LLM_Engine["request_prompt_override"] := (Override is Map)
		? Map("request_id", this_request_id, "profile_id", Override["profile_id"],
			"live", IsLive) : ""
	if (Override is Map && Override.Has("translation_target"))
		_LLM_Engine["request_prompt_override"]["translation_target"] := Override["translation_target"]

	; Honour the disabled_apps user preference: skip prediction entirely when the focused
	; app is on the user's exclusion list, so typed context never leaves an app the user
	; opted out of (privacy parity with macOS app_filter.is_blocked). The flag is persisted
	; and shown in the menu but was previously never enforced. Resolve the focused process
	; only when the list is non-empty, so no OS call runs on the per-fire path when the user
	; has not excluded any app (llm-app-filter-enforced).
	if _LLM_Engine_ShouldSuppressForDisabledApps(, RequestAcceptSource["app_name"])
		return

	backend_now := _LLM_Engine.Has("backend") ? _LLM_Engine["backend"] : "ollama"
	if (backend_now = "ollama" and IsSet(LLM_OllamaAllowInference) and !LLM_OllamaAllowInference()) {
		static _LLM_LastDeferLogTick := 0
		; Wrap-safe tick delta: A_TickCount overflows at ~49.7 days
		if (((A_TickCount - _LLM_LastDeferLogTick + 0x100000000) & 0xFFFFFFFF) > 5000) {
			_LLM_LastDeferLogTick := A_TickCount
			try LoggerInfo("LLM", "Ollama warmup in progress — prediction deferred (retry shortly).")
		}
		if IsSet(LLM_OllamaScheduleWarmupRetry)
			LLM_OllamaScheduleWarmupRetry(_LLM_Engine["model"])
		retry_ms := Max(500, Min(_LLM_Engine[ConfigLeaf.DEBOUNCE_MS], 2000))
		_LLM_Engine["pending_timer"] := LLM_Engine_FirePrediction.Bind(buffer, AcceptSource, Override)
		_LLM_Engine_Port("timer").After(_LLM_Engine["pending_timer"], retry_ms)
		_LLM_Engine["timer_active"] := true
		return
	}
	if (backend_now = "ollama" and IsSet(LLM_OllamaIsReady) and !LLM_OllamaIsReady()
			and IsSet(LLM_OllamaAllowInference) and LLM_OllamaAllowInference()) {
		static _LLM_GraceLogged := false
		if !_LLM_GraceLogged {
			_LLM_GraceLogged := true
			try LoggerInfo("LLM", "Allowing prediction while model finishes loading (warmup grace).")
		}
	}

	; A binding's own count replaces the menu's for this request only, and feeds
	; every consumer of the global one below: temperature, dispatch, budget.
	request_n_predictions := (Override is Map && Override[ConfigLeaf.NUM_PREDICTIONS] > 0)
		? Override[ConfigLeaf.NUM_PREDICTIONS] : _LLM_Engine["n_predictions"]
	; Live mode shows what is typed from the first word: its own floor replaces
	; the menu's minimum word count for the prompt and the parser alike.
	request_min_words := IsLive ? LLM_Live_Config()[ConfigLeaf.MIN_WORDS] : _LLM_Engine[ConfigLeaf.MIN_WORDS]
	pb := PromptBuilder()
	pb_cfg := Map(
		ConfigLeaf.MAX_WORDS,            _LLM_Engine[ConfigLeaf.MAX_WORDS],
		ConfigLeaf.MIN_WORDS,            request_min_words,
		ConfigLeaf.NUM_PREDICTIONS,      request_n_predictions,
		"temperature",          _LLM_Engine["temperature"] + 0.0,
		ConfigLeaf.AUTO_RAISE_TEMP,      _LLM_Engine[ConfigLeaf.AUTO_RAISE_TEMP],
		"language",             _LLM_Engine["language"],
		; The user's llm_context_length. Omitting it is why the setting had no
		; effect on the automatic path: the menu wrote it, the manual trigger
		; shortcut honoured it, and every automatic prediction ignored it.
		"context_window_chars", _LLM_Engine["ctx_chars"]
	)
	params := pb.Build(buffer, pb_cfg)
	ctx := params["context"]
	tail := params["context_tail"]
	req_temp := params["temperature"]
	; The focused application can select a different prompt without changing the
	; configuration Map. Resolve it before both cache probes and bind it into the
	; request signature so identical text in two overridden apps cannot share an
	; answer generated from different instructions. A request naming its own
	; prompt outranks both, and resolves it strictly: running another prompt
	; than the one the user bound would be a silent substitution.
	if (Override is Map) {
		effective_profile_id := Override["profile_id"]
		profile := Override.Has("translation_target")
			? LLM_Translate_PredictionProfile(Override["translation_target"])
			: LLM_FindProfile(effective_profile_id,
				_LLM_Engine.Has(ConfigLeaf.USER_PROFILES) ? _LLM_Engine[ConfigLeaf.USER_PROFILES] : [])
		if !(profile is Map) {
			try LoggerWarn("LLM", "Prompt prediction dropped: the prompt '{1}' no longer exists.",
				effective_profile_id)
			if IsLive {
				Receipt := Map("profile_id", effective_profile_id)
				if Override[ConfigLeaf.NUM_PREDICTIONS] > 0
					Receipt[ConfigLeaf.NUM_PREDICTIONS] := Override[ConfigLeaf.NUM_PREDICTIONS]
				Decision := LLM_Live_Decide(LLM_Live_Config(), Receipt, _LLM_Engine["n_predictions"], profile)
				LLM_Engine_LiveStop(Decision["cause"])
			}
			return
		}
	} else {
		effective_profile_id := _LLM_Engine_ResolveProfileIdForApp(_LLM_Engine["profile_id"])
		profile := LLM_GetActiveProfile(effective_profile_id,
			_LLM_Engine.Has(ConfigLeaf.USER_PROFILES) ? _LLM_Engine[ConfigLeaf.USER_PROFILES] : [])
	}
	request_semantic_signature := _LLM_Engine_RequestSemanticSignature(
		effective_profile_id, profile,
		(Override is Map) ? Override[ConfigLeaf.NUM_PREDICTIONS] : 0, IsLive)
	_LLM_Engine["active_request_signature"] := request_semantic_signature
	; Per-prediction output-token budget computed once by the shared PromptBuilder
	; (max(15, max_words*6+10), default 150) — the single cross-driver source.
	; Threaded to every backend below so AHK no longer re-derives its own cap
	; (Ollama's mw*4 / remote's hardcoded 256), matching the macOS driver.
	max_tokens := Integer(params["max_tokens"])

	; A rewrite prompt rewrites the current sentence instead of continuing it,
	; whatever triggered the request. Its tail is that sentence, an exact suffix
	; of the context the model receives and the parser aligns against; a sentence
	; longer than the capped context extends the context to hold all of it. Its
	; budget grows with the sentence, since a truncated rewrite would erase text
	; it cannot retype.
	is_rewrite := LLM_Rewrite_IsRewriteProfile(profile)
	if is_rewrite {
		buffer_span := LLM_Rewrite_SentenceSpan(buffer)
		if (StrLen(buffer_span) > StrLen(ctx))
			ctx := buffer_span
		tail := LLM_Rewrite_SentenceSpan(ctx)
		max_tokens := LLM_Rewrite_MaxTokens(tail)
	}

	if (tail == "" or StrLen(tail) < 2) {
		try LoggerInfo("LLM", "Context too short — prediction skipped.")
		return
	}

	; Log the SIZE of the context, never its content. This used to emit
	; SubStr(tail, -40), so the daily log accumulated a rolling 40-character
	; sample of everything the user typed while the LLM was on — a plaintext
	; keystroke sink outside the keystats's privacy policy, which governs
	; today.log and data.sql only. macOS already logs a length here.
	try LoggerInfo("LLM", Format("Prediction request #{1} prepared — {2} chars of context.",
		this_request_id, StrLen(tail)))

	; Cache hit (exact match): re-display last result without an API call.
	; The cache is an array of slot strings so the multi-prediction reveal
	; animation replays exactly as it did the first time.
	;
	; Bump request_id BEFORE rendering so any callback from a previous fire
	; that's still in flight will bail (its ``state["request_id"] != current``
	; check kicks in). Without this, a late async response from the previous
	; ctx could land AFTER the cache hit rendered and clobber the tooltip.
	; A rewrite is never replayed from the cache: the cache holds slot text
	; without the erasure each rewrite needs, and a rewrite is asked for once.
	if (!is_rewrite && ctx == _LLM_Engine["last_ctx"] && _LLM_Engine.Has("last_results")
			and Type(_LLM_Engine["last_results"]) == "Array"
			and _LLM_Engine["last_results"].Length > 0
			and _LLM_Engine_CacheOwnsRequest(request_semantic_signature)) {
		; Cancel both curl streams and in-flight WinHTTP requests so no stale
		; response lands after the cache hit is already rendered. The remote
		; sibling has to be cancelled too: its result was already discarded by the
		; request-id check, but without this its curl child and the temp files
		; carrying the typed context survive until the poll tick reaps them.
		try LLM_OllamaCancelAllAsync()
		try _LLM_Engine_Port("http").Cancel("")
		_LLM_Engine_PerformancePath(this_request_id, "exact_cache")
		LLM_Engine_OnResults(_LLM_Engine["last_results"], ctx, 1, true,
			this_request_id, request_semantic_signature)
		return
	}

	; Cache hit (prefix match): the user has typed PAST the last cached
	; context — e.g. cache was for "intelligen" and the user is now
	; at "intelligence ". If the cached top prediction STARTS with
	; the user's typed delta, the rest of the prediction is still valid
	; and we can re-display it (sliced to whatever remains). Mirrors the
	; "soft cache" some IDE completions use: avoid a request when the
	; previous answer was correct, just consumed partially.
	if (!is_rewrite and _LLM_Engine.Has("last_ctx") and _LLM_Engine["last_ctx"] != ""
			and _LLM_Engine.Has("last_results")
			and Type(_LLM_Engine["last_results"]) == "Array"
			and _LLM_Engine["last_results"].Length > 0
			and _LLM_Engine_CacheOwnsRequest(request_semantic_signature)
			and StrLen(ctx) > StrLen(_LLM_Engine["last_ctx"])
			and StrCompare(SubStr(ctx, 1, StrLen(_LLM_Engine["last_ctx"])), _LLM_Engine["last_ctx"], true) == 0) {
		typed_delta := SubStr(ctx, StrLen(_LLM_Engine["last_ctx"]) + 1)
		; Slice each cached slot by removing the prefix the user has
		; already typed. Only slots whose start equals typed_delta
		; contribute; the others are dropped (they don't match what
		; the user is now committed to typing). Case-SENSITIVE prefix
		; comparison so "Paris" doesn't get mis-matched with "paris".
		sliced := []
		for _, s in _LLM_Engine["last_results"] {
			if (StrLen(s) > StrLen(typed_delta)
					and StrCompare(SubStr(s, 1, StrLen(typed_delta)), typed_delta, true) == 0) {
				sliced.Push(SubStr(s, StrLen(typed_delta) + 1))
			}
		}
		if (sliced.Length > 0) {
			; Same race fix as the exact-match cache branch above: cancel all
			; in-flight WinHTTP requests and curl streams — local AND remote — so
			; no stale response clobbers the cache hit render and no orphaned curl
			; child keeps a PII temp file alive.
			try LLM_OllamaCancelAllAsync()
			try _LLM_Engine_Port("http").Cancel("")
			_LLM_Engine_PerformancePath(this_request_id, "prefix_cache")
			LLM_Engine_OnResults(sliced, ctx, 1, true, this_request_id,
				request_semantic_signature)
			return
		}
	}

	; ── The user's request floor ──
	; Even with a 50 ms debounce, automatic requests go no faster than
	; llm.trigger.min_request_interval_ms (paid APIs need this cap; local backends
	; save energy). When it blocks, re-arm for the remaining gap so the next attempt
	; fires at exactly the right moment instead of being lost. An explicit request
	; is never held.
	backend := _LLM_Engine.Has("backend") ? _LLM_Engine["backend"] : "ollama"
	FloorDecision := _LLM_Engine_DispatchDecision(Override, A_TickCount)
	if (FloorDecision["action"] == "defer") {
		remaining := Max(1, FloorDecision["delay_ms"])
		try LoggerInfo("LLM", Format("Prediction request #{1} rate-floor deferred: remaining={2} ms.",
			this_request_id, remaining))
		; Same reasoning as LLM_Engine_OnKeystroke: keep a reference to the
		; closure so the next CancelTimer call can actually cancel it.
		_LLM_Engine["pending_timer"] := LLM_Engine_FirePrediction.Bind(buffer, AcceptSource, Override)
		_LLM_Engine_Port("timer").After(_LLM_Engine["pending_timer"], remaining)
		_LLM_Engine["timer_active"] := true
		return
	}

	; ── Cancel stale curl streams only (macOS parity) ──
	; A buffered request coalesces through ``_LLM_Ollama_Pending``
	; (ollama_streaming.ahk), and a concurrent candidate of a superseded request
	; retires its own curl at its next poll: its requester check is bound to the
	; old request id. ``Abort()`` on stacked /api/chat calls made Ollama return
	; ``content: ""``.
	global _LLM_Ollama_ActiveStreams
	if (IsSet(_LLM_Ollama_ActiveStreams) and _LLM_Ollama_ActiveStreams.Length > 0) {
		try LoggerInfo("LLM", "Cancelling {1} prior Ollama stream(s) — context changed.", _LLM_Ollama_ActiveStreams.Length)
	}
	try LLM_OllamaCancelStreams()

	try _LLM_Engine_Port("tooltip").MarkChainStart()

	; Resolve profile and build the system prompt. If the user has
	; configured a per-app override for the focused window, that wins
	; over the global profile id — same context, different prompt.
	; Falls back to the global profile when the active app has no
	; override or the override id is unknown.
	n_predictions := Max(1, Integer(request_n_predictions))
	; Inline auto-type mode forces a single variant: typing N
	; alternatives sequentially into the active document would produce
	; chaos. The user-facing n_predictions setting is left untouched so
	; flipping inline mode back off restores the original count.
	if (_LLM_Engine.Has(ConfigLeaf.INLINE_AUTOTYPE) and _LLM_Engine[ConfigLeaf.INLINE_AUTOTYPE])
		n_predictions := 1
	system_prompt := LLM_ResolveSystemPrompt(
		profile,
		n_predictions,
		request_min_words,
		_LLM_Engine[ConfigLeaf.MAX_WORDS],
		_LLM_Engine["language"]
	)
	is_batch_profile := (profile is Map and profile.Has("batch") and profile["batch"] == true)

	; A batch call returns all N predictions in one response; a sequential-variant
	; call returns one. Size the per-call token budget accordingly (macOS parity).
	; llm.generation.sequential_mode is a plan input on every driver (PPT-03), and
	; so is the backend: only one of inference.json candidates.concurrent_backends
	; (Ollama) receives the candidates at once (_LLM_Engine_DispatchConcurrent).
	request_batching := LLM_RequestPlanBatching(is_batch_profile ? true : false, n_predictions,
		LLM_Engine_SequentialMode(), LLM_RequestPlanBackendOverlaps(_LLM_Engine_BackendKind(backend)))
	request_concurrent := request_batching["concurrent"]
	preds_per_call := request_batching["per_call"]
	call_tokens := _LLM_Engine_CallTokenBudget(max_tokens, preds_per_call)

	_LLM_Engine_Plan().OnSent(A_TickCount)

	; Resolve the model + the per-backend async dispatch closure exactly
	; once so the variant loop doesn't repeat the backend branch on every
	; request. Two flavours per backend: a non-streaming one (the default)
	; and a streaming one (Ollama only; remote providers' streaming APIs
	; have a different shape that the engine doesn't speak yet — same
	; constraint as HS where the remote backend stays non-stream).
	model_tag := ""
	log_model := ""
	; The API provider id, for the latency line only; "" for Ollama.
	provider_id := ""
	dispatch_fn := ""
	dispatch_stream_fn := ""
	; A rewrite is shown whole or not at all: a streamed partial is the raw
	; "REWRITE: …" text, which carries no erasure and would be typed as is.
	streaming_enabled := is_rewrite ? false : LLM_EffectiveStreaming(backend,
		_LLM_Engine.Has("streaming") and _LLM_Engine["streaming"])
	request_current := _LLM_Engine_RequestSourceIsCurrent.Bind(this_request_id, request_semantic_signature,
		RequestAcceptSource["app_name"])
	if (backend == "api") {
		entry := _LLM_Engine_GetActiveApiEntry()
		if (entry == "") {
			; AHK-26: fail fast with a diagnostic — a silent return here left the
			; user with no tooltip and no log, indistinguishable from a working state
			try LoggerWarn("LLM", "API backend selected but no entry configured — prediction skipped.")
			return
		}
		model_tag := (entry is Map and entry.Has("Model")) ? entry["Model"] : (entry.HasOwnProp("Model") ? entry.Model : "")
		log_model := model_tag
		provider_id := (entry is Map) ? entry.Get("Provider", "") : (entry.HasOwnProp("Provider") ? entry.Provider : "")
		http_client := _LLM_Engine_Port("http")
		dispatch_fn := (temp, on_succ, on_fail, tokens := 0) =>
			http_client.Post(entry, system_prompt, ctx, temp, on_succ, on_fail, tail, tokens || call_tokens, "", 0, request_current)
	} else {
		model_tag := LLM_ResolveOllamaTag(_LLM_Engine["model"])
		log_model := model_tag
		; Forward the per-profile stop sequences when the profile carries
		; them. Power-user profiles use this to clip output at custom
		; markers (e.g. ``` for a code profile, "\n\n" for a
		; single-paragraph profile). Empty / missing → Ollama falls back
		; to its built-in stops.
		stop_seqs := (profile is Map and profile.Has("stop_sequences") and profile["stop_sequences"] is Array)
			? profile["stop_sequences"] : ""
		is_batch := (profile is Map and profile.Has("batch") and profile["batch"] == true)
		; A concurrent candidate takes its own slot instead of coalescing behind
		; its siblings; every cancel path still retires all of them at once.
		dispatch_fn := (temp, on_succ, on_fail, tokens := 0) =>
			LLM_OllamaGenerate_Async(model_tag, system_prompt, ctx, temp, on_succ, on_fail, stop_seqs, tokens || call_tokens, is_batch, tail, "", request_current, request_concurrent)
		dispatch_stream_fn := (temp, on_partial, on_succ, on_fail) =>
			LLM_OllamaGenerate_Streaming(model_tag, system_prompt, ctx, temp, on_partial, on_succ, on_fail, stop_seqs, call_tokens, is_batch, tail)
	}

	; ── Batch vs sequential dispatch ──
	_LLM_Engine_PerformancePath(this_request_id,
		(n_predictions > 1 && is_batch_profile) ? "network_batch" : "network_sequential")
	; A profile with batch=true asks the model to return all N predictions
	; in a single response, separated by ===. Mirrors the HS fetch_batch
	; path. Falls back to sequential when batch is off or n=1.
	if (n_predictions > 1 and is_batch_profile) {
		state := Map(
			"ctx",           ctx,
			"ctx_tail",      tail,
			ConfigLeaf.MIN_WORDS,     request_min_words,
			ConfigLeaf.MAX_WORDS,     _LLM_Engine[ConfigLeaf.MAX_WORDS],
			"is_batch",      true,
			"request_id",    this_request_id,
			"semantic_signature", request_semantic_signature,
			"backend",       backend,
			"model",         log_model,
			"provider",      provider_id,
			"system_prompt", system_prompt,
			"requested",     n_predictions,
			"base_temp",     req_temp,
			"dedup_stats",   LLM_ApiCommon_NewDedupStats(),
			"rewrite_edits", Map(),
			"dispatch_fn",   dispatch_fn,
			"request_start", A_TickCount
		)
		_LLM_Engine_ShowLoadingTooltip()
		_LLM_Engine_DispatchBatch(state)
		return
	}

	; ── Multi-variant dispatch ──
	; One request per variant, each at its rung of the shared temperature
	; ladder so the predictions don't all collapse to the same answer. A
	; concurrent plan sends them all at once (Ollama decodes them together on
	; its parallel slots); any other goes one after another, as
	; api_ollama.lua fetch_sequential does (MLX and remote providers). Retry up
	; to MAX_MULT × n_predictions attempts total when a variant fails. Dedup
	; against the already-collected slots so identical completions don't fill
	; multiple slots.
	state := Map(
		"ctx",               ctx,
		"ctx_tail",          tail,
		ConfigLeaf.MIN_WORDS,         request_min_words,
		ConfigLeaf.MAX_WORDS,         _LLM_Engine[ConfigLeaf.MAX_WORDS],
		"is_batch",          is_batch_profile,
		"request_id",        this_request_id,
		"semantic_signature", request_semantic_signature,
		"backend",           backend,
		"model",             log_model,
		"provider",          provider_id,
		"system_prompt",     system_prompt,
		"slots",             [],
		"requested",         n_predictions,
		"attempt_index",     1,
		"max_attempts",      _LLM_Engine_MaxAttempts(n_predictions),
		"base_temp",         req_temp,
		; The candidates climb the shared ladder from the user's own temperature
		; (LLM_ApiCommon_CandidateTemp), never from the count-raised req_temp.
		"user_temp",         _LLM_Engine["temperature"] + 0.0,
		"auto_raise",        _LLM_Engine[ConfigLeaf.AUTO_RAISE_TEMP] ? true : false,
		"dedup_stats",       LLM_ApiCommon_NewDedupStats(),
		; Slot text → the erasure each rewrite slot needs (LLM_Parser_ParseResponse)
		"rewrite_edits",     Map(),
		"dispatch_fn",       dispatch_fn,
		"dispatch_stream_fn",dispatch_stream_fn,
		"call_tokens",       call_tokens,
		"streaming",         streaming_enabled,
		"show_all_at_once",  _LLM_Engine.Has("show_all_at_once") and _LLM_Engine["show_all_at_once"],
		; Wallclock at request start so the keystats event can include the
		; round-trip latency (matches the HS log_llm shape's ``elapsed_ms``
		; field). Read at finalize time as ``A_TickCount - request_start``.
		"request_start",     A_TickCount
	)
	_LLM_Engine_ShowLoadingTooltip()
	if request_concurrent
		_LLM_Engine_DispatchConcurrent(state)
	else
		_LLM_Engine_DispatchVariant(state)
}

/**
 * The backend kind the shared candidates policy names: the Windows "api"
 * backend is a remote provider.
 * @param {String} Backend The engine's backend setting.
 * @returns {String} The kind LLM_RequestPlanBackendOverlaps reads.
 */
_LLM_Engine_BackendKind(Backend) {
	if !(Backend is String) || Backend == ""
		throw ValueError("the engine backend must be a non-empty string")
	return Backend == "api" ? "remote" : Backend
}

; Push footer/display state into the tooltip module before every paint.
_LLM_Engine_ApplyTooltipDisplayOpts(slotCount := 1) {
	global _LLM_Engine
	profile_label := ""
	try {
		; A request that named its own prompt shows that prompt, not the active one
		Override := _LLM_Engine.Get("request_prompt_override", "")
		if (Override is Map
				&& Override["request_id"] == _LLM_Engine.Get("request_id", -1)) {
			prof := Override.Has("translation_target")
				? LLM_Translate_PredictionProfile(Override["translation_target"])
				: LLM_FindProfile(Override["profile_id"],
					_LLM_Engine.Has(ConfigLeaf.USER_PROFILES) ? _LLM_Engine[ConfigLeaf.USER_PROFILES] : [])
			profile_label := _LLM_Engine_ProfileLabel(prof, Override["profile_id"])
		} else {
			prof := LLM_GetActiveProfile(
				_LLM_Engine_ResolveProfileIdForApp(_LLM_Engine["profile_id"]),
				_LLM_Engine.Has(ConfigLeaf.USER_PROFILES) ? _LLM_Engine[ConfigLeaf.USER_PROFILES] : [])
			; The active prompt is named like an override's: a built-in one used to
			; show no name at all, as it carries no label of its own.
			profile_label := _LLM_Engine_ProfileLabel(prof, (prof is Map) ? prof.Get("id", "") : "")
		}
	}
	info_parts := []
	if (_LLM_Engine.Has(ConfigLeaf.SHOW_INFO_BAR) and _LLM_Engine[ConfigLeaf.SHOW_INFO_BAR])
		info_parts := _LLM_Engine_InfoBarParts(_LLM_Engine_InfoBarModel(),
			_LLM_Engine_ResolveBackendLabel(), profile_label)
	_LLM_Engine_Port("tooltip").SetDisplayOpts(Map(
		ConfigLeaf.SHOW_INFO_BAR, !!(_LLM_Engine.Has(ConfigLeaf.SHOW_INFO_BAR) and _LLM_Engine[ConfigLeaf.SHOW_INFO_BAR]),
		"info_parts", info_parts,
		"info_model", _LLM_Engine_JoinInfoBarParts(info_parts),
		"slot_count", Max(1, Integer(slotCount)),
		ConfigLeaf.NAV_MODIFIERS, _LLM_Engine.Has(ConfigLeaf.NAV_MODIFIERS) ? _LLM_Engine[ConfigLeaf.NAV_MODIFIERS] : "",
		ConfigLeaf.PRED_INDENT, _LLM_Engine.Has(ConfigLeaf.PRED_INDENT) ? Integer(_LLM_Engine[ConfigLeaf.PRED_INDENT]) : 0,
		ConfigLeaf.VAL_MODIFIERS, _LLM_Engine.Has(ConfigLeaf.VAL_MODIFIERS) ? _LLM_Engine[ConfigLeaf.VAL_MODIFIERS] : "",
	))
}

/**
 * The name a prompt goes by in the info bar: its own label, else the menu's.
 * A built-in record carries no label of its own; the menu names it, so the
 * user sees which of their prompts answered.
 * @param {Map|String} Profile The prompt's record.
 * @param {String} ProfileId Its id, for the menu's label.
 * @returns {String}
 */
_LLM_Engine_ProfileLabel(Profile, ProfileId) {
	if (Profile is Map and Profile.Has("label"))
		return Profile["label"]
	if (ProfileId != "" and IsSet(LLM_Menu_GetProfileLabel))
		return LLM_Menu_GetProfileLabel(ProfileId)
	return ""
}

/**
 * The model the info bar names: the one that answers. An API request is
 * answered by the active entry's model, not by the local model setting.
 * @returns {String}
 */
_LLM_Engine_InfoBarModel() {
	global _LLM_Engine
	if (_LLM_Engine.Get("backend", "ollama") = "api") {
		Entry := _LLM_Engine_GetActiveApiEntry()
		return IsObject(Entry) ? LLM_RemoteEntryModel(Entry) : ""
	}
	return _LLM_Engine.Get("model", "")
}

; Purple loading tooltip — macOS ``tooltip.show_loading`` parity. Fires once per
; debounced request after the inactivity delay, before HTTP dispatch. Replace
; is true when a withdrawn stream's row must give way to the spinner.
_LLM_Engine_ShowLoadingTooltip(Replace := false) {
	global _LLM_Engine
	if (_LLM_Engine.Has(ConfigLeaf.INLINE_AUTOTYPE) and _LLM_Engine[ConfigLeaf.INLINE_AUTOTYPE])
		return
	; macOS parity (prediction_engine.lua:590 — "only show the spinner when the
	; screen is empty"). If a real prediction is already on screen, KEEP it while
	; this new request generates in the background; the fresh prediction swaps in
	; via LLM_Tooltip_Show when it lands. Replacing a shown prediction with the
	; violet "Génération en cours…" spinner on every follow-up keystroke is the
	; churn that made suggestions feel like they "n'ont pas le temps d'apparaître":
	; the prediction flashed, then the next keystroke's request blanked it back to
	; a spinner. Loading-over-loading still repaints (IsLoading → not a prediction).
	Renderer := _LLM_Engine_Port("tooltip")
	if (!Replace and Renderer.IsVisible() and !Renderer.IsLoading())
		return
	RequestId := _LLM_Engine.Get("request_id", 0)
	; A hotstring tooltip wins over the spinner on the shared surface
	if _LLM_Engine_RequestHeldByHotstring(RequestId)
		return
	_LLM_Engine_ApplyTooltipDisplayOpts(1)
	SemanticSignature := _LLM_Engine.Get("active_request_signature", "")
	Source := _LLM_Engine_RequestAcceptSourceForRender(RequestId)
	Meta := Map(
		"offer_id", RequestId,
		"accept_source", Source,
		"app_name", (Source is Map) ? Source.Get("app_name", "") : "",
		"render_guard", _LLM_Engine_RenderIdentityIsCurrent.Bind(
			RequestId, SemanticSignature)
	)
	try Renderer.ShowLoading(Meta)
}

; Single-shot batch dispatch: one async request, the model returns N
; predictions separated by ``===`` (the convention HS's Parser.split_blocks
; also expects), and we split / dedup the response into slots.
_LLM_Engine_DispatchBatch(state) {
	if !_LLM_Engine_IsCurrent(state)
		return
	; Keep the compact violet loading tooltip until the batch response lands.
	; macOS does not paint placeholder rows here — show_loading stays up.

	state_ref := state
	dispatch_fn := state["dispatch_fn"]
	; The success callback receives ``(text, meta := "")`` so the API path's
	; per-request token usage / cost block lands in the state map. Ollama's
	; async callback only passes ``text`` — extra positional args are dropped
	; at the call boundary, so the same signature works for both backends.
	dispatch_fn.Call(state["base_temp"],
		(text, meta := "") => _LLM_Engine_OnBatchSuccess(state_ref, text, meta),
		(failure := "") => _LLM_Engine_OnBatchFail(state_ref, failure))
}

; Each accepted response already owns the native usage domain. Aggregate
; fields independently: once a full-request sum cannot be represented, zero
; means unknown for that field until this exact request has finished.
_LLM_Engine_AccumulateUsage(state, meta) {
	if !(meta is Map)
		return
	if !state.Has("usage_unknown_fields")
		state["usage_unknown_fields"] := Map()
	Unknown := state["usage_unknown_fields"]
	for Field in ["prompt_tokens", "completion_tokens", "total_tokens"] {
		if Unknown.Has(Field)
			continue
		Previous := _LLMRemoteUsageCount(state.Get(Field, 0))
		Added := _LLMRemoteUsageCount(meta.Get(Field, 0))
		if Previous > 0x7FFFFFFFFFFFFFFF - Added {
			Unknown[Field] := true
			state[Field] := 0
		} else
			state[Field] := Previous + Added
	}
	Field := "est_cost_usd"
	if Unknown.Has(Field)
		return
	Previous := state.Get(Field, 0.0), Added := meta.Get(Field, 0.0)
	if _LLMRemote_CatalogPriceIsValid(Previous) && _LLMRemote_CatalogPriceIsValid(Added) {
		Total := Float(Previous) + Float(Added)
		if _LLMRemote_CatalogPriceIsValid(Total) {
			state[Field] := Total
			return
		}
	}
	Unknown[Field] := true
	state[Field] := 0.0
}

_LLM_Engine_OnBatchSuccess(state, text, meta := "") {
	global _LLM_Engine
	if !_LLM_Engine_IsCurrent(state)
		return
	; Capture per-request token usage when the backend provided it. Same
	; structure as the sequential path so the finalize step can emit a
	; unified keystats event regardless of dispatch strategy.
	_LLM_Engine_AccumulateUsage(state, meta)
	slots := _LLM_Engine_ParseSlots(text, state)
	state["slots"] := slots
	_LLM_Engine_FinalizeRequest(state)
}

_LLM_Engine_OnBatchFail(state, failure := "") {
	; Batch failures don't retry — the cost of a re-request is much higher
	; than for a single variant, and the user has already paid the latency
	; of the first attempt. Let the tooltip fade via its auto-dismiss
	; timer instead.
	global _LLM_Engine
	if !_LLM_Engine_IsCurrent(state)
		return
	; The provider's own verdict is logged like the variant path — a 402
	; quota refusal must be diagnosable from the log, not just a bare fail.
	if (failure is Map) {
		Msg := (failure.Has("message") && failure["message"] is String)
			? failure["message"] : ""
		Status := (failure.Has("status") && failure["status"] is Number)
			? Integer(failure["status"]) : 0
		Reason := (failure.Has("reason") && failure["reason"] is String)
			? failure["reason"] : "request_failed"
		if (Msg != "" || Status > 0)
			try LoggerWarn("LLM", "Batch prediction failed (reason={1}, status={2}): {3}.",
				Reason, Status, Msg)
	}
	; Keep slots empty + finalize so any subsequent cache hit is consistent.
	state["slots"]       := []
	state["dedup_stats"] := LLM_ApiCommon_NewDedupStats()
	_LLM_Engine_FinalizeRequest(state)
}

; Split a batch response on the ``===`` separator. Trims whitespace per
; block and drops empties. Mirrors HS's Parser.split_blocks behaviour
; (modules/llm/parser.lua) so the same model output yields the same
; predictions on both drivers.
; ``max_count`` (default 0 = unlimited) caps the output to prevent a
; hallucinating model from generating dozens of separators and saturating the
; tooltip or parser with unbounded allocations (llm-split-batch-no-cap).
_LLM_Engine_SplitBatchBlocks(raw, max_count := 0) {
	blocks := []
	if (raw == "")
		return blocks
	; Append a trailing separator so the last block is captured by the
	; while loop without a special case.
	work := raw . "==="
	pos := 1
	; ``s)`` flag is critical here: by default ``.`` does NOT match newlines
	; in PCRE, so a multi-line prediction block (which is the normal case for
	; the batch profile — TAIL_CORRECTED + NEXT_WORDS on separate lines)
	; would never match and the whole response would fall through to the
	; ``blocks.Length == 0`` fallback, packed as a single block.
	while RegExMatch(work, "s)(.*?)===", &m, pos) {
		piece := Trim(m[1], " `t`r`n")
		if (piece != "")
			blocks.Push(piece)
		pos := m.Pos + m.Len
		; Stop early when the caller requested a hard cap (llm-split-batch-no-cap)
		if (max_count > 0 and blocks.Length >= max_count)
			break
	}
	if (blocks.Length == 0 and raw != "")
		blocks.Push(Trim(raw, " `t`r`n"))
	return blocks
}

; Pumps one variant of the sequential loop. Recursively schedules itself
; from the success / fail callbacks until either ``requested`` slots are
; filled or ``max_attempts`` is exhausted.
_LLM_Engine_DispatchVariant(state) {
	global _LLM_Engine
	; Bail if a newer request has been fired since this variant was queued —
	; the closure may have been pending on the SetTimer queue and now lands
	; into stale context.
	if !_LLM_Engine_IsCurrent(state)
		return

	; Done? Either we got enough predictions or we ran out of attempts.
	if (state["slots"].Length >= state["requested"]
			or state["attempt_index"] > state["max_attempts"]) {
		_LLM_Engine_FinalizeRequest(state)
		return
	}

	variant_idx := state["attempt_index"]
	state["attempt_index"] := variant_idx + 1
	temp := LLM_ApiCommon_CandidateTemp(state["user_temp"], variant_idx, state["auto_raise"])
	Retry := state.Has("retry_call") ? state.Delete("retry_call") : 0
	if Retry
		temp := Retry["temp"]
	state["sent_temp"] := temp
	if state.Has("call_tokens")
		state["sent_tokens"] := Retry ? Retry["tokens"] : state["call_tokens"]

	; Reveal animation once earlier variants already filled a slot — keep the
	; violet loading tooltip while the in-flight variant is still empty
	; (macOS show_loading parity). Streaming / on_success paint real text.
	preview_slots := []
	for _, s in state["slots"]
		preview_slots.Push(s)
	pad_to := Min(variant_idx, state["requested"])
	while (preview_slots.Length < pad_to)
		preview_slots.Push(LLM_TOOLTIP_PLACEHOLDER)
	has_real_slot := false
	for _, s in preview_slots {
		if (s != "" and s != LLM_TOOLTIP_PLACEHOLDER) {
			has_real_slot := true
			break
		}
	}
	if (has_real_slot
			and !(state.Has("show_all_at_once") and state["show_all_at_once"])) {
		active_idx := 1
		for i, s in preview_slots {
			if (s != "" and s != LLM_TOOLTIP_PLACEHOLDER) {
				active_idx := i
				break
			}
		}
		LLM_Engine_OnResults(preview_slots, state["ctx"], active_idx, false,
			state["request_id"], state["semantic_signature"],
			state.Get("rewrite_edits", ""))
	}

	state_ref := state
	; Streaming path: when enabled and the backend exposes a streaming
	; dispatcher, on_partial fires per token so the tooltip updates the
	; in-flight slot live. on_success closes the slot with the final
	; text just like the non-streaming path. A retry never streams: it would
	; overwrite the growing preview, and only the plain path takes its budget.
	if (!Retry and state["streaming"] and state["dispatch_stream_fn"] != "") {
		this_slot_idx := state["slots"].Length + 1
		stream_fn := state["dispatch_stream_fn"]
		; ``(text, meta := "")`` signature matches both backends. The remote
		; path always passes meta with token usage; the Ollama path passes
		; only ``text`` and the default kicks in.
		stream_fn.Call(temp,
			(partial) => _LLM_Engine_OnStreamPartial(state_ref, this_slot_idx, partial),
			(text, meta := "") => _LLM_Engine_OnVariantSuccess(state_ref, text, meta),
			(failure := "") => _LLM_Engine_OnVariantFail(state_ref, failure))
		return
	}

	dispatch_fn := state["dispatch_fn"]
	; Same signature as the streaming branch — forward ``meta`` so the
	; finalize step can record token usage / cost. Without ``meta`` here
	; the API path silently zeroed those metrics in the keystats event.
	if Retry {
		try LoggerDebug("LLM", "Variant {1}/{2} retries with {3} tokens at temperature {4}.",
			variant_idx, state["max_attempts"], Retry["tokens"], Format("{:.2f}", temp))
		dispatch_fn.Call(temp,
			(text, meta := "") => _LLM_Engine_OnVariantSuccess(state_ref, text, meta),
			(failure := "") => _LLM_Engine_OnVariantFail(state_ref, failure),
			Retry["tokens"])
		return
	}
	dispatch_fn.Call(temp,
		(text, meta := "") => _LLM_Engine_OnVariantSuccess(state_ref, text, meta),
		(failure := "") => _LLM_Engine_OnVariantFail(state_ref, failure))
}

; Per-token streaming callback: paints the partial text into its slot in
; real time. The slot index is captured at dispatch time so multiple
; in-flight variants don't trip over each other. Same dedup is NOT applied
; here — we run the full text through dedup on on_success, where the
; comparison is meaningful.
; The partial goes through the prediction parser, as macOS (streaming_handler)
; and Linux (engine publish) do: the row offered for Tab is what accepting it
; types, never the model's raw TAIL_CORRECTED / NEXT_WORDS lines. A partial
; the parser cannot read yet keeps the rows already shown.
_LLM_Engine_OnStreamPartial(state, slot_idx, partial) {
	global _LLM_Engine
	if !_LLM_Engine_IsCurrent(state)
		return
	if state.Has("show_all_at_once") and state["show_all_at_once"]
		return
	Row := _LLM_Engine_ParsePartialRow(state, partial)
	; Parsing can log a refusal and yield: a newer request may own the tooltip.
	if !(Row is Map) || !_LLM_Engine_IsCurrent(state)
		return
	preview := []
	for _, s in state["slots"]
		preview.Push(s)
	while (preview.Length < slot_idx - 1)
		preview.Push("")
	preview.Push(Row["text"])
	; The erasures of the finished slots, plus the one the partial's accept
	; performs: a streamed correction is as acceptable as a final one.
	render_edits := Map()
	for text, slot_edit in state.Get("rewrite_edits", Map())
		render_edits[text] := slot_edit
	for text, slot_edit in Row["edits"] {
		if !render_edits.Has(text)
			render_edits[text] := slot_edit
	}
	state["stream_painted"] := true
	; Active = the slot currently streaming, so Tab during streaming still
	; produces something sensible.
	LLM_Engine_OnResults(preview, state["ctx"], slot_idx, false,
		state["request_id"], state["semantic_signature"], render_edits)
}

/**
 * Reads a streamed partial as the prediction parser does: the row offered for
 * Tab is what accepting it types, never the model's raw format lines.
 * @param {Map} state The request state.
 * @param {String} partial The text streamed so far.
 * @returns {Map|String} Map("text", row, "edits", erasures), or "" while the
 *     parser cannot read it yet (an unclosed thinking block shows nothing).
 */
_LLM_Engine_ParsePartialRow(state, partial) {
	visible := LLM_Parser_StripThinking(partial, true)
	if (Trim(visible, " `t`r`n") == "")
		return ""
	stats := "", edits := "", displays := ""
	parsed := LLM_Parser_ParseResponse(visible, state["ctx"],
		state.Has("ctx_tail") ? state["ctx_tail"] : state["ctx"],
		state.Has(ConfigLeaf.MIN_WORDS) ? state[ConfigLeaf.MIN_WORDS] : 1,
		state.Has(ConfigLeaf.MAX_WORDS) ? state[ConfigLeaf.MAX_WORDS] : 15,
		state.Has("is_batch") and state["is_batch"], state["requested"],
		&stats, &edits, &displays)
	if (parsed.Length == 0)
		return ""
	return Map("text", parsed[parsed.Length], "edits", edits is Map ? edits : Map())
}

; Takes a failed stream's row off offer before the retry answers (macOS
; AIM-001, Linux publish without the partial): the finished slots stay, and
; with none the loading surface comes back, so Tab cannot accept text the
; failed call never completed.
_LLM_Engine_WithdrawStream(state) {
	if !(state.Has("stream_painted") and state.Delete("stream_painted"))
		return
	if (state["slots"].Length == 0) {
		_LLM_Engine_ShowLoadingTooltip(true)
		return
	}
	LLM_Engine_OnResults(state["slots"], state["ctx"], 1, false,
		state["request_id"], state["semantic_signature"], state.Get("rewrite_edits", ""))
}

_LLM_Engine_OnVariantSuccess(state, text, meta := "") {
	global _LLM_Engine
	if !_LLM_Engine_IsCurrent(state) {
		try LoggerInfo("LLM", "Variant success ignored — superseded by newer typing.")
		return
	}
	; Accumulate token usage / cost across variants. The Ollama path does
	; not pass meta (its sync /api/generate response carries different
	; fields we don't bill on); the API path does. Missing values stay 0.
	_LLM_Engine_AccumulateUsage(state, meta)
	; Dedup against existing slots; skip empties. Comparison is case-SENSITIVE
	; via StrCompare(.., true): AHK v2's ``==`` operator is case-INSENSITIVE
	; for strings, so without StrCompare two predictions that differ only by
	; case ("Paris" vs "paris") would collapse into one slot.
	parsed := _LLM_Engine_ParseSlots(text, state)
	if (parsed.Length > 0)
		_LLM_Engine_KeepSlot(state, parsed[1])
	else
		_LLM_Engine_ArmRetry(state)
	; The paint below replaces a streamed row with the finished slots.
	if state.Has("stream_painted")
		state.Delete("stream_painted")
	; Paint the current accumulated slots so the user sees the new
	; prediction land immediately, even if more variants are still in
	; flight. Active = the first un-filled slot OR the last filled when
	; full so Tab always lands on a real prediction.
	active_idx := state["slots"].Length > 0 ? state["slots"].Length : 1
	if (state["slots"].Length >= state["requested"]) {
		active_idx := 1
	}
	if !(state.Has("show_all_at_once") and state["show_all_at_once"])
		LLM_Engine_OnResults(state["slots"], state["ctx"], active_idx, false,
			state["request_id"], state["semantic_signature"],
			state.Get("rewrite_edits", ""))
	_LLM_Engine_DispatchVariant(state)
}

_LLM_Engine_OnVariantFail(state, failure := "") {
	global _LLM_Engine
	if !_LLM_Engine_IsCurrent(state) {
		try LoggerInfo("LLM", "Variant failure ignored — superseded by newer typing.")
		return
	}
	; A failed stream falls back to the buffered request for the remaining
	; attempts, and its row leaves the offer before the retry answers.
	if (state.Has("streaming") and state["streaming"]) {
		state["streaming"] := false
		try LoggerInfo("LLM", "Streaming failed — retrying without streaming.")
	}
	_LLM_Engine_WithdrawStream(state)
	Reason := ""
	if (failure is Map and failure.Has("message"))
		Reason := failure["message"]
	else if (Type(failure) == "String")
		Reason := failure
	try LoggerWarn("LLM", "Variant {1}/{2} failed (model {3}): {4}.",
		state["attempt_index"] - 1, state["max_attempts"], state["model"], Reason)
	; A refused key is refused again: neither a retry nor another variant. The
	; attempt budget is spent so the dispatch below finalizes the request.
	if LLM_ApiCommon_IsAuthenticationFailure(failure) {
		try LoggerWarn("LLM", "Prediction stopped: the credential was refused (no retry).")
		state["attempt_index"] := state["max_attempts"] + 1
		_LLM_Engine_DispatchVariant(state)
		return
	}
	; The variant didn't yield a usable result. ``attempt_index`` already
	; advanced for the next attempt; the retry budget (max_attempts) caps
	; how often we keep trying.
	_LLM_Engine_ArmRetry(state)
	_LLM_Engine_DispatchVariant(state)
}

/**
 * Keeps one parsed prediction unless a slot already holds it, counting it in
 * the dedup stats. StrCompare(.., true) is case-sensitive: AHK's == is not, and
 * "Paris" and "paris" are two predictions.
 * @param {Map} state The request state.
 * @param {String} text The parsed prediction.
 * @returns {Integer} True when it took a new slot.
 */
_LLM_Engine_KeepSlot(state, text) {
	dup := false
	for _, s in state["slots"] {
		if (StrCompare(s, text, true) == 0) {
			dup := true
			break
		}
	}
	if !dup
		state["slots"].Push(text)
	state["dedup_stats"]["candidates"] += 1
	state["dedup_stats"][dup ? "duplicates" : "kept"] += 1
	return !dup
}

/**
 * True while `state` still describes the request the engine is waiting for.
 *
 * The engine bumps ``request_id`` on every fire, while the semantic signature
 * binds the callback to the model/prompt/API configuration that dispatched it.
 * Both must still match: request-id alone cannot distinguish two generations
 * for identical text across a live configuration or per-application profile
 * change. The check is repeated after every yielding finalization stage so a
 * stale callback cannot paint or re-seed the cache.
 * @param {Map} state The per-request state carried by the callback.
 * @returns {Integer} 1 when the request is still current.
 */
_LLM_Engine_IsCurrent(state) {
	global _LLM_Engine
	if !(state is Map) or !state.Has("request_id") or !state.Has("semantic_signature")
		return false
	current_id := _LLM_Engine.Has("request_id") ? _LLM_Engine["request_id"] : 0
	return (state["request_id"] == current_id
		and _LLM_Engine_SignaturesEqual(
			state["semantic_signature"], _LLM_Engine.Get("active_request_signature", "")))
}

; Transport admission may run under a native publication claim. This guard
; only reads validated RAM policy: no focus probe, logging or message pumping.
_LLM_Engine_SourceAppAllowed(SourceAppId) {
	global _LLM_Engine
	if !(_LLM_Engine is Map)
		return false
	Apps := _LLM_Engine.Get(ConfigLeaf.DISABLED_APPS, [])
	return Apps is Array && (Apps.Length == 0 || !_LLM_Engine_AppIsExcluded(SourceAppId, Apps))
}

_LLM_Engine_RequestSourceIsCurrent(RequestId, SemanticSignature, SourceAppId) {
	global _LLM_Engine
	PreviousCritical := Critical("On")
	try {
		return _LLM_Engine is Map && !A_IsSuspended && _LLM_Engine.Get("enabled", false)
			&& _LLM_Engine_RenderIdentityIsCurrent(RequestId, SemanticSignature)
			&& _LLM_Engine_SourceAppAllowed(SourceAppId)
	} finally Critical(PreviousCritical)
}

_LLM_Engine_RenderIdentityIsCurrent(RequestId, SemanticSignature) {
	return _LLM_Engine_IsCurrent(Map(
		"request_id", RequestId,
		"semantic_signature", SemanticSignature))
}

_LLM_Engine_FinalizeRequest(state) {
	global _LLM_Engine
	if !_LLM_Engine_IsCurrent(state)
		return
	if (state["slots"].Length == 0) {
		; Capture the presentation before logging can admit another request.
		Origin := _LLM_Engine_Port("tooltip").PresentedToken()
		if !_LLM_Engine_IsCurrent(state)
			return
		; Every variant failed — log a single ``llm_generation_failed`` so
		; the audit trail captures the failure instead of silently
		; dropping. The tooltip auto-dismisses via its own timer.
		try LoggerWarn("LLM", "All variants failed for model {1} — no tooltip rendered.", state["model"])
		if state.Get("request_start", 0) > 0
			try LLM_RequestLatency_Report(state["backend"], state.Get("provider", ""), state["model"],
				state["request_start"], "failed")
		; The request check rejects a logger reentry; the exact presentation
		; fence also protects a replacement admitted inside the hide path.
		if (_LLM_Engine_IsCurrent(state) and IsObject(Origin))
			try _LLM_Engine_Port("tooltip").Hide(Origin)
		try {
			app_name := ""
			try app_name := WIGetFocused()["appId"]
			KL_LogLlmFailed(Map(
				"app",            app_name,
				"context",        state["ctx"],
				; Same ``tag`` shape as the HS log_llm_failed event so a
				; unified log tail can regex-filter both drivers identically.
				"tag",            "<llm_failed/>",
				"backend",        state["backend"],
				"model",          state["model"],
				"system_prompt",  state["system_prompt"],
				"user_prompt",    state["ctx"],
				"failure_reason", "all_variants_failed"
			))
		}
		return
	}
	try LLM_ApiCommon_LogSummary((state.Has("is_batch") and state["is_batch"]) ? "batch" : "sequential", state["requested"], state["dedup_stats"], state["slots"].Length)
	RequestStarted := state.Get("request_start", 0)
	try LoggerInfo("LLM", Format("Prediction request #{1} received — {2} suggestion(s), generation_chain={3} ms.",
		state["request_id"], state["slots"].Length,
		RequestStarted > 0 ? TickElapsed(RequestStarted) : "unknown"))
	if RequestStarted > 0
		try LLM_RequestLatency_Report(state["backend"], state.Get("provider", ""), state["model"], RequestStarted, "ok")
	global _LLM_Ollama_IsReady
	if state.Get("backend", "") == "ollama"
		_LLM_Ollama_IsReady := true

	; Keystats event — same shape as HS (modules/keystats/init.lua /
	; M.log_llm) so a tail of the unified log reads identically across
	; drivers. The ``predictions`` field carries the full slot array now
	; rather than a single string. Token usage / cost / latency are
	; populated by the backend when the provider exposes them in its
	; response (OpenAI's ``usage`` block, Anthropic's ``usage`` block).
	try {
		app_name := ""
		try app_name := WIGetFocused()["appId"]
		evt := Map(
			"app",           app_name,
			"context",       state["ctx"],
			"predictions",   state["slots"],
			; ``tag`` mirrors the HS log_llm shape (modules/keystats/init.lua
			; M.log_llm) — a tail of the unified log can filter generations
			; with a single regex regardless of which driver produced them.
			"tag",           "<llm_generated></llm_generated>",
			"backend",       state["backend"],
			"model",         state["model"],
			"system_prompt", state["system_prompt"],
			"user_prompt",   state["ctx"]
		)
		; ``elapsed_ms`` is the round-trip latency from variant 1 dispatch to
		; the final render. Tracked via the ``request_start`` field stamped
		; into ``state`` at FirePrediction time so streaming + sequential +
		; batch all read the same wallclock.
		if state.Has("request_start") and state["request_start"] > 0
			; Wrap-safe: A_TickCount rolls over at ~49.7 days
			evt["elapsed_ms"] := (A_TickCount - state["request_start"] + 0x100000000) & 0xFFFFFFFF
		if state.Has("prompt_tokens")     and state["prompt_tokens"]     > 0
			evt["prompt_tokens"] := state["prompt_tokens"]
		if state.Has("completion_tokens") and state["completion_tokens"] > 0
			evt["completion_tokens"] := state["completion_tokens"]
		if state.Has("total_tokens")      and state["total_tokens"]      > 0
			evt["total_tokens"] := state["total_tokens"]
		if state.Has("est_cost_usd")      and state["est_cost_usd"]      > 0
			evt["est_cost_usd"] := state["est_cost_usd"]
		KL_LogLlm("generation", evt)
	}

	; Re-checked HERE — as the LAST statement before anything observable. The
	; entry check alone was never enough, but neither was a check placed above the
	; block: the summary log, the focused-window query and the keystats write all
	; yield, and a keystroke arriving in that window supersedes this request.
	; Painting anyway shows a prediction for text the user has already left (the
	; deferred tooltip hide that should correct it is skipped on the generation
	; mismatch the render itself creates), and seeding last_ctx with it hands the
	; stale context to the next request too, which then replays it from cache.
	if !_LLM_Engine_IsCurrent(state) {
		try LoggerInfo("LLM", "Prediction superseded before render — discarding request #{1}.", state["request_id"])
		return
	}
	Edits := state.Get("rewrite_edits", "")
	if (Edits is Map and Edits.Count > 0) {
		; A slot that erases typed text is never replayed from the cache: the
		; cache holds slot text without the erasure it needs, and replaying it
		; would append the fix to the typo. The next fire on this context asks
		; the model again.
		_LLM_Engine["last_ctx"]     := ""
		_LLM_Engine["last_results"] := []
		_LLM_Engine["last_semantic_signature"] := ""
		_LLM_Engine["last_result"]  := ""
	} else {
		_LLM_Engine["last_ctx"]     := state["ctx"]
		_LLM_Engine["last_results"] := state["slots"]
		_LLM_Engine["last_semantic_signature"] := state["semantic_signature"]
		; Keep ``last_result`` (singular) for the legacy cache hit path so any
		; external code still reading that field keeps working.
		_LLM_Engine["last_result"]  := state["slots"][1]
	}

	; ``request_id`` is threaded through so the render can gate once more on its
	; own side: the display-opts resolution runs between here and the paint, and
	; it can yield.
	LLM_Engine_OnResults(state["slots"], state["ctx"], 1, true,
		state["request_id"], state["semantic_signature"],
		state.Get("rewrite_edits", ""))
}

; Returns the max number of attempts for ``n`` requested predictions,
; honouring the retry policy loaded from the shared inference.json.
_LLM_Engine_MaxAttempts(n) {
	policy := LLM_ApiCommon_GetRetryPolicy()
	max_mult := policy[1]
	return Max(n, n * Max(1, Integer(max_mult)))
}

; Resolves the profile id for the currently-focused window. The user can
; map an app's process name (lower-cased) to a specific profile via the
; tray UI; the engine consults that map on every fire so changing apps
; mid-typing flips the prompt without any explicit toggle.
_LLM_Engine_ResolveProfileIdForApp(default_id) {
	global _LLM_Engine
	if !_LLM_Engine.Has(ConfigLeaf.APP_PROFILE_OVERRIDES)
		return default_id
	overrides := _LLM_Engine[ConfigLeaf.APP_PROFILE_OVERRIDES]
	if !(overrides is Map) or overrides.Count == 0
		return default_id
	; Pull the focused process via the WindowInfo adapter. WIGetFocused() can throw when no
	; window is focused (lock screen, transient menu); fall back to the
	; default in that case rather than blowing up the prediction.
	app := ""
	try app := WIGetFocused()["appId"]
	return LLM_AppProfile_Resolve(overrides, app, default_id)
}

; The twin of app_profile_overrides.lua `resolve`, so "slack" matches a reported "Slack.EXE".
LLM_AppProfile_Resolve(Overrides, App, DefaultId) {
	Key := LLM_AppIdentity_Normalize(App)
	if Key == "" || !Overrides.Has(Key) || !(Overrides[Key] is String) || Overrides[Key] == ""
		return DefaultId
	return Overrides[Key]
}

; Look up the active remote API entry from the engine state. Returns the entry
; record (Map or object) ready to feed into ``LLM_RemoteGenerate``, or "" when
; no entries are configured / no active id is set. Keeps the lookup logic out
; of the hot path so future changes (e.g. resolving by name, fallback chain)
; only touch one place.
; Parse raw model output into tooltip slot strings (macOS Parser + insert_prediction).
_LLM_Engine_ParseSlots(raw, state) {
	is_batch  := state.Has("is_batch") and state["is_batch"]
	; Defensive: batch state did not always include dedup_stats before the fix;
	; fall back to a fresh stats object so a missing key never throws in the
	; async callback (which swallows exceptions silently).
	dedup_ref := state.Has("dedup_stats") ? state["dedup_stats"] : LLM_ApiCommon_NewDedupStats()
	request_stats := dedup_ref
	edits     := Map()
	displays  := Map()
	result    := LLM_Parser_ParseResponse(
		raw,
		state["ctx"],
		state.Has("ctx_tail") ? state["ctx_tail"] : state["ctx"],
		state.Has(ConfigLeaf.MIN_WORDS) ? state[ConfigLeaf.MIN_WORDS] : 1,
		state.Has(ConfigLeaf.MAX_WORDS) ? state[ConfigLeaf.MAX_WORDS] : 15,
		is_batch,
		state["requested"],
		&dedup_ref,
		&edits,
		&displays
	)
	; The parser hands back a tally of this answer alone. It is the whole request
	; for a batch; otherwise _LLM_Engine_KeepSlot counts each answer as it settles.
	state["dedup_stats"] := is_batch ? dedup_ref : request_stats
	; Parsing can yield through a refusal diagnostic. The current request may
	; already own another context's display when that older parser returns.
	; Revalidate and publish as one bounded memory operation, with all parser
	; work and logging outside Critical. Pure parser/render helpers carry no
	; request identity; any supplied identity must be complete and current.
	PreviousCritical := Critical("On")
	try {
		if (state.Has("request_id") || state.Has("semantic_signature"))
				&& !_LLM_Engine_IsCurrent(state)
			return []
		_LLM_Engine_RememberSlotDisplays(state["ctx"], displays)
	} finally Critical(PreviousCritical)
	; The first erasure recorded for a slot text wins, like the slot itself: a
	; later duplicate is dropped by the dedup and must not replace its edit.
	if !state.Has("rewrite_edits")
		state["rewrite_edits"] := Map()
	for text, slot_edit in edits {
		if !state["rewrite_edits"].Has(text)
			state["rewrite_edits"][text] := slot_edit
	}
	return result
}

_LLM_Engine_GetActiveApiEntry() {
	global _LLM_Engine
	entries := _LLM_Engine.Has("api_entries") ? _LLM_Engine["api_entries"] : []
	if (Type(entries) != "Array" or entries.Length == 0)
		return ""
	active_id := _LLM_Engine.Has("api_entry_id") ? _LLM_Engine["api_entry_id"] : ""
	SeenIds := Map()
	Matched := ""
	for , e in entries {
		if e is Map
			id := e.Has("Id") ? e["Id"] : ""
		else if IsObject(e)
			id := e.HasOwnProp("Id") ? e.Id : ""
		else
			return ""
		if !(id is String) || Trim(id) == "" || SeenIds.Has(id)
			return ""
		SeenIds[id] := true
		if active_id != "" && id == active_id
			Matched := e
	}
	if Matched != ""
		return Matched
	; Fallback: first entry. Better than silent zero predictions when the
	; user has at least one entry configured but has not picked one yet.
	return entries[1]
}

/**
 * Multi-prediction tooltip update callback. Invoked by the variant loop
 * every time a new slot fills in (intermediate) and once more when the
 * full set is finalised. Mirrors the HS on_success(results, ms, is_final)
 * signature minus the timing field, which lives in the per-variant logs.
 *
 * @param {Array}    slots      - Slot strings (empty string = in-flight placeholder).
 * @param {string}   ctx        - The context that produced these slots.
 * @param {Integer}  active     - 1-based active slot index (the one Tab fires on).
 * @param {boolean}  is_final   - True only on the last update of a request.
 * @param {string}   request_id - Monotonic request identity that owns this render.
 * @param {string}   semantic_signature - Generation configuration that owns it.
 * @param {Map}      rewrite_edits - Slot text → erasure of the slots that are
 *     rewrites (LLM_Parser_ParseResponse); "" or empty when none are.
 */
LLM_Engine_OnResults(slots, ctx, active := 1, is_final := false, request_id := "", semantic_signature := "", rewrite_edits := "") {
	global _LLM_Engine, _LLM_Bridge_Buffer
	HasRewrites := (rewrite_edits is Map and rewrite_edits.Count > 0)
	; Inline auto-type mode (Copilot-style): the prediction is typed
	; directly into the active app instead of being shown in a tooltip.
	; We only auto-type on the FINAL render — typing per-token from
	; on_partial would race the user's own keystrokes with no clean way
	; to roll back. Letting the variant complete first means one
	; deterministic SendText burst with a known length.
	if (is_final and _LLM_Engine.Has(ConfigLeaf.INLINE_AUTOTYPE) and _LLM_Engine[ConfigLeaf.INLINE_AUTOTYPE]) {
		if (slots.Length > 0) {
			idx := Max(1, Min(active, slots.Length))
			text := slots[idx]
			; A rewrite erases what the user typed, so it is never applied without
			; the user's own accept: it goes to the tooltip like any other mode.
			if (HasRewrites and rewrite_edits.Has(text)) {
				try LoggerInfo("LLM", "Inline auto-type leaves a rewrite to the tooltip: it erases typed text.")
				text := ""
			}
			if (text != "") {
				; The request may have finished while the driver was suspended. Do
				; not turn a stale final result into synthetic foreground input.
				if A_IsSuspended {
					try LoggerInfo("LLM", "Inline auto-type skipped while suspended.")
					return
				}
				; The SAME staleness gate the tooltip render performs further down,
				; applied here because this branch returns before ever reaching it.
				; That gate exists because this thread can be pre-empted between the
				; caller check and the paint, and the consequence is far worse on this
				; path: a superseded tooltip paints a stale suggestion the user can
				; ignore, while a superseded inline auto-type SendTexts model output for
				; ABANDONED text straight into the document, where nothing takes it back
				; (llm-inline-autotype-injects-superseded-prediction).
				if (request_id != "" and !_LLM_Engine_IsCurrent(Map(
						"request_id", request_id, "semantic_signature", semantic_signature))) {
					try LoggerInfo("LLM", "Inline auto-type skipped — prediction superseded during render (request #{1}).", request_id)
					return
				}
				; Capture the request-owned target and all input generations. TextSend
				; rechecks them at the real direct/paste boundary, then emits through
				; SendInput and commits every RAM mirror before physical input resumes.
				Source := _LLM_Engine_RequestAcceptSourceForRender(request_id)
				AdmissionSeed := _LLM_Bridge_CaptureAdmissionSeed(Source)
				Transaction := _LLM_Bridge_NewInjectionTransaction(
					text, AdmissionSeed, request_id, true, slots, idx)
				TextSend(text, _LLM_Bridge_InjectionOptions(Transaction),
					LLM_Engine_OnInlineInjectComplete.Bind(Transaction))
				; Don't fall through to the tooltip — inline mode owns
				; the entire UI surface for this prediction.
				return
			}
		}
	}

	; Each slot goes to the tooltip with what its line reads. A rewrite slot is
	; shown as the rewritten sentence and carries the erasure its accept
	; performs, on every render: an intermediate slot is as acceptable as a
	; final one. A parsed prediction is shown as the parser read it: the typed
	; tail it corrects (grey), the correction (green) and the next words
	; (orange). A slot the parser never saw whole (a partial stream, a cache
	; hit sliced by what was typed since) stays a plain string, which the
	; tooltip reads as words still to come.
	; A correction that erases typed text is shown as the parser read it too,
	; and carries its erasure like a rewrite.
	display_slots := []
	for _, s in slots {
		SlotEdit := (HasRewrites and s != "" and rewrite_edits.Has(s)) ? rewrite_edits[s] : 0
		if !(SlotEdit is Map)
			display_slots.Push(_LLM_Engine_DisplaySlot(s, ctx))
		else if SlotEdit.Get("rewrite", true)
			display_slots.Push(_LLM_Engine_RewriteDisplaySlot(s, SlotEdit))
		else
			display_slots.Push(_LLM_Engine_CorrectionDisplaySlot(s, ctx, SlotEdit))
	}

	_LLM_Engine_ApplyTooltipDisplayOpts(slots.Length)
	; Last staleness gate, on the render's own side. The display-opts resolution
	; queries the focused window, so this thread can be pre-empted between the
	; caller's check and the paint. Painting after a supersede leaves a prediction
	; for abandoned text on screen that the keystroke's deferred hide can no longer
	; dismiss, because the paint itself bumps the tooltip generation it compares.
	if (request_id != "" and !_LLM_Engine_IsCurrent(Map(
			"request_id", request_id, "semantic_signature", semantic_signature))) {
		try LoggerInfo("LLM", "Prediction superseded during render — discarding request #{1}.", request_id)
		return
	}
	; A hotstring preview shown meanwhile keeps the surface: the answer is
	; dropped, and the chain armed when the preview closes asks again.
	if (request_id != "" && _LLM_Engine_RequestHeldByHotstring(request_id)) {
		try LoggerDebug("LLM", "Prediction #{1} dropped: a hotstring tooltip is shown.", request_id)
		return
	}
	; Freeze the chain timings BEFORE the final render, not after it. The render
	; reads TtftMs / TtltMs synchronously while building the info bar, so this
	; ordering shows the same durations in a single rebuild — where the previous
	; order paid one full tooltip rebuild for the prediction and a second one whose
	; only purpose was to print the duration onto it.
	if is_final
		try _LLM_Engine_Port("tooltip").MarkChainTiming(A_TickCount)
	RenderAcceptSource := _LLM_Engine_RequestAcceptSourceForRender(request_id)
	PresentationMeta := Map(
		"offer_id", request_id,
		"accept_source", RenderAcceptSource,
		"app_name", (RenderAcceptSource is Map)
			? RenderAcceptSource.Get("app_name", "") : "",
		"is_final", is_final ? true : false
	)
	if request_id != ""
		PresentationMeta["render_guard"] :=
			_LLM_Engine_RenderIdentityIsCurrent.Bind(
				request_id, semantic_signature)
	; The common surface transaction publishes pixels, slots, active index,
	; acceptance target and lifecycle metrics as one owner. A refused/stale render
	; therefore cannot emit llm_suggested or replace the source of visible A.
	RenderStarted := HotPath_Now()
	RenderReceipt := _LLM_Engine_Port("tooltip").Show(display_slots, active, is_final, PresentationMeta)
	HotPath_LogIfSlow("LLM.Render", RenderStarted, "final=" . (is_final ? "true" : "false"))
	_LLM_Engine_PerformanceRender(request_id, RenderReceipt, is_final)
}

; Keep one bounded record: superseded callbacks cannot borrow a newer clock.
_LLM_Engine_PerformancePath(RequestId, Path) {
	global _LLM_Engine
	Perf := _LLM_Engine.Get("performance_request", 0)
	if !IsObject(Perf) || Perf.Id != RequestId
		return false
	Perf.Path := Path
	try LoggerInfo("LLM", Format("Prediction request #{1} dispatch: path={2}, backend={3}, prepare={4} ms.",
		RequestId, Path, _LLM_Engine.Get("backend", "unconfigured"), TickElapsed(Perf.Started)))
	return true
}

; A positive committed render receipt proves pixels, not merely result arrival.
_LLM_Engine_PerformanceRender(RequestId, Receipt, IsFinal) {
	global _LLM_Engine
	Perf := _LLM_Engine.Get("performance_request", 0)
	if !IsObject(Perf) || Perf.Id != RequestId
		return false
	Visible := (Receipt is Integer) && Receipt > 0
	if IsFinal && !Perf.FinalLogged {
		Perf.FinalLogged := true
		Stage := Visible ? "final_visible" : "final_refused"
	} else if Visible && !Perf.FirstVisible {
		Stage := "first_visible"
	} else
		return false
	if Visible
		Perf.FirstVisible := true
	try LoggerInfo("LLM", Format("Prediction request #{1} presentation: stage={2}, path={3}, request_to_present={4} ms.",
		RequestId, Stage, Perf.Path, TickElapsed(Perf.Started)))
	return true
}

; What the lines of the slots parsed for one context read, by slot text. The
; slots travel as plain strings (dedup, cache, acceptance), so what the parser
; knows beyond the text to type is kept here until the render. One context at
; a time: a new context replaces the previous one's entries.
_LLM_Engine_SlotDisplayStore() {
	static Store := { Ctx: "", ByText: Map() }
	return Store
}

/**
 * Records what the lines of freshly parsed slots read. The first record of a
 * slot text wins, like the slot itself: a later duplicate is dropped by the
 * dedup and must not replace it.
 * @param {String} Ctx The context the slots answer.
 * @param {Map} Displays Slot text → display (LLM_Parser_ParseResponse).
 */
_LLM_Engine_RememberSlotDisplays(Ctx, Displays) {
	Store := _LLM_Engine_SlotDisplayStore()
	if (StrCompare(Store.Ctx, Ctx, true) != 0) {
		Store.Ctx := Ctx
		Store.ByText := Map()
	}
	for Text, Display in Displays {
		if !Store.ByText.Has(Text)
			Store.ByText[Text] := Display
	}
}

; Drops every recorded display with the context it belongs to. Called with the
; prediction cache: both hold text the user typed.
_LLM_Engine_ForgetSlotDisplays() {
	Store := _LLM_Engine_SlotDisplayStore()
	Store.Ctx := ""
	Store.ByText := Map()
}

/**
 * Builds the tooltip slot of a prediction: its text to type, with what its
 * line reads when the parser recorded it for this context.
 * @param {String} Text The slot text (to_type).
 * @param {String} Ctx The context the slot answers.
 * @returns {Object|String} { Text, Chunks, NextWords, HasCorrections }, or
 *     Text alone when nothing was recorded.
 */
_LLM_Engine_DisplaySlot(Text, Ctx) {
	Store := _LLM_Engine_SlotDisplayStore()
	if (Text == "" or StrCompare(Store.Ctx, Ctx, true) != 0 or !Store.ByText.Has(Text))
		return Text
	Display := Store.ByText[Text]
	return {
		Text: Text,
		Chunks: Display["chunks"],
		NextWords: Display["nw"],
		HasCorrections: Display["has_corrections"],
		DisableBold: Display.Get("disable_bold", false)
	}
}

/**
 * Builds the tooltip slot of a correction that erases typed text: the line the
 * parser read (the typed tail, the correction, the next words) with the
 * erasure its accept performs. Without a recorded reading it is shown like a
 * rewrite, as the text it keeps then the text it types.
 * @param {String} Text The slot text (to_type).
 * @param {String} Ctx The context the slot answers.
 * @param {Map} Edit Map("deletes", Codepoints, "deleted_text", Text, "span", Span).
 * @returns {Object} { Text, Chunks, NextWords, HasCorrections, Deletes,
 *     DeletedText, RewriteSpan }.
 */
_LLM_Engine_CorrectionDisplaySlot(Text, Ctx, Edit) {
	Slot := _LLM_Engine_DisplaySlot(Text, Ctx)
	if !IsObject(Slot)
		return _LLM_Engine_RewriteDisplaySlot(Text, Edit)
	Slot.Deletes := Edit["deletes"]
	Slot.DeletedText := Edit["deleted_text"]
	Slot.RewriteSpan := Edit["span"]
	return Slot
}

/**
 * Builds the tooltip slot of a rewrite: the rewritten sentence (the part of the
 * span it keeps, then the replacement), plus the erasure accepting it performs.
 * Text stays the typed replacement alone, as for every slot the bridge accepts.
 * @param {String} Text The slot text (to_type).
 * @param {Map} Edit Map("deletes", Codepoints, "deleted_text", Text, "span", Span).
 * @returns {Object} { Text, Chunks, NextWords, HasCorrections, Deletes,
 *     DeletedText, RewriteSpan }.
 */
_LLM_Engine_RewriteDisplaySlot(Text, Edit) {
	Span := Edit["span"]
	DeletedText := Edit["deleted_text"]
	Kept := SubStr(Span, 1, StrLen(Span) - StrLen(DeletedText))
	Chunks := []
	if (Kept != "")
		Chunks.Push({ type: "equal", text: Kept })
	Chunks.Push({ type: "insert", text: Text })
	return {
		Text: Text,
		Chunks: Chunks,
		NextWords: "",
		HasCorrections: true,
		Deletes: Edit["deletes"],
		DeletedText: DeletedText,
		RewriteSpan: Span
	}
}

LLM_Engine_OnInlineInjectComplete(Transaction, Ok := true, ErrorMessage := "") {
	if !Ok {
		try LoggerWarn("LLM", "Inline auto-type was not injected: {1}", ErrorMessage)
		return
	}
	if (ErrorMessage != "")
		try LoggerWarn("LLM", "Inline output completed with a non-retryable warning: {1}", ErrorMessage)
}

_LLM_Engine_ResolveBackendLabel() {
	global _LLM_Engine
	backend := _LLM_Engine.Has("backend") ? _LLM_Engine["backend"] : "ollama"
	if (backend = "mlx")
		return "MLX 🚀"
	if (backend = "ollama")
		return "Ollama 🦙"
	return ""
}

_LLM_Engine_TrimProfileLabel(label) {
	if (Type(label) != "String" or label = "")
		return ""
	clean := Trim(label)
	if (clean = "")
		return ""
	if RegExMatch(clean, "^(.*?)\s*—", &m) {
		head := Trim(m[1])
		if (head != "")
			return head
	}
	return RegExReplace(clean, "\s*—\s*$", "")
}

/**
 * Pieces of the info bar in display order: request_plan/info_bar.lua `parts`.
 * @param {Map} Spec model, backend, profile_label, position (index, count), require_model.
 * @returns {Array|Integer} The strings, or 0 when nothing is to be shown.
 */
LLM_InfoBar_Parts(Spec) {
	Model := Spec.Get("model", "")
	if Spec.Get("require_model", false) && Model == ""
		return 0
	Parts := []
	if Model != ""
		Parts.Push(Model)
	if Spec.Get("backend", "") != ""
		Parts.Push(Spec["backend"])
	Short := _LLM_Engine_TrimProfileLabel(Spec.Get("profile_label", ""))
	if Short != ""
		Parts.Push(Short)
	if Spec.Has("position") {
		Position := Spec["position"]
		if !(Position is Map) || !IsNumber(Position.Get("index", "")) || Position.Get("index", "") is String
				|| !IsNumber(Position.Get("count", "")) || Position.Get("count", "") is String
			throw ValueError("position must be { index, count } numbers")
		if Position["count"] > 1
			Parts.Push(Position["index"] . "/" . Position["count"])
	}
	return Parts.Length ? Parts : 0
}

/**
 * The info bar pieces of a prediction: LLM_InfoBar_Parts with a model required.
 * @param {String} modelName The model that answers.
 * @param {String} backend The backend label, "" for none.
 * @param {String} profileName The prompt's label, shortened by LLM_InfoBar_Parts.
 * @returns {Array} The pieces, empty when nothing is to be shown.
 */
_LLM_Engine_InfoBarParts(modelName, backend := "", profileName := "") {
	Parts := LLM_InfoBar_Parts(Map("model", modelName, "backend", backend,
		"profile_label", profileName, "require_model", true))
	return (Parts is Array) ? Parts : []
}

/**
 * Joins info bar pieces the way the Windows tooltip prints them.
 * @param {Array} Parts From _LLM_Engine_InfoBarParts.
 * @returns {String}
 */
_LLM_Engine_JoinInfoBarParts(Parts) {
	out := ""
	for i, p in Parts
		out .= (i = 1) ? p : " — " . p
	return out
}

_LLM_Engine_BuildInfoBarText(modelName, backend := "", profileName := "") {
	return _LLM_Engine_JoinInfoBarParts(_LLM_Engine_InfoBarParts(modelName, backend, profileName))
}





; ========================================
; ========================================
; ======= 2/ Concurrent Candidates =======
; ========================================
; ========================================

/**
 * Sends every candidate of a request at once, as a concurrent plan says
 * (LLM_RequestPlanBatching, a backend of candidates.concurrent_backends): three
 * requests in a row cost three full latencies before the last candidate, at
 * once Ollama decodes them together on its parallel slots and the shared cached
 * prefix (on a one-slot server they queue, never worse). Each candidate keeps
 * its rung of the shared temperature ladder and streams into its own row; a
 * failed or unusable one is retried within max_attempts, never streamed, and
 * the request finalizes once every candidate settled. Each candidate is one
 * entry of the Ollama transport's registries (a stream handle or an async
 * slot), so every cancel path (LLM_Engine_CancelInflight, StopGeneration)
 * terminates all of their curl processes, and _LLM_Engine_IsCurrent keeps a
 * late answer of a cancelled candidate inert.
 * @param {Map} state The request state _LLM_Engine_DispatchVariant also takes.
 */
_LLM_Engine_DispatchConcurrent(state) {
	if !_LLM_Engine_IsCurrent(state)
		return
	state["in_flight"] := 0
	; Candidate id -> its streamed row, painted beside the finished slots.
	state["partials"] := Map()
	; A launch can settle at once (a refused spawn fails synchronously): the
	; request must not finalize before its last sibling was even sent.
	state["launching"] := true
	try {
		Loop state["requested"] {
			if !_LLM_Engine_IsCurrent(state)
				break
			_LLM_Engine_LaunchCandidate(state, 0)
		}
	} finally state["launching"] := false
	try LoggerDebug("LLM", "Request #{1}: {2} candidates sent at once.", state["request_id"], state["requested"])
	_LLM_Engine_SettleConcurrent(state)
}

/**
 * Sends one candidate: the next rung of the ladder, or a retry's raised budget.
 * @param {Map} state The request state.
 * @param {Map|Integer} Retry Map("tokens", "temp") of a retry, or 0.
 */
_LLM_Engine_LaunchCandidate(state, Retry) {
	variant_idx := state["attempt_index"]
	state["attempt_index"] := variant_idx + 1
	Streams := !Retry && state["streaming"] && state["dispatch_stream_fn"] != ""
	cand := Map("id", variant_idx, "settled", false, "streams", Streams,
		"temp", Retry ? Retry["temp"] : LLM_ApiCommon_CandidateTemp(state["user_temp"], variant_idx, state["auto_raise"]),
		"tokens", Retry ? Retry["tokens"] : state["call_tokens"])
	; Counted before the call: a synchronous failure settles it at once.
	state["in_flight"] += 1
	OnSuccess := (text, meta := "") => _LLM_Engine_OnCandidateSuccess(state, cand, text, meta)
	OnFail := (failure := "") => _LLM_Engine_OnCandidateFail(state, cand, failure)
	if Streams {
		state["dispatch_stream_fn"].Call(cand["temp"],
			(partial) => _LLM_Engine_OnCandidatePartial(state, cand, partial), OnSuccess, OnFail)
		return
	}
	if Retry {
		try LoggerDebug("LLM", "Candidate {1}/{2} retries with {3} tokens at temperature {4}.",
			variant_idx, state["max_attempts"], Retry["tokens"], Format("{:.2f}", cand["temp"]))
		state["dispatch_fn"].Call(cand["temp"], OnSuccess, OnFail, Retry["tokens"])
		return
	}
	state["dispatch_fn"].Call(cand["temp"], OnSuccess, OnFail)
}

/**
 * Takes the one terminal callback of a candidate of the current request.
 * @returns {Integer} False for a superseded request or a candidate already settled.
 */
_LLM_Engine_ClaimCandidate(state, cand) {
	if !_LLM_Engine_IsCurrent(state) || cand["settled"]
		return false
	cand["settled"] := true
	state["in_flight"] -= 1
	return true
}

; A streamed partial of one candidate takes that candidate's own row.
_LLM_Engine_OnCandidatePartial(state, cand, partial) {
	if !_LLM_Engine_IsCurrent(state) || cand["settled"]
		return
	if state.Get("show_all_at_once", false)
		return
	Row := _LLM_Engine_ParsePartialRow(state, partial)
	; Parsing can yield: a newer request or this candidate's end may come first.
	if !(Row is Map) || !_LLM_Engine_IsCurrent(state) || cand["settled"]
		return
	state["partials"][cand["id"]] := Row
	_LLM_Engine_PaintConcurrent(state, cand["id"])
}

_LLM_Engine_OnCandidateSuccess(state, cand, text, meta := "") {
	if !_LLM_Engine_ClaimCandidate(state, cand) {
		try LoggerInfo("LLM", "Candidate success ignored — superseded by newer typing.")
		return
	}
	_LLM_Engine_AccumulateUsage(state, meta)
	if state["partials"].Has(cand["id"])
		state["partials"].Delete(cand["id"])
	Retry := 0
	parsed := _LLM_Engine_ParseSlots(text, state)
	if (parsed.Length > 0)
		_LLM_Engine_KeepSlot(state, parsed[1])
	else
		Retry := _LLM_Engine_CandidateRetry(cand)
	_LLM_Engine_PaintConcurrent(state, 0)
	_LLM_Engine_ContinueConcurrent(state, Retry)
}

_LLM_Engine_OnCandidateFail(state, cand, failure := "") {
	if !_LLM_Engine_ClaimCandidate(state, cand) {
		try LoggerInfo("LLM", "Candidate failure ignored — superseded by newer typing.")
		return
	}
	; A failed stream's row leaves the offer before the retry answers (AIM-001),
	; and the remaining attempts are buffered, as on the sequential path.
	if state["partials"].Has(cand["id"]) {
		state["partials"].Delete(cand["id"])
		_LLM_Engine_PaintConcurrent(state, 0)
	}
	if cand["streams"] && state["streaming"] {
		state["streaming"] := false
		try LoggerInfo("LLM", "Streaming failed — retrying without streaming.")
	}
	Reason := ""
	if (failure is Map and failure.Has("message"))
		Reason := failure["message"]
	else if (Type(failure) == "String")
		Reason := failure
	try LoggerWarn("LLM", "Candidate {1}/{2} failed (model {3}): {4}.",
		cand["id"], state["max_attempts"], state["model"], Reason)
	; A refused key is refused again: no retry and no other candidate.
	if LLM_ApiCommon_IsAuthenticationFailure(failure) {
		try LoggerWarn("LLM", "Prediction stopped: the credential was refused (no retry).")
		state["attempt_index"] := state["max_attempts"] + 1
		_LLM_Engine_SettleConcurrent(state)
		return
	}
	_LLM_Engine_ContinueConcurrent(state, _LLM_Engine_CandidateRetry(cand))
}

/**
 * The retry of a failed or unusable candidate: its own budget plus the
 * policy's room, its own temperature plus the policy's step.
 * @returns {Map} Map("tokens", "temp").
 */
_LLM_Engine_CandidateRetry(cand) {
	Policy := LLM_ApiCommon_GetRetryPolicy()
	return Map("tokens", _LLM_Engine_RetryTokenBudget(cand["tokens"], Policy[3]),
		"temp", Min(_LLM_Common_Cfg("diversity_temperature", "max_temperature"), cand["temp"] + Policy[2]))
}

/**
 * Replaces a settled candidate that left a slot empty (a failure, an unusable
 * or duplicate answer) while the attempt budget lasts, then finalizes once
 * nothing is in flight.
 * @param {Map|Integer} Retry The retry of the settled candidate, or 0 for a
 *     fresh rung of the ladder.
 */
_LLM_Engine_ContinueConcurrent(state, Retry) {
	if !_LLM_Engine_IsCurrent(state)
		return
	if (state["slots"].Length + state["in_flight"] < state["requested"]
			&& state["attempt_index"] <= state["max_attempts"])
		_LLM_Engine_LaunchCandidate(state, Retry)
	_LLM_Engine_SettleConcurrent(state)
}

; Finalizes the request once, when every candidate settled.
_LLM_Engine_SettleConcurrent(state) {
	if !_LLM_Engine_IsCurrent(state)
		return
	if state["launching"] || state["in_flight"] > 0 || state.Get("concurrent_done", false)
		return
	state["concurrent_done"] := true
	_LLM_Engine_FinalizeRequest(state)
}

/**
 * Paints the finished slots, then every candidate still streaming in its own
 * row. With nothing left to offer after a painted row was withdrawn, the
 * loading surface comes back so Tab cannot accept an unfinished call.
 * @param {Integer} ActiveId The candidate whose row is active, or 0.
 */
_LLM_Engine_PaintConcurrent(state, ActiveId) {
	if state.Get("show_all_at_once", false)
		return
	Rows := []
	for _, s in state["slots"]
		Rows.Push(s)
	Active := (state["slots"].Length > 0 && state["slots"].Length < state["requested"]) ? state["slots"].Length : 1
	Edits := Map()
	for text, slot_edit in state.Get("rewrite_edits", Map())
		Edits[text] := slot_edit
	; Integer keys enumerate in ascending order: the rows keep the send order.
	for Id, Row in state["partials"] {
		Rows.Push(Row["text"])
		if (Id == ActiveId)
			Active := Rows.Length
		for text, slot_edit in Row["edits"] {
			if !Edits.Has(text)
				Edits[text] := slot_edit
		}
	}
	if (Rows.Length == 0) {
		if state.Get("concurrent_painted", false)
			_LLM_Engine_ShowLoadingTooltip(true)
		return
	}
	state["concurrent_painted"] := true
	LLM_Engine_OnResults(Rows, state["ctx"], Active, false,
		state["request_id"], state["semantic_signature"], Edits)
}
