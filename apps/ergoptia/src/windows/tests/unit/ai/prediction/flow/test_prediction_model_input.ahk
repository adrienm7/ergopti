; tests/unit/ai/prediction/flow/test_prediction_model_input.ahk

; ==============================================================================
; MODULE: What a Model Is Asked (Windows)
; DESCRIPTION:
; The backend call of a fired request on the HTTP port: the prompt, the context
; and its tail, the word and token budgets, the temperature of each candidate,
; and how many calls a batch, inline or rewrite prompt makes.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk and
;    test_prediction_fire_flow.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ What the model gets =======
; ======================================
; ======================================

; "Demain je vais au marché" is 24 characters; five words are 40 tokens.
_LXM_ApiRequest() {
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
Test("LLM fire: the API request carries the prompt, the capped context and the word budget", _LXM_ApiRequest)

; An entry may be a plain record; what it does not say stays empty.
_LXM_ApiEntryShapes() {
	for Index, Row in [
			[{ Id: "a", Model: "model-b", Provider: "mistral" }, "model-b", "provider=mistral family=model-b"],
			[{ Id: "a" }, "", "provider=other family=other"], [Map("Id", "a"), "", "provider=other family=other"]]
		_LXA_Run(Map("api_entries", [Row[1]], "api_entry_id", "a"), _LXM_AssertEntryShape.Bind(Row))
	_LXA_Run(Map("api_entries", []), _None)
	_None(World) {
		_LXF_Fire()
		AssertEqual("chain_start", World.Order(), "no entry, no spinner and no call")
		AssertEqual(1, World.Logged("API backend selected but no entry configured — prediction skipped."))
	}
}
_LXM_AssertEntryShape(Row, World) {
	global _Stub_LlmLogCalls
	_LXF_Fire()
	AssertTrue(World.Posts[1]["entry"] == Row[1], "the transport gets the entry itself")
	World.Posts[1]["ok"].Call("acheter du pain")
	AssertEqual(Row[2], _Stub_LlmLogCalls[1].evt["model"])
	AssertEqual(1, World.Logged(Row[3]), Row[3])
}
Test("LLM fire: an API entry names its model and provider when it has them", _LXM_ApiEntryShapes)

; Three answers, one after another: the next is asked when the last arrived.
_LXM_CandidateCounts() {
	for Index, Row in [
			[Map("n_predictions", 3), 0, 3],
			[Map("n_predictions", 3), Map("profile_id", "basic"), 3],
			[Map("n_predictions", 3), Map("profile_id", "basic", "num_predictions", 1), 1],
			[Map("n_predictions", 1), Map("profile_id", "basic", "num_predictions", 2), 2],
			[Map("n_predictions", 1), 0, 1],
			[Map("n_predictions", 3, "inline_autotype", false), 0, 3]]
		_LXA_Run(Row[1], _LXM_AssertCandidates.Bind(Index, Row[2], Row[3]))
}
_LXM_AssertCandidates(Index, Override, Expected, World) {
	_LXF_Fire(, Override)
	for Position, Answer in ["acheter du pain", "chercher des fleurs", "voir un ami"] {
		if (World.Posts.Length >= Position)
			World.Posts[Position]["ok"].Call(Answer)
	}
	AssertEqual(Expected, World.Posts.Length, "calls of case " . Index)
	AssertEqual(Expected, World.Last("final")["slots"].Length, "predictions of case " . Index)
}
Test("LLM fire: a binding's own count replaces the menu's for its request", _LXM_CandidateCounts)

; With "all at once" on, the rows wait for each other.
_LXM_AllAtOnceSetting() {
	for Setting, Expected in Map(true, "chain_start loading post post chain_timing final",
			false, "chain_start loading post show show post show chain_timing final")
		_LXA_Run(Map("n_predictions", 2, "show_all_at_once", Setting), _LXM_AssertAllAtOnce.Bind(Expected))
}
_LXM_AssertAllAtOnce(Expected, World) {
	_LXF_Fire()
	World.Posts[1]["ok"].Call("acheter du pain")
	World.Posts[2]["ok"].Call("voir un ami")
	AssertEqual(Expected, World.Order())
}
Test("LLM fire: the all-at-once setting decides whether each answer is shown", _LXM_AllAtOnceSetting)

; Typed straight into the document, only one prediction makes sense.
_LXM_InlineAsksForOne() {
	_LXA_Run(Map("n_predictions", 3, "inline_autotype", true), _Body)
	_Body(World) {
		_LXF_Fire()
		AssertEqual("chain_start post", World.Order(), "inline mode shows no spinner")
		World.Posts[1]["ok"].Call("acheter du pain")
		AssertEqual(1, World.Posts.Length)
	}
}
Test("LLM fire: inline mode asks for a single prediction", _LXM_InlineAsksForOne)

; Later candidates climb the ladder from the user's temperature: 0.4, 0.52, 0.64.
_LXM_CandidateTemperatures() {
	for Raise, Expected in Map(true, "0.40 0.52 0.64", false, "0.40 0.40 0.40")
		_LXA_Run(Map("n_predictions", 3, "auto_raise_temp", Raise), _LXM_AssertTemperatures.Bind(Expected))
}
_LXM_AssertTemperatures(Expected, World) {
	_LXF_Fire()
	World.Posts[1]["ok"].Call("acheter du pain")
	World.Posts[2]["ok"].Call("chercher des fleurs")
	Seen := ""
	for Call in World.Posts
		Seen .= (Seen == "" ? "" : " ") . Format("{:.2f}", Call["temp"])
	AssertEqual(Expected, Seen)
}
Test("LLM fire: candidates grow warmer only when the user allows it", _LXM_CandidateTemperatures)

; One call for every prediction: three times forty tokens, five more each.
_LXM_BatchRequest() {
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
Test("LLM fire: a batch prompt asks once for every prediction", _LXM_BatchRequest)

; The word floor of the configuration binds a batch answer too.
_LXM_BatchWordFloor() {
	_LXA_Run(Map("n_predictions", 2, "min_words", 3, "user_profiles", [Map("id", "pairs", "label", "Pairs",
		"system_single", "{context}", "batch", true)], "profile_id", "pairs"), _Body)
	_Body(World) {
		_LXF_Fire()
		World.Posts[1]["ok"].Call("acheter`n===`nacheter du pain")
		AssertEqual(" acheter du pain", World.Last("final")["texts"], "the one-word answer is refused")
	}
}
Test("LLM fire: a batch answer below the word floor is refused", _LXM_BatchWordFloor)

; A batch prompt asked for one prediction is an ordinary call, retried as such.
_LXM_BatchOfOne() {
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
Test("LLM fire: a batch prompt asked for one prediction is a plain call", _LXM_BatchOfOne)

; A user prompt that does not say "batch" is asked once per prediction.
_LXM_PromptWithoutBatchFlag() {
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
Test("LLM fire: a prompt without a batch flag asks once per prediction", _LXM_PromptWithoutBatchFlag)

; Live mode answers from the first word; elsewhere the menu's floor holds.
_LXM_WordFloor() {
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
Test("LLM fire: live mode shows an answer from its first word", _LXM_WordFloor)

_LXM_ShortContexts() {
	for Index, Row in [["a", 0], ["  ", 0], ["ab", 1]]
		_LXA_Run(Map(), _LXM_AssertContextLength.Bind(Row[1], Row[2]))
}
_LXM_AssertContextLength(Buffer, Expected, World) {
	global _LLM_Engine
	_LXF_Fire(Buffer)
	AssertEqual(Expected, World.Posts.Length, "calls for '" . Buffer . "'")
	AssertEqual(1 - Expected, World.Logged("Context too short — prediction skipped."))
	AssertEqual(41, _LLM_Engine["request_id"])
}
Test("LLM fire: a context of one character is not worth a request", _LXM_ShortContexts)

; The sentence being typed is rewritten whole, even past the context limit.
_LXM_RewriteSpan() {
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
Test("LLM fire: a rewrite is given its whole sentence and the budget to retype it", _LXM_RewriteSpan)

_LXM_DeletedPrompt() {
	Dropped := "Prompt prediction dropped: the prompt 'gone' no longer exists."
	for Index, Row in [[Map("profile_id", "gone"), true], [Map("profile_id", "gone", "live", true), false],
			[Map("profile_id", "gone", "live", true, "num_predictions", 2), false]]
		_LXA_Run(Map(), _LXM_AssertDeletedPrompt.Bind(Index, Row[1], Row[2], Dropped))
}
_LXM_AssertDeletedPrompt(Index, Override, StaysLive, Dropped, World) {
	global _LLM_Live
	_LLM_Live := Map("active", true, "profile_id", "basic", "num_predictions", 0)
	_LXF_Fire(, Override)
	AssertEqual(0, World.Posts.Length, "no other prompt answers for a deleted one")
	AssertEqual(1, World.Logged(Dropped))
	AssertTrue(LLM_Engine_LiveIsActive() == StaysLive, "live mode after case " . Index)
	AssertEqual(StaysLive ? 0 : 1, World.Logged("Live mode off (prompt deleted)."))
}
Test("LLM fire: a deleted prompt is never replaced, and ends the live mode that ran it", _LXM_DeletedPrompt)

; The user's own prompts are found in the engine's list, whoever names them.
_LXM_UserPrompts() {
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
Test("LLM fire: the user's prompts and translations answer with their own words", _LXM_UserPrompts)
