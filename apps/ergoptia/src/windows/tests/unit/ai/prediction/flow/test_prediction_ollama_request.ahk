; tests/unit/ai/prediction/flow/test_prediction_ollama_request.ahk

; ==============================================================================
; MODULE: Predictions Sent to a Local Ollama Server (Windows)
; DESCRIPTION:
; A server that still loads its model postpones the request; a ready one gets a
; job with its model, stops and budget, three candidates at once, or a stream.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk and
;    test_prediction_fire_flow.ahk.
; 2. The job is read where the transport parks it behind a busy slot, so no
;    process is launched.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ A loading server =======
; ===================================
; ===================================

; The wait follows the user's debounce, between half a second and two.
_LXI_WarmupPostpones() {
	for Index, Row in [[0, 500], [500, 500], [501, 501], [700, 700], [2000, 2000], [5000, 2000]]
		_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "debounce_ms", Row[1]), _LXI_AssertPostponed.Bind(Row[2]))
	; The backend an engine without the option runs on is Ollama too.
	_LXA_Run(Map("model", "qwen2.5:3b", "debounce_ms", 700), _Default)
	_Default(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("backend")
		_LXI_AssertPostponed(700, World)
	}
}
_LXI_AssertPostponed(DelayMs, World) {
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
Test("LLM fire: a server still loading postpones the request whole", _LXI_WarmupPostpones)

; An API request does not wait for Ollama.
_LXI_ApiIgnoresOllamaWarmup() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Ollama_IsReady, _LLM_Deps_State
		_LLM_Ollama_IsReady := false, _LLM_Deps_State := "unknown"
		_LXF_Fire()
		AssertEqual("chain_start loading post", World.Order())
	}
}
Test("LLM fire: an API request does not wait for a local server", _LXI_ApiIgnoresOllamaWarmup)

; The notice is given at most once in five seconds: this case waits them out,
; because the source reads the clock of the computer itself.
_LXI_WarmupNoticePace() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b"), _Body)
	_Body(World) {
		global _LLM_Ollama_IsReady, _LLM_Deps_State
		_LLM_Ollama_IsReady := false, _LLM_Deps_State := "unknown"
		_LXF_Fire()
		Asked := A_TickCount
		AssertEqual(0, _Notices(World), "right after another request")
		while A_TickCount - Asked <= 5100
			Sleep(100) ; host-bound: the source reads A_TickCount
		AssertEqual(1, _Notices(World), "once the five seconds are over")
		AssertEqual(0, _Notices(World), "and not twice")
	}
	_Notices(World) {
		World.Clear()
		_LXF_Fire()
		return World.Logged("Ollama warmup in progress — prediction deferred (retry shortly).")
	}
}
Test("LLM fire: a postponed request says why again after five seconds", _LXI_WarmupNoticePace)

; The notice of a postponed request is not repeated at every keystroke.
_LXI_WarmupNoticeIsNotRepeated() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b"), _Body)
	_Body(World) {
		global _LLM_Ollama_IsReady, _LLM_Deps_State
		_LLM_Ollama_IsReady := false, _LLM_Deps_State := "unknown"
		Notice := "Ollama warmup in progress — prediction deferred (retry shortly)."
		; Another test may have had the notice just now: it comes back within five
		; seconds, and at once when none had it.
		Started := A_TickCount
		while (!World.Logged(Notice) && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS) {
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
Test("LLM fire: the loading notice is not repeated for each postponed request", _LXI_WarmupNoticeIsNotRepeated)

; The timing line names the way the predictions were asked for.
_LXI_DispatchPath() {
	for Row in [["batch_advanced", 2, "network_batch"], ["batch_advanced", 1, "network_sequential"], ["advanced", 2, "network_sequential"]]
		_LXA_Run(Map(), _Body.Bind(Row))
	_Body(Row, World) {
		_LXF_Fire(, Map("profile_id", Row[1], "num_predictions", Row[2]))
		AssertEqual(1, World.Logged("dispatch: path=" . Row[3] . ","), Row[1] . " for " . Row[2])
	}
}
Test("LLM fire: only several predictions of a batch prompt leave as one batch", _LXI_DispatchPath)

; Eight seconds into the warmup, a request may be the first to reach the model.
; The notice is given once per start of the application, hence once for this process.
_LXI_WarmupGrace() {
	static Told := false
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
			Expected := Told ? 0 : 1
			Told := true
			AssertEqual(Expected, World.Logged(Notice), "only the first request says why it is let through")
			AssertTrue(_LLM_Ollama_Pending is Map, "and reaches the server's queue")
			_LXF_Fire()
			AssertEqual(Expected, World.Logged(Notice), "once is enough")
		}
	}
}
Test("LLM fire: a request is let through late in the warmup, and says so once", _LXI_WarmupGrace)





; ======================================
; ======================================
; ======= 2/ The Ollama requests =======
; ======================================
; ======================================

_LXI_OllamaJob() {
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
Test("LLM fire: the Ollama request carries the model, the stops and the budget", _LXI_OllamaJob)

; What a prompt does not say about stops and batches is not made up.
_LXI_OllamaPromptOptions() {
	Base := Map("id", "mine", "label", "Mine", "system_single", "{context}")
	Text := Base.Clone(), Batch := Base.Clone(), Off := Base.Clone()
	Text["stop_sequences"] := "END", Batch["batch"] := true, Off["batch"] := false
	for Index, Row in [[Base, 1, false, 40], [Text, 1, false, 40], [Off, 1, false, 40], [Batch, 1, true, 40], [Batch, 2, true, 90]]
		_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b", "streaming", false, "user_profiles", [Row[1]],
			"profile_id", "mine", "n_predictions", Row[2]), _LXI_AssertPromptOptions.Bind(Index, Row[3], Row[4]))
}
_LXI_AssertPromptOptions(Index, IsBatch, Tokens, World) {
	_LXF_WithOllama(true, _Fire)
	_Fire() {
		global _LLM_Ollama_Pending
		_LXF_Fire()
		AssertEqual("", _LLM_Ollama_Pending["stop_sequences"], "stops of case " . Index)
		AssertTrue(_LLM_Ollama_Pending["is_batch"] == IsBatch, "batch of case " . Index)
		AssertEqual(Tokens, _LLM_Ollama_Pending["max_tokens"], "budget of case " . Index)
	}
}
Test("LLM fire: an Ollama prompt without stops or batch gets neither", _LXI_OllamaPromptOptions)

; Ollama decodes the candidates together, so all of them leave at once.
_LXI_OllamaCandidatesTogether() {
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
Test("LLM fire: three Ollama candidates leave together", _LXI_OllamaCandidatesTogether)

; A stream that cannot start falls back to a buffered call, then gives up.
_LXI_StreamThatCannotStart() {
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
Test("LLM fire: a stream that cannot start is retried without streaming", _LXI_StreamThatCannotStart)

; A streamed rewrite would show the raw answer, without the erasure it needs.
_LXI_RewriteDoesNotStream() {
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
Test("LLM fire: a rewrite is not streamed", _LXI_RewriteDoesNotStream)

; The streams of the superseded text are cancelled before the new call.
_LXI_OlderStreamsAreCancelled() {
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
Test("LLM fire: a new text cancels the streams of the older one", _LXI_OlderStreamsAreCancelled)
