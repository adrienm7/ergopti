; tests/unit/ai/prediction/test_prediction_fire_flow.ahk

; ==============================================================================
; MODULE: From the Debounce to the Backend Call (Windows)
; DESCRIPTION:
; Fires LLM_Engine_FirePrediction on recorded ports and checks what leaves the
; engine: nothing while a gate holds, a cached answer instead of a request, a
; postponed request with everything it was fired with, or the backend calls with
; their prompt, context, budget and temperature.
;
; FEATURES & RATIONALE:
; 1. One gate, one scenario where it alone holds and one where it does not.
; 2. The Ollama job is read where the transport parks it behind a busy slot, so
;    no process is launched; the API request is read on the HTTP port.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

; The typed text of most scenarios; its last five words are the tail.
global LXF_BUFFER := "Demain je vais au marché"

; Fires one request from this process' own window.
_LXF_Fire(Buffer := LXF_BUFFER, Override := 0) {
	LLM_Engine_FirePrediction(Buffer, _LXA_Source(), Override)
}

; Asserts that a fire left the engine as it was and reached no port.
_LXF_AssertNothingHappened(World, Why) {
	global _LLM_Engine
	AssertEqual("", World.Order(), Why . ": no port is called")
	AssertEqual(40, _LLM_Engine["request_id"], Why . ": the current request stays current")
}

; A request plan that gives one fixed dispatch decision and records what is sent.
class _LXF_Plan {
	__New(Decision) {
		this.Decision := Decision
		this.Sent := []
		this.Asked := []
	}

	OnDispatch(Request, NowMs) {
		this.Asked.Push(Request["explicit"])
		return [this.Decision]
	}

	OnSent(NowMs) {
		this.Sent.Push(NowMs)
	}

	OnCancel() {
		return []
	}
}

/**
 * Runs Body() with an admitted Ollama origin, and puts the transport back.
 * @param {Integer} Busy Whether another request holds the single slot, so that
 *     the engine's job is parked, readable and never launched.
 * @param {Func} Body The scenario.
 */
_LXF_WithOllama(Busy, Body) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams, _LLM_Ollama_LastSweepTick
	global _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_AuxCleanupDebt, _LLM_ManagedBootstrap
	global LLM_Defaults, LLM_OLLAMA_PORT, LLM_OLLAMA_BASE_URL, LLM_OLLAMA_KEEP_ALIVE
	Names := ["_LLM_Ollama_LastSweepTick", "_LLM_AuxGeneration", "_LLM_AuxOwners", "_LLM_AuxCleanupDebt",
		"_LLM_ManagedBootstrap", "LLM_OLLAMA_PORT", "LLM_OLLAMA_BASE_URL", "LLM_OLLAMA_KEEP_ALIVE"]
	Saved := Map()
	for Name in Names
		Saved[Name] := %Name%
	HadDefaults := IsSet(LLM_Defaults)
	if HadDefaults
		SavedDefaults := LLM_Defaults
	try {
		SetTimer(_LLM_Ollama_StreamCleanupOrphans, 0)
		_LLM_Ollama_LastSweepTick := A_TickCount
		_LLM_AuxOwners := Map(), _LLM_AuxCleanupDebt := Map(), _LLM_ManagedBootstrap := 0
		LLM_Defaults_Load()
		AssertTrue(LLM_Ollama_LoadDefaults(), "the shipped defaults give an admitted server origin")
		if Busy
			_LLM_Ollama_Async[1000000] := Map("cancelled", false)
		Body()
	} finally {
		_LLM_Ollama_Pending := ""
		if _LLM_Ollama_Async.Has(1000000)
			_LLM_Ollama_Async.Delete(1000000)
		for RequestId, Entry in _LLM_Ollama_Async.Clone() {
			Entry["cancelled"] := true
			_LLM_Ollama_CleanupCurlFiles(Entry)
			_LLM_Ollama_DeleteAsyncOwned(RequestId, Entry)
		}
		_LLM_Ollama_ActiveStreams := []
		for Name in Names
			%Name% := Saved[Name]
		LLM_Defaults := HadDefaults ? SavedDefaults : unset
	}
}





; =========================================
; =========================================
; ======= 2/ Gates before a request =======
; =========================================
; =========================================

; A timer may outlive the engine it was armed for.
_LXF_TornDownEngine() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Warning := "A debounce timer fired against a torn-down engine — prediction dropped."
		for Index, Remains in ["", Map(), Map("request_id", 3)] {
			World.Clear()
			_LLM_Engine := Remains
			_LXF_Fire()
			AssertEqual(1, World.Logged(Warning), "torn-down engine " . Index)
			AssertEqual("", World.Order())
			if (Remains is Map)
				AssertFalse(Remains.Has("timer_active"), "a stale timer writes nothing into what is left")
		}
	}
}
Test("LLM fire: a timer that outlives its engine is dropped", _LXF_TornDownEngine)

_LXF_ClosedGates() {
	for Index, Row in [["disabled", Map("enabled", false), LXF_BUFFER], ["empty text", Map(), ""]]
		_LXA_Run(Row[2], _LXF_AssertClosedGate.Bind(Row[1], Row[3]))
	_LXA_Run(Map(), _Open)
	_Open(World) {
		global _LLM_Engine
		_LLM_Engine["timer_active"] := true
		_LXF_Fire()
		AssertEqual("chain_start loading post", World.Order(), "the open gates let the request through")
		AssertEqual(41, _LLM_Engine["request_id"])
		AssertFalse(_LLM_Engine["timer_active"], "the timer that fired is no longer armed")
	}
}
_LXF_AssertClosedGate(Why, Buffer, World) {
	global _LLM_Engine
	_LLM_Engine["timer_active"] := true
	_LXF_Fire(Buffer)
	_LXF_AssertNothingHappened(World, Why)
	AssertFalse(_LLM_Engine["timer_active"], Why . ": the timer that fired is no longer armed")
}
Test("LLM fire: a disabled engine and an empty text send nothing", _LXF_ClosedGates)

_LXF_PausedDriver() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		Suspend(true)
		try
			_LXF_Fire()
		finally
			Suspend(false)
		_LXF_AssertNothingHappened(World, "paused")
	}
}
Test("LLM fire: a timer armed before the pause sends nothing during it", _LXF_PausedDriver)

; The preview switch governs the automatic bubble only.
_LXF_PreviewSwitch() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global HSE_PreviewSwitches
		HSE_PreviewSwitches := Map("preview_ai_enabled", false)
		_LXF_Fire()
		_LXF_AssertNothingHappened(World, "preview switched off")
		AssertEqual(1, World.Logged("Automatic prediction skipped: the AI preview switch is off."))
		_LXF_Fire(, Map("profile_id", "basic"))
		AssertEqual(1, World.Posts.Length, "a prompt asked for by name is no preview")
	}
}
Test("LLM fire: the preview switch stops automatic predictions only", _LXF_PreviewSwitch)

_LXF_HotstringTooltipFirst() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _TooltipActiveSurface
		_TooltipActiveSurface := {}
		AssertTrue(TooltipIsVisible(), "precondition: a hotstring tooltip is shown")
		_LXF_Fire()
		_LXF_AssertNothingHappened(World, "hotstring tooltip")
		AssertEqual(1, World.Logged("Automatic prediction deferred: a hotstring tooltip is shown."))
		_LXF_Fire(, Map("profile_id", "basic", "live", true))
		_LXF_AssertNothingHappened(World, "hotstring tooltip, live")
		AssertEqual(1, World.Logged("Live prediction deferred: a hotstring tooltip is shown."))
		_LXF_Fire(, Map("profile_id", "basic", "live", false))
		AssertEqual(1, World.Posts.Length, "a prompt asked for by name does not wait")
	}
}
Test("LLM fire: a hotstring tooltip keeps the surface, and the log names who waited", _LXF_HotstringTooltipFirst)

; Runs one fire from a focused field with the password gate as given.
_LXF_FireFromField(FieldOptions, Settings, Source, Body) {
	global SFD_FIELD_CACHE, SFD_PASSWORD_LATCH
	SavedCache := SFD_FIELD_CACHE, SavedLatch := SFD_PASSWORD_LATCH
	SFD_FIELD_CACHE := SavedCache.Clone()
	try
		_LXA_WithFocusedField(FieldOptions, _Focused)
	finally
		SFD_FIELD_CACHE := SavedCache, SFD_PASSWORD_LATCH := SavedLatch
	_Focused(Window, Field) {
		_LXA_Run(Settings, _Body)
	}
	_Body(World) {
		LLM_Engine_FirePrediction(LXF_BUFFER, Source)
		Body(World)
	}
}

_LXF_PasswordFields() {
	Suppressed(World) {
		_LXF_AssertNothingHappened(World, "password field")
		AssertEqual(1, World.Logged("Prediction suppressed — password field detected."))
	}
	Sent(World) {
		Reported := World.Lines.Length ? World.Lines[World.Lines.Length] : ""
		AssertEqual(1, World.Posts.Length, "a public field, or no such preference, lets it through; last line: " . Reported)
	}
	On := Map("disable_password_fields", true), Off := Map("disable_password_fields", false)
	Secure := _LXA_Source(), Public := _LXA_Source()
	Secure["source_secure"] := true, Public["source_secure"] := false
	_LXF_FireFromField("", On, _LXA_Source(), Sent)
	_LXF_FireFromField("Password", On, _LXA_Source(), Suppressed)
	_LXF_FireFromField("Password", On, Public, Suppressed)
	_LXF_FireFromField("", On, Secure, Suppressed)
	_LXF_FireFromField("Password", Off, Secure, Sent)
}
Test("LLM fire: text typed in a password field never leaves, whether read then or now", _LXF_PasswordFields)

; A detector that cannot answer counts as a password field.
_LXF_BrokenDetector() {
	global SFD_FIELD_CACHE
	SavedCache := SFD_FIELD_CACHE
	try
		_LXA_WithFocusedField("", _Focused)
	finally
		SFD_FIELD_CACHE := SavedCache
	_Focused(Window, Field) {
		_LXA_Run(Map("disable_password_fields", true), _Body)
	}
	_Body(World) {
		global SFD_FIELD_CACHE
		SFD_FIELD_CACHE := 0
		Raised := _LXA_Outcome(SFD_IsSecureField)
		AssertFalse(Raised == "accepted", "precondition: the detector raises")
		_LXF_Fire()
		_LXF_AssertNothingHappened(World, "broken detector")
	}
}
Test("LLM fire: a password detector that fails keeps the text here", _LXF_BrokenDetector)

; Excluded by where it was typed, after the older request was superseded.
_LXF_ExcludedSource() {
	_LXA_Run(Map("disabled_apps", [_LXA_OwnProgram()]), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Fire()
		AssertEqual("", World.Order(), "an excluded application sends nothing")
		AssertEqual(41, _LLM_Engine["request_id"], "but its text supersedes the request in flight")
		AssertEqual("preparing", _LLM_Engine["performance_request"].Path)
	}
}
Test("LLM fire: an excluded application sends nothing and still supersedes", _LXF_ExcludedSource)





; ============================================
; ============================================
; ======= 3/ The identity of a request =======
; ============================================
; ============================================

_LXF_RequestIdentity() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Fire()
		Perf := _LLM_Engine["performance_request"]
		AssertEqual(41, Perf.Id)
		AssertTrue(Perf.FirstVisible == false && Perf.FinalLogged == false, "nothing was shown yet")
		AssertEqual("network_sequential", Perf.Path)
		Source := _LLM_Engine["request_accept_source"]
		AssertEqual(41, Source["request_id"])
		AssertEqual(A_ScriptHwnd . "/7", _LXA_Pair(Source))
		AssertEqual(_LXA_OwnProgram(), Source["app_name"])
		AssertEqual("", _LLM_Engine["request_prompt_override"], "an ordinary request names no prompt")
		AssertEqual(_LLM_Engine_RequestSemanticSignature("basic", LLM_FindProfile("basic")),
			_LLM_Engine["active_request_signature"], "its signature is that of its prompt and configuration alone")
		_LLM_Engine.Delete("request_id")
		_LXF_Fire(, Map("profile_id", "translate", "translation_target", "en"))
		Named := _LLM_Engine["request_prompt_override"]
		AssertEqual(1, _LLM_Engine["request_id"], "an engine that never fired starts at one")
		AssertEqual(1, Named["request_id"])
		AssertEqual("translate", Named["profile_id"])
		AssertEqual("en", Named["translation_target"])
		AssertTrue(Named["live"] == false)
		_LXF_Fire(, Map("profile_id", "advanced", "live", true, "num_predictions", 2))
		Named := _LLM_Engine["request_prompt_override"]
		AssertEqual(2, Named["request_id"])
		AssertTrue(Named["live"] == true)
		AssertFalse(Named.Has("translation_target"))
	}
}
Test("LLM fire: a request records who it is, where it came from and which prompt it names", _LXF_RequestIdentity)

; The transport asks again before it sends: the request must still be wanted.
_LXF_TransportAdmission() {
	_LXA_Run(Map("disabled_apps", []), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Fire()
		Current := World.Posts[1]["current"]
		AssertTrue(Current.Call())
		_LLM_Engine["disabled_apps"] := [_LXA_OwnProgram()]
		AssertFalse(Current.Call(), "its application was excluded meanwhile")
		_LLM_Engine["disabled_apps"] := []
		_LLM_Engine["request_id"] += 1
		AssertFalse(Current.Call(), "a newer request took over")
	}
}
Test("LLM fire: the backend call carries the admission of its own request", _LXF_TransportAdmission)





; ===================================
; ===================================
; ======= 4/ A loading server =======
; ===================================
; ===================================

; The wait follows the user's debounce, between half a second and two.
_LXF_WarmupPostpones() {
	for Index, Row in [[0, 500], [500, 500], [501, 501], [700, 700], [2000, 2000], [5000, 2000]]
		_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "debounce_ms", Row[1]), _LXF_AssertPostponed.Bind(Row[2]))
	; The backend an engine without the option runs on is Ollama too.
	_LXA_Run(Map("model", "qwen2.5:3b", "debounce_ms", 700), _Default)
	_Default(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("backend")
		_LXF_AssertPostponed(700, World)
	}
}
_LXF_AssertPostponed(DelayMs, World) {
	global _LLM_Engine, _LLM_Ollama_IsReady, _LLM_Deps_State, _LLM_Ollama_WarmupRetryModel
	_LLM_Ollama_IsReady := false, _LLM_Deps_State := "unknown", _LLM_Ollama_WarmupRetryModel := ""
	Override := Map("profile_id", "advanced", "num_predictions", 2)
	_LXF_Fire(, Override)
	AssertEqual("arm", World.Order(), "nothing is sent, the request is armed again")
	AssertEqual(DelayMs, World.Timer.Armed[1]["delay"])
	AssertTrue(_LLM_Engine["timer_active"] == true)
	AssertTrue(_LLM_Engine["pending_timer"] == World.Timer.Armed[1]["callback"], "a keystroke can still cancel it")
	AssertEqual("qwen2.5:3b", _LLM_Ollama_WarmupRetryModel, "the model is asked to load")
	; The server is there: the same request goes out, on the backend chosen since.
	_LLM_Engine["backend"] := "api"
	World.Timer.Armed[1]["callback"].Call()
	AssertEqual("arm chain_start loading post", World.Order())
	AssertEqual(LXF_BUFFER, World.Posts[1]["ctx"])
	AssertEqual("advanced", _LLM_Engine["request_prompt_override"]["profile_id"])
	AssertEqual(A_ScriptHwnd . "/7", _LXA_Pair(_LLM_Engine["request_accept_source"]))
}
Test("LLM fire: a server still loading postpones the request whole", _LXF_WarmupPostpones)

; An API request does not wait for Ollama.
_LXF_ApiIgnoresOllamaWarmup() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Ollama_IsReady, _LLM_Deps_State
		_LLM_Ollama_IsReady := false, _LLM_Deps_State := "unknown"
		_LXF_Fire()
		AssertEqual("chain_start loading post", World.Order())
	}
}
Test("LLM fire: an API request does not wait for a local server", _LXF_ApiIgnoresOllamaWarmup)

; The notice of a postponed request is not repeated at every keystroke.
_LXF_WarmupNoticeIsNotRepeated() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b"), _Body)
	_Body(World) {
		global _LLM_Ollama_IsReady, _LLM_Deps_State
		_LLM_Ollama_IsReady := false, _LLM_Deps_State := "unknown"
		Notice := "Ollama warmup in progress — prediction deferred (retry shortly)."
		; Another test may have had the notice just now: it comes back within five
		; seconds, and at once when none had it.
		Deadline := A_TickCount + 10000
		while (!World.Logged(Notice) && A_TickCount < Deadline) {
			World.Clear()
			_LXF_Fire()
		}
		AssertEqual(1, World.Logged(Notice), "a postponed request says why")
		World.Clear()
		_LXF_Fire()
		AssertEqual(0, World.Logged(Notice), "the notice was given less than five seconds ago")
		AssertEqual("arm", World.Order(), "the second request is postponed all the same")
	}
}
Test("LLM fire: the loading notice is not repeated for each postponed request", _LXF_WarmupNoticeIsNotRepeated)

; Eight seconds into the warmup, a request may be the first to reach the model.
_LXF_WarmupGrace() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "min_request_interval_ms", 0), _Body)
	_Body(World) {
		_LXF_WithOllama(true, _Fire)
		_Fire() {
			global _LLM_Ollama_IsReady, _LLM_Deps_State, _LLM_Ollama_WarmupStartedTick, _LLM_Ollama_Pending
			Notice := "Allowing prediction while model finishes loading (warmup grace)."
			_LXF_Fire()
			AssertEqual(0, World.Logged(Notice), "a ready model needs no grace")
			_LLM_Ollama_IsReady := false, _LLM_Deps_State := "ready"
			_LLM_Ollama_WarmupStartedTick := A_TickCount - 9000
			_LXF_Fire()
			AssertEqual(1, World.Logged(Notice), "the first request says why it is let through")
			AssertTrue(_LLM_Ollama_Pending is Map, "and reaches the server's queue")
			_LXF_Fire()
			AssertEqual(1, World.Logged(Notice), "once is enough")
		}
	}
}
Test("LLM fire: a request is let through late in the warmup, and says so once", _LXF_WarmupGrace)





; ======================================
; ======================================
; ======= 5/ What the model gets =======
; ======================================
; ======================================

; "Demain je vais au marché" is 24 characters; five words are 40 tokens.
_LXF_ApiRequest() {
	_LXA_Run(Map("ctx_chars", 14, "language", "de"), _Body)
	_Body(World) {
		global _LLM_Engine, _Stub_LlmLogCalls
		_LXF_Fire()
		Call := World.Posts[1]
		AssertEqual("remote-a", Call["entry"]["Id"])
		AssertEqual("vais au marché", Trim(Call["ctx"]), "the context is cut to the configured length")
		AssertEqual(LXF_BUFFER, Call["tail"], "the tail is the last five words typed, whatever the length sent")
		AssertContains(Call["system"], "AT LEAST 1 words and AT MOST 5 words")
		AssertEqual(40, Call["tokens"])
		AssertEqual("0.40", Format("{:.2f}", Call["temp"]))
		AssertEqual("", Call["kind"])
		AssertEqual(0, Call["timeout"])
		AssertEqual(1, World.Logged("path=network_sequential, backend=api"))
		Call["ok"].Call("acheter du pain")
		AssertEqual(1, World.Posts.Length, "one prediction is one call")
		AssertEqual("model-a", _Stub_LlmLogCalls[1].evt["model"])
		AssertEqual(1, World.Logged("LLM request: kind=remote provider=openai family=model-a outcome=ok"))
	}
}
Test("LLM fire: the API request carries the prompt, the capped context and the word budget", _LXF_ApiRequest)

; An entry may be a plain record; what it does not say stays empty.
_LXF_ApiEntryShapes() {
	for Index, Row in [
			[{ Id: "a", Model: "model-b", Provider: "mistral" }, "model-b", "provider=mistral family=model-b"],
			[{ Id: "a" }, "", "provider=other family=other"], [Map("Id", "a"), "", "provider=other family=other"]]
		_LXA_Run(Map("api_entries", [Row[1]], "api_entry_id", "a"), _LXF_AssertEntryShape.Bind(Row))
	_LXA_Run(Map("api_entries", []), _None)
	_None(World) {
		_LXF_Fire()
		AssertEqual("chain_start", World.Order(), "no entry, no spinner and no call")
		AssertEqual(1, World.Logged("API backend selected but no entry configured — prediction skipped."))
	}
}
_LXF_AssertEntryShape(Row, World) {
	global _Stub_LlmLogCalls
	_LXF_Fire()
	AssertTrue(World.Posts[1]["entry"] == Row[1], "the transport gets the entry itself")
	World.Posts[1]["ok"].Call("acheter du pain")
	AssertEqual(Row[2], _Stub_LlmLogCalls[1].evt["model"])
	AssertEqual(1, World.Logged(Row[3]), Row[3])
}
Test("LLM fire: an API entry names its model and provider when it has them", _LXF_ApiEntryShapes)

; Three answers, one after another: the next is asked when the last arrived.
_LXF_CandidateCounts() {
	for Index, Row in [
			[Map("n_predictions", 3), 0, 3],
			[Map("n_predictions", 3), Map("profile_id", "basic"), 3],
			[Map("n_predictions", 3), Map("profile_id", "basic", "num_predictions", 1), 1],
			[Map("n_predictions", 1), Map("profile_id", "basic", "num_predictions", 2), 2],
			[Map("n_predictions", 1), 0, 1],
			[Map("n_predictions", 3, "inline_autotype", false), 0, 3]]
		_LXA_Run(Row[1], _LXF_AssertCandidates.Bind(Index, Row[2], Row[3]))
}
_LXF_AssertCandidates(Index, Override, Expected, World) {
	_LXF_Fire(, Override)
	for Position, Answer in ["acheter du pain", "chercher des fleurs", "voir un ami"] {
		if (World.Posts.Length >= Position)
			World.Posts[Position]["ok"].Call(Answer)
	}
	AssertEqual(Expected, World.Posts.Length, "calls of case " . Index)
	AssertEqual(Expected, World.Last("final")["slots"].Length, "predictions of case " . Index)
}
Test("LLM fire: a binding's own count replaces the menu's for its request", _LXF_CandidateCounts)

; With "all at once" on, the rows wait for each other.
_LXF_AllAtOnceSetting() {
	for Setting, Expected in Map(true, "chain_start loading post post chain_timing final",
			false, "chain_start loading post show show post show chain_timing final")
		_LXA_Run(Map("n_predictions", 2, "show_all_at_once", Setting), _LXF_AssertAllAtOnce.Bind(Expected))
}
_LXF_AssertAllAtOnce(Expected, World) {
	_LXF_Fire()
	World.Posts[1]["ok"].Call("acheter du pain")
	World.Posts[2]["ok"].Call("voir un ami")
	AssertEqual(Expected, World.Order())
}
Test("LLM fire: the all-at-once setting decides whether each answer is shown", _LXF_AllAtOnceSetting)

; Typed straight into the document, only one prediction makes sense.
_LXF_InlineAsksForOne() {
	_LXA_Run(Map("n_predictions", 3, "inline_autotype", true), _Body)
	_Body(World) {
		_LXF_Fire()
		AssertEqual("chain_start post", World.Order(), "inline mode shows no spinner")
		World.Posts[1]["ok"].Call("acheter du pain")
		AssertEqual(1, World.Posts.Length)
	}
}
Test("LLM fire: inline mode asks for a single prediction", _LXF_InlineAsksForOne)

; Later candidates climb the ladder from the user's temperature: 0.4, 0.52, 0.64.
_LXF_CandidateTemperatures() {
	for Raise, Expected in Map(true, "0.40 0.52 0.64", false, "0.40 0.40 0.40")
		_LXA_Run(Map("n_predictions", 3, "auto_raise_temp", Raise), _LXF_AssertTemperatures.Bind(Expected))
}
_LXF_AssertTemperatures(Expected, World) {
	_LXF_Fire()
	World.Posts[1]["ok"].Call("acheter du pain")
	World.Posts[2]["ok"].Call("chercher des fleurs")
	Seen := ""
	for Call in World.Posts
		Seen .= (Seen == "" ? "" : " ") . Format("{:.2f}", Call["temp"])
	AssertEqual(Expected, Seen)
}
Test("LLM fire: candidates grow warmer only when the user allows it", _LXF_CandidateTemperatures)

; One call for every prediction: three times forty tokens, five more each.
_LXF_BatchRequest() {
	_LXA_Run(Map("profile_id", "batch_advanced", "n_predictions", 3), _Body)
	_Body(World) {
		global _LLM_Engine, _Stub_LlmLogCalls
		_LXF_Fire()
		Call := World.Posts[1]
		AssertEqual("chain_start loading post", World.Order())
		AssertEqual("network_batch", _LLM_Engine["performance_request"].Path)
		AssertEqual(135, Call["tokens"])
		AssertEqual("0.60", Format("{:.2f}", Call["temp"]), "0.4 raised by a tenth for each extra prediction")
		AssertContains(Call["system"], "Generate exactly 3 different continuations.")
		Head := "TAIL_CORRECTED: Demain je vais au marché`nNEXT_WORDS: "
		Call["ok"].Call(Head . "acheter du pain`n===`n" . Head . "chercher des fleurs du jardin de mamie",
			Map("prompt_tokens", 7, "completion_tokens", 3, "total_tokens", 10, "est_cost_usd", 0.5))
		AssertEqual(1, World.Posts.Length, "a batch is asked once")
		AssertEqual(" acheter du pain| chercher des fleurs du jardin", World.Last("final")["texts"],
			"each prediction keeps at most five words")
		Event := _Stub_LlmLogCalls[1].evt
		AssertEqual(7, Event["prompt_tokens"])
		AssertEqual("api", Event["backend"])
		AssertEqual("model-a", Event["model"])
		AssertEqual(Call["system"], Event["system_prompt"])
		AssertEqual(LXF_BUFFER, Event["context"])
		AssertEqual(1, World.Logged("Prediction summary [batch]: requested=3, candidates=2, duplicates=0, kept=2."))
		AssertEqual(1, World.Logged("LLM request: kind=remote provider=openai family=model-a outcome=ok"))
	}
}
Test("LLM fire: a batch prompt asks once for every prediction", _LXF_BatchRequest)

; The word floor of the configuration binds a batch answer too.
_LXF_BatchWordFloor() {
	_LXA_Run(Map("n_predictions", 2, "min_words", 3, "user_profiles", [Map("id", "pairs", "label", "Pairs",
		"system_single", "{context}", "batch", true)], "profile_id", "pairs"), _Body)
	_Body(World) {
		_LXF_Fire()
		World.Posts[1]["ok"].Call("acheter`n===`nacheter du pain")
		AssertEqual(" acheter du pain", World.Last("final")["texts"], "the one-word answer is refused")
	}
}
Test("LLM fire: a batch answer below the word floor is refused", _LXF_BatchWordFloor)

; A batch prompt asked for one prediction is an ordinary call, retried as such.
_LXF_BatchOfOne() {
	_LXA_Run(Map("profile_id", "batch_advanced"), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Fire()
		AssertEqual("network_sequential", _LLM_Engine["performance_request"].Path)
		AssertEqual(40, World.Posts[1]["tokens"])
		World.Posts[1]["fail"].Call("http 500")
		AssertEqual(2, World.Posts.Length, "a failed single call is retried, a batch would not be")
		AssertEqual(45, World.Posts[2]["tokens"], "with the policy's room")
	}
}
Test("LLM fire: a batch prompt asked for one prediction is a plain call", _LXF_BatchOfOne)

; A user prompt that does not say "batch" is asked once per prediction.
_LXF_PromptWithoutBatchFlag() {
	for Index, Profile in [Map("id", "mine", "label", "Mine", "system_single", "{context}"),
			Map("id", "mine", "label", "Mine", "system_single", "{context}", "batch", false)]
		_LXA_Run(Map("user_profiles", [Profile], "profile_id", "mine", "n_predictions", 2), _Body)
	_Body(World) {
		_LXF_Fire()
		AssertEqual(40, World.Posts[1]["tokens"])
		World.Posts[1]["ok"].Call("acheter du pain")
		AssertEqual(2, World.Posts.Length)
	}
}
Test("LLM fire: a prompt without a batch flag asks once per prediction", _LXF_PromptWithoutBatchFlag)

; Live mode answers from the first word; elsewhere the menu's floor holds.
_LXF_WordFloor() {
	_LXA_Run(Map("min_words", 3), _Menu)
	_Menu(World) {
		_LXF_Fire()
		World.Posts[1]["ok"].Call("vite")
		AssertEqual(2, World.Posts.Length, "one word is below the menu's three: it is asked again")
		AssertContains(World.Posts[1]["system"], "AT LEAST 3 words")
	}
	_LXA_Run(Map("min_words", 3), _Live)
	_Live(World) {
		_LXF_Fire(, Map("profile_id", "basic", "live", true))
		AssertContains(World.Posts[1]["system"], "AT LEAST 0 words")
		World.Posts[1]["ok"].Call("vite")
		AssertEqual(" vite", World.Last("final")["texts"])
	}
}
Test("LLM fire: live mode shows an answer from its first word", _LXF_WordFloor)

_LXF_ShortContexts() {
	for Index, Row in [["a", 0], ["  ", 0], ["ab", 1]]
		_LXA_Run(Map(), _LXF_AssertContextLength.Bind(Row[1], Row[2]))
}
_LXF_AssertContextLength(Buffer, Expected, World) {
	global _LLM_Engine
	_LXF_Fire(Buffer)
	AssertEqual(Expected, World.Posts.Length, "calls for '" . Buffer . "'")
	AssertEqual(1 - Expected, World.Logged("Context too short — prediction skipped."))
	AssertEqual(41, _LLM_Engine["request_id"])
}
Test("LLM fire: a context of one character is not worth a request", _LXF_ShortContexts)

; The sentence being typed is rewritten whole, even past the context limit.
_LXF_RewriteSpan() {
	Sentence := "jarrive jeudi vers quatorze heures avec toi"
	Buffer := "Bonjour. " . Sentence
	_LXA_Run(Map("ctx_chars", 10), _Longer)
	_Longer(World) {
		_LXF_Fire(Buffer, Map("profile_id", "rewrite"))
		Call := World.Posts[1]
		AssertEqual(Sentence, Call["ctx"], "the context is extended to hold the sentence")
		AssertEqual(Sentence, Call["tail"])
		AssertEqual(102, Call["tokens"], "two tokens for each of its 43 characters, and 16")
	}
	_LXA_Run(Map(), _Shorter)
	_Shorter(World) {
		_LXF_Fire(Buffer, Map("profile_id", "rewrite"))
		AssertEqual(Buffer, World.Posts[1]["ctx"], "a context that holds the sentence is left alone")
		AssertEqual(Sentence, World.Posts[1]["tail"])
		World.Posts[1]["ok"].Call("REWRITE: J’arrive jeudi vers 14 h avec toi.")
		AssertEqual("J’arrive jeudi vers 14 h avec toi.", World.Last("final")["texts"])
	}
}
Test("LLM fire: a rewrite is given its whole sentence and the budget to retype it", _LXF_RewriteSpan)

_LXF_DeletedPrompt() {
	Dropped := "Prompt prediction dropped: the prompt 'gone' no longer exists."
	for Index, Row in [[Map("profile_id", "gone"), true], [Map("profile_id", "gone", "live", true), false],
			[Map("profile_id", "gone", "live", true, "num_predictions", 2), false]]
		_LXA_Run(Map(), _LXF_AssertDeletedPrompt.Bind(Index, Row[1], Row[2], Dropped))
}
_LXF_AssertDeletedPrompt(Index, Override, StaysLive, Dropped, World) {
	global _LLM_Live
	_LLM_Live := Map("active", true, "profile_id", "basic", "num_predictions", 0)
	_LXF_Fire(, Override)
	AssertEqual(0, World.Posts.Length, "no other prompt answers for a deleted one")
	AssertEqual(1, World.Logged(Dropped))
	AssertTrue(LLM_Engine_LiveIsActive() == StaysLive, "live mode after case " . Index)
	AssertEqual(StaysLive ? 0 : 1, World.Logged("Live mode off (prompt deleted)."))
}
Test("LLM fire: a deleted prompt is never replaced, and ends the live mode that ran it", _LXF_DeletedPrompt)

; The user's own prompts are found in the engine's list, whoever names them.
_LXF_UserPrompts() {
	Mine := Map("id", "mine", "label", "Mine", "system_single", "My own words: {context}", "batch", false)
	_LXA_Run(Map("user_profiles", [Mine], "profile_id", "mine"), _Active)
	_Active(World) {
		_LXF_Fire()
		AssertContains(World.Posts[1]["system"], "My own words:")
	}
	_LXA_Run(Map("user_profiles", [Mine]), _Named)
	_Named(World) {
		_LXF_Fire(, Map("profile_id", "mine"))
		AssertContains(World.Posts[1]["system"], "My own words:")
	}
	_LXA_Run(Map(), _Translation)
	_Translation(World) {
		_LXF_Fire(, Map("profile_id", "translate", "translation_target", "en"))
		AssertEqual(LLM_Translate_PredictionProfile("en")["system_single"], World.Posts[1]["system"])
	}
}
Test("LLM fire: the user's prompts and translations answer with their own words", _LXF_UserPrompts)





; =================================
; =================================
; ======= 6/ Cached answers =======
; =================================
; =================================

; Leaves the engine with the answers of an earlier request on LastCtx.
_LXF_Remember(World, LastCtx, Results, Override := 0) {
	global _LLM_Engine
	_LXF_Fire(LastCtx, Override)
	_LLM_Engine["last_ctx"] := LastCtx
	_LLM_Engine["last_results"] := Results
	_LLM_Engine["last_semantic_signature"] := _LLM_Engine["active_request_signature"]
	World.Clear()
}

_LXF_SameContextIsReplayed() {
	_LXA_Run(Map("min_request_interval_ms", 0), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Remember(World, LXF_BUFFER, [" acheter du pain", " voir"])
		_LXF_Fire()
		AssertEqual("http_cancel chain_timing final", World.Order(), "the request in flight goes, the answer comes back")
		AssertEqual("", World.Last("http_cancel")["spare"], "nothing in flight is spared")
		Paint := World.Last("final")
		AssertEqual(" acheter du pain| voir", Paint["texts"])
		AssertEqual(1, Paint["active"])
		AssertEqual(42, Paint["meta"]["offer_id"])
		AssertEqual("exact_cache", _LLM_Engine["performance_request"].Path)
		_LLM_Engine["last_results"] := [" voir"]
		World.Clear()
		_LXF_Fire()
		AssertEqual("http_cancel chain_timing final", World.Order(), "a single answer is replayed as well")
	}
}
Test("LLM fire: the same text gets its last answer back without a request", _LXF_SameContextIsReplayed)

; Changes one term of a valid cache at a time: each sends a request.
_LXF_CacheMisses() {
	for LastCtx in [LXF_BUFFER, "Demain je vais"]
		for Broken in ["none", "other text", "other case", "no results", "empty results", "text results",
				"other settings", "forgotten text"]
			_LXA_Run(Map("min_request_interval_ms", 0), _LXF_AssertCacheMiss.Bind(LastCtx, Broken))
}
_LXF_AssertCacheMiss(LastCtx, Broken, World) {
	global _LLM_Engine
	_LXF_Remember(World, LastCtx, [" au marché acheter du pain"])
	switch Broken {
		case "other text": _LLM_Engine["last_ctx"] := StrReplace(LastCtx, "vais", "vois")
		case "other case": _LLM_Engine["last_ctx"] := StrReplace(LastCtx, "Demain", "demain")
		case "no results": _LLM_Engine.Delete("last_results")
		case "empty results": _LLM_Engine["last_results"] := []
		case "text results": _LLM_Engine["last_results"] := " au marché acheter du pain"
		case "other settings": _LLM_Engine["last_semantic_signature"] := "older"
		case "forgotten text":
			_LLM_Engine["last_ctx"] := ""
			_LLM_Engine["last_results"] := [LXF_BUFFER . " acheter du pain"]
	}
	_LXF_Fire()
	Hit := Broken == "none"
	AssertEqual(Hit ? "http_cancel chain_timing final" : "chain_start loading post", World.Order(),
		"'" . LastCtx . "' with " . Broken)
}
Test("LLM fire: a cached answer is replayed for its own text, settings and results only", _LXF_CacheMisses)

; What was typed since the answer is taken off the answers it agrees with.
_LXF_TypedPastTheAnswer() {
	_LXA_Run(Map("min_request_interval_ms", 0), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Remember(World, "Demain je vais", [" au marché", " Au marché couvert", " à la mer", " au", " au parc"])
		_LXF_Fire("Demain je vais au")
		AssertEqual("http_cancel chain_timing final", World.Order())
		AssertEqual("", World.Last("http_cancel")["spare"])
		Paint := World.Last("final")
		AssertEqual(" marché| parc", Paint["texts"], "answers that differ, or were typed whole, are dropped")
		AssertEqual(1, Paint["active"])
		AssertEqual(42, Paint["meta"]["offer_id"])
		AssertEqual("prefix_cache", _LLM_Engine["performance_request"].Path)
		_LXF_Remember(World, "Demain je vais", [" à la mer", " au"])
		_LXF_Fire("Demain je vais au")
		AssertEqual("chain_start post", World.Order(), "no answer agrees: the model is asked, what is shown stays")
	}
}
Test("LLM fire: typing along an answer keeps what is left of it", _LXF_TypedPastTheAnswer)

; A cached rewrite would be typed without the erasure it needs.
_LXF_RewriteIsNeverReplayed() {
	for LastCtx in ["ok pr jd 14h", "ok pr jd"]
		_LXA_Run(Map("min_request_interval_ms", 0), _LXF_AssertRewriteIsAsked.Bind(LastCtx))
}
_LXF_AssertRewriteIsAsked(LastCtx, World) {
	Override := Map("profile_id", "rewrite")
	_LXF_Remember(World, LastCtx, [" 14h précises"], Override)
	_LXF_Fire("ok pr jd 14h", Override)
	AssertEqual("chain_start loading post", World.Order())
}
Test("LLM fire: a rewrite is asked for each time", _LXF_RewriteIsNeverReplayed)





; =============================================
; =============================================
; ======= 7/ The floor between requests =======
; =============================================
; =============================================

_LXF_FloorPostpones() {
	for Index, Row in [[1, 1], [0, 1], [250, 250]]
		_LXA_Run(Map(), _LXF_AssertFloor.Bind(Row[1], Row[2]))
}
_LXF_AssertFloor(DelayMs, Expected, World) {
	global _LLM_Engine
	Plan := _LXF_Plan(Map("action", "defer", "delay_ms", DelayMs))
	_LLM_Engine["request_plan"] := Plan
	Override := Map("profile_id", "advanced", "live", true)
	_LXF_Fire(, Override)
	AssertEqual("arm", World.Order(), "nothing is shown or sent before the floor")
	AssertEqual(Expected, World.Timer.Armed[1]["delay"])
	AssertTrue(_LLM_Engine["timer_active"] == true)
	AssertTrue(_LLM_Engine["pending_timer"] == World.Timer.Armed[1]["callback"])
	AssertEqual(0, Plan.Sent.Length, "a postponed request is not counted as sent")
	AssertTrue(Plan.Asked[1] == false, "a live request is an automatic one")
	Plan.Decision := Map("action", "send")
	World.Timer.Armed[1]["callback"].Call()
	AssertEqual("arm chain_start loading post", World.Order())
	AssertEqual(1, Plan.Sent.Length, "the call that left starts the next interval")
	AssertTrue(Plan.Sent[1] > 0 && Plan.Sent[1] <= A_TickCount)
	AssertEqual(LXF_BUFFER, World.Posts[1]["ctx"])
	AssertEqual("advanced", _LLM_Engine["request_prompt_override"]["profile_id"])
	AssertEqual(A_ScriptHwnd . "/7", _LXA_Pair(_LLM_Engine["request_accept_source"]))
}
Test("LLM fire: a request below the floor is sent when the interval ends", _LXF_FloorPostpones)





; ======================================
; ======================================
; ======= 8/ The Ollama requests =======
; ======================================
; ======================================

_LXF_OllamaJob() {
	Mine := Map("id", "mine", "label", "Mine", "system_single", "Go on: {context}", "batch", false,
		"stop_sequences", ["END"])
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "streaming", false,
		"user_profiles", [Mine], "profile_id", "mine"), _Body)
	_Body(World) {
		_LXF_WithOllama(true, _Fire)
		_Fire() {
			global _LLM_Ollama_Pending
			_LXF_Fire()
			Job := _LLM_Ollama_Pending
			AssertTrue(Job is Map, "the request reached the transport and waits for the slot")
			AssertEqual("qwen2.5:3b", Job["model"])
			AssertContains(Job["system_prompt"], "Go on:")
			AssertEqual(LXF_BUFFER, Job["full_text"])
			AssertEqual(LXF_BUFFER, Job["tail_text"])
			AssertEqual("0.40", Format("{:.2f}", Job["temperature"]))
			AssertEqual(40, Job["max_tokens"])
			AssertTrue(Job["is_batch"] == false)
			AssertEqual("END", Job["stop_sequences"][1])
			AssertEqual("", Job["payload"])
			AssertTrue(Job["requester_current"].Call())
			AssertEqual("chain_start loading", World.Order(), "the API port is left alone")
			; An unusable answer: the retry carries the longer budget.
			Job["on_success"].Call("")
			AssertEqual(45, _LLM_Ollama_Pending["max_tokens"])
			_LLM_Ollama_Pending["on_success"].Call("acheter du pain")
			AssertEqual(" acheter du pain", World.Last("final")["texts"])
			AssertEqual(1, World.Logged("LLM request: kind=local provider=ollama family=qwen2.5 outcome=ok"))
		}
	}
}
Test("LLM fire: the Ollama request carries the model, the stops and the budget", _LXF_OllamaJob)

; What a prompt does not say about stops and batches is not made up.
_LXF_OllamaPromptOptions() {
	Base := Map("id", "mine", "label", "Mine", "system_single", "{context}")
	Text := Base.Clone(), Batch := Base.Clone(), Off := Base.Clone()
	Text["stop_sequences"] := "END", Batch["batch"] := true, Off["batch"] := false
	for Index, Row in [[Base, 1, false, 40], [Text, 1, false, 40], [Off, 1, false, 40], [Batch, 1, true, 40], [Batch, 2, true, 90]]
		_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "streaming", false, "user_profiles", [Row[1]],
			"profile_id", "mine", "n_predictions", Row[2]), _LXF_AssertPromptOptions.Bind(Index, Row[3], Row[4]))
}
_LXF_AssertPromptOptions(Index, IsBatch, Tokens, World) {
	_LXF_WithOllama(true, _Fire)
	_Fire() {
		global _LLM_Ollama_Pending
		_LXF_Fire()
		AssertEqual("", _LLM_Ollama_Pending["stop_sequences"], "stops of case " . Index)
		AssertTrue(_LLM_Ollama_Pending["is_batch"] == IsBatch, "batch of case " . Index)
		AssertEqual(Tokens, _LLM_Ollama_Pending["max_tokens"], "budget of case " . Index)
	}
}
Test("LLM fire: an Ollama prompt without stops or batch gets neither", _LXF_OllamaPromptOptions)

; Ollama decodes the candidates together, so all of them leave at once.
_LXF_OllamaCandidatesTogether() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "streaming", false, "n_predictions", 3), _Body)
	_Body(World) {
		_LXF_WithOllama(false, _Fire)
		_Fire() {
			global _LLM_Ollama_Async
			_LXF_Fire()
			AssertEqual(3, _LLM_Ollama_Async.Count)
			AssertEqual("chain_start loading", World.Order(), "one spinner for the three")
		}
	}
}
Test("LLM fire: three Ollama candidates leave together", _LXF_OllamaCandidatesTogether)

; A stream that cannot start falls back to a buffered call, then gives up.
_LXF_StreamThatCannotStart() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "streaming", true), _Body)
	_Body(World) {
		_LXF_WithOllama(false, _Fire)
		_Fire() {
			global LLM_OLLAMA_BASE_URL
			LLM_OLLAMA_BASE_URL := ""
			_LXF_Fire()
			AssertEqual(1, World.Logged("Streaming failed — retrying without streaming."))
			AssertEqual(1, World.Logged("Variant 2/2 failed (model qwen2.5:3b)"))
			AssertEqual("chain_start loading hide", World.Order(), "the spinner goes with the last attempt")
		}
	}
}
Test("LLM fire: a stream that cannot start is retried without streaming", _LXF_StreamThatCannotStart)

; A streamed rewrite would show the raw answer, without the erasure it needs.
_LXF_RewriteDoesNotStream() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "streaming", true), _Body)
	_Body(World) {
		_LXF_WithOllama(true, _Fire)
		_Fire() {
			global _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams
			_LXF_Fire("ok pr jd 14h", Map("profile_id", "rewrite"))
			AssertTrue(_LLM_Ollama_Pending is Map, "the rewrite is a buffered request")
			AssertEqual(0, _LLM_Ollama_ActiveStreams.Length)
		}
	}
}
Test("LLM fire: a rewrite is not streamed", _LXF_RewriteDoesNotStream)

; The streams of the superseded text are cancelled before the new call.
_LXF_OlderStreamsAreCancelled() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine, _LLM_Ollama_ActiveStreams
		_LXF_Fire()
		AssertEqual(0, World.Logged("prior Ollama stream(s)"), "with no stream there is nothing to say")
		Stream := { Cancelled: false }
		_LLM_Ollama_ActiveStreams := [Stream]
		_LLM_Engine["min_request_interval_ms"] := 0
		_LXF_Fire()
		AssertTrue(Stream.Cancelled)
		AssertEqual(0, _LLM_Ollama_ActiveStreams.Length)
		AssertEqual(1, World.Logged("Cancelling 1 prior Ollama stream(s) — context changed."))
	}
}
Test("LLM fire: a new text cancels the streams of the older one", _LXF_OlderStreamsAreCancelled)
