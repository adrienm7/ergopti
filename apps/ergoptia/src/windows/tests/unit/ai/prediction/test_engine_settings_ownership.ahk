; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_engine_settings_ownership.ahk

; ==============================================================================
; MODULE: Prediction Engine Settings Ownership (Windows)
; DESCRIPTION:
; Which setting of ai/engine/prediction/engine.ahk comes from where, and what a
; change of it retires: the state the engine starts in, each shared default and
; the key it lands on, each option LLM_Engine_Init publishes, and the signature
; that ties a cached prediction to the settings it was made with.
;
; FEATURES & RATIONALE:
; 1. The state the engine starts in is read when this file loads, before any
;    test ran: a test that changes the live engine cannot answer for it. The
;    suite loads the engine without defaults.json, so that state is its own.
; 2. The signature is compared with literal text: two settings that share one
;    replay a prediction made for the other.
;
; ROOT CAUSE ENCODED:
; A setting published under another key, or left out of the signature, shows in
; the menu and changes nothing, or shows the answer of the previous prompt.
; ==============================================================================

#Requires AutoHotkey v2.0

global _LEST_EngineAtLoad := _LLM_Engine.Clone()





; =====================================
; =====================================
; ======= 1/ The Starting State =======
; =====================================
; =====================================

; Shared default, the engine key it lands on. The list display is the one value
; that changes on the way (progressive there, all at once here).
_LEST_SharedKeys() {
	return [
		["llm_active_profile", "profile_id"], ["llm_model", "model"], ["llm_num_predictions", "n_predictions"],
		["llm_min_words", "min_words"], ["llm_max_words", "max_words"], ["llm_debounce_ms", "debounce_ms"],
		["llm_min_request_interval_ms", "min_request_interval_ms"], ["llm_context_length", "ctx_chars"],
		["llm_pred_indent", "pred_indent"], ["llm_temperature", "temperature"],
		["llm_show_info_bar", "show_info_bar"], ["llm_streaming", "streaming"],
		["llm_instant_on_word_end", "instant_on_word_end"], ["llm_after_hotstring", "after_hotstring"],
		["llm_reset_on_nav", "reset_on_nav"], ["llm_auto_raise_temp", "auto_raise_temp"],
		["llm_disable_url_bars", "disable_url_bars"], ["llm_disable_password_fields", "disable_password_fields"],
		["llm_nav_modifiers", "nav_modifiers"], ["llm_val_modifiers", "val_modifiers"],
	]
}

_LEST_StartingState() {
	global _LEST_EngineAtLoad
	State := _LEST_EngineAtLoad
	Values := [
		["enabled", false], ["model", ""], ["profile_id", "basic"], ["n_predictions", 3], ["min_words", 3],
		["max_words", 15], ["debounce_ms", 500], ["min_request_interval_ms", 300], ["ctx_chars", 500],
		["language", ""], ["temperature", "0.10"], ["instant_on_word_end", true], ["after_hotstring", true],
		["reset_on_nav", true], ["disable_url_bars", false], ["disable_password_fields", true],
		["show_info_bar", true], ["streaming", true], ["show_all_at_once", true], ["pred_indent", 0],
		["auto_raise_temp", true], ["nav_modifiers", ""], ["val_modifiers", ""], ["timer_active", false],
		["request_accept_source", ""], ["last_ctx", ""], ["last_result", ""], ["active_request_signature", ""],
		["last_semantic_signature", ""], ["request_id", 0], ["backend", "ollama"], ["api_entry_id", ""],
	]
	for Row in Values {
		AssertTrue(State.Has(Row[1]), Row[1] . ": exists from the start")
		AssertEqual(Row[2], State[Row[1]], Row[1] . ": starting value")
	}
	Lists := ["user_profiles", "disabled_apps", "last_results", "api_entries"]
	for Key in Lists
		AssertTrue(State[Key] is Array && State[Key].Length == 0, Key . ": starts as an empty list")
	AssertTrue(State["app_profile_overrides"] is Map && State["app_profile_overrides"].Count == 0,
		"no application has a prompt of its own")
	AssertTrue(_LLM_Engine_SignaturesEqual(_LLM_Engine_BuildSemanticConfigSignature(State),
		State["semantic_config_signature"]), "the settings are signed from the start")
	; The two counted by name are the overrides by application and the signature
	AssertEqual(Values.Length + Lists.Length + 2, State.Count, "and the engine holds nothing else")
}
Test("LLM engine settings: the engine starts idle on its own settings", _LEST_StartingState)

; Runs Body on a copy of the engine, with no shared default loaded.
_LEST_Run(Body) {
	global _LLM_Engine, LLM_Defaults, _I18nLocale, _LLM_Live
	Saved := { Engine: _LLM_Engine, Locale: _I18nLocale, Live: _LLM_Live }
	HadDefaults := IsSet(LLM_Defaults)
	if HadDefaults
		SavedDefaults := LLM_Defaults
	try {
		_LLM_Engine := Saved.Engine.Clone()
		if _LLM_Engine.Has("request_plan")
			_LLM_Engine.Delete("request_plan")
		LLM_Defaults := Map()
		Body()
	} finally {
		_LLM_Live := Saved.Live
		_I18nLocale := Saved.Locale
		LLM_Defaults := HadDefaults ? SavedDefaults : unset
		_LLM_Engine := Saved.Engine
	}
}

; Runs Body with each [function, replacement] of Boundaries in place.
_LEST_With(Boundaries, Body) {
	for Boundary in Boundaries
		AssertFalse(Boundary[1].HasOwnProp("Call"), "boundary " . A_Index . " must be the real one before the fixture")
	try {
		for Boundary in Boundaries
			Boundary[1].DefineProp("Call", { Call: Boundary[2] })
		Body()
	} finally {
		for Boundary in Boundaries
			if Boundary[1].HasOwnProp("Call")
				Boundary[1].DeleteProp("Call")
	}
}

_LEST_SharedDefaults() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine, LLM_Defaults
		LLM_Defaults := Map("llm_streaming_multi", true)
		for Row in _LEST_SharedKeys() {
			LLM_Defaults[Row[1]] := "shared " . A_Index
			_LLM_Engine[Row[2]] := "engine"
		}
		_LLM_Engine["show_all_at_once"] := "engine"
		LLM_Engine_ApplySharedDefaults()
		for Row in _LEST_SharedKeys()
			AssertEqual("shared " . A_Index, _LLM_Engine[Row[2]], Row[1] . " lands on " . Row[2])
		AssertEqual(false, _LLM_Engine["show_all_at_once"], "a progressive display does not wait for every answer")
		LLM_Defaults := Map("llm_streaming_multi", false)
		LLM_Engine_ApplySharedDefaults()
		AssertEqual(true, _LLM_Engine["show_all_at_once"], "one that is not does")
		AssertEqual("shared 1", _LLM_Engine["profile_id"], "a default the file lacks changes nothing")
	}
}
Test("LLM engine settings: each shared default lands on its own setting", _LEST_SharedDefaults)





; ================================================
; ================================================
; ======= 2/ What The Backends Can Deliver =======
; ================================================
; ================================================

_LEST_Streaming() {
	for Row in [["ollama", true, true], ["ollama", false, false], ["api", true, false], ["api", false, false],
			["ollama", 2, true]]
		AssertEqual(Row[3], LLM_EffectiveStreaming(Row[1], Row[2]), Row[1] . " asked <" . Row[2] . ">")
	AssertEqual(true, LLM_BackendCapabilities("ollama")["streaming"], "Ollama streams")
	AssertEqual(false, LLM_BackendCapabilities("api")["streaming"], "a remote provider does not")
	AssertEqual(1, LLM_BackendCapabilities("api").Count, "and nothing else is declared")
}
Test("LLM engine settings: only Ollama streams, and only when asked", _LEST_Streaming)

_LEST_Plan() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine
		Plan := _LLM_Engine_Plan()
		AssertTrue(Plan is LLMRequestPlan, "an engine has a plan as soon as it needs one")
		AssertTrue(_LLM_Engine_Plan() == Plan, "and keeps it")
		_LLM_Engine["min_request_interval_ms"] := 300
		Plan.OnSent(1000)
		AssertEqual(200, Plan.OnDispatch(Map(), 1100)[1]["delay_ms"], "its floor is the user's setting")
		_LLM_Engine["min_request_interval_ms"] := 50
		AssertEqual("send", Plan.OnDispatch(Map(), 1100)[1]["action"], "read at each request")
	}
}
Test("LLM engine settings: the rate floor follows the setting", _LEST_Plan)

; Each option belongs to one class: what the model sees, how the answer looks,
; or when it is asked.
_LEST_Classes() {
	global LLM_ENGINE_SEMANTIC_CONFIG_KEYS, LLM_ENGINE_DISPLAY_ONLY_CONFIG_KEYS, LLM_ENGINE_RUNTIME_POLICY_CONFIG_KEYS
	for Row in [
		[LLM_ENGINE_SEMANTIC_CONFIG_KEYS, _LEST_SemanticKeys(), "semantic"],
		[LLM_ENGINE_DISPLAY_ONLY_CONFIG_KEYS,
			["show_info_bar", "show_all_at_once", "pred_indent", "nav_modifiers", "val_modifiers"], "display"],
		[LLM_ENGINE_RUNTIME_POLICY_CONFIG_KEYS, ["debounce_ms", "min_request_interval_ms", "instant_on_word_end",
			"after_hotstring", "while_hotstring_tooltip", "reset_on_nav", "disable_url_bars",
			"disable_password_fields", "disabled_apps", "streaming"], "policy"],
	] {
		AssertEqual(Row[2].Length, Row[1].Length, Row[3] . ": number of options")
		for Index, Key in Row[2]
			AssertEqual(Key, Row[1][Index], Row[3] . ": option " . Index)
	}
}
Test("LLM engine settings: each option has one class", _LEST_Classes)

_LEST_SemanticKeys() {
	return ["backend", "ollama_port", "model", "profile_id", "user_profiles", "n_predictions", "min_words", "max_words",
		"ctx_chars", "language", "temperature", "auto_raise_temp", "inline_autotype", "api_entries", "api_entry_id",
		"app_profile_overrides"]
}





; ================================
; ================================
; ======= 3/ The Signature =======
; ================================
; ================================

_LEST_Encoding() {
	Sparse := ["a", , "b"]
	Insensitive := Map()
	Insensitive.CaseSense := "Off"
	for Row in [
		["", "S0:"], ["abc", "S3:abc"], ["a:b", "S3:a:b"], [5, "I5;"], [-5, "I-5;"], ["5", "S1:5"],
		[0.5, "F0.5;"], [0.1, "F0.10000000000000001;"], [1.0, "F1;"],
		[[], "A0:"], [[1], "A1:P3:I1;"], [["a", 2], "A2:P4:S1:aP3:I2;"], [Sparse, "A3:P4:S1:aHP4:S1:b"],
		[[[1]], "A1:P9:A1:P3:I1;"],
		[Map(), "M2:On0:"], [Insensitive, "M3:Off0:"],
		[Map("a", 1), "M2:On1:4:S1:a3:I1;"], [Map(1, "a"), "M2:On1:3:I1;4:S1:a"],
		[Map(9, "x", 10, "y"), "M2:On2:4:I10;4:S1:y3:I9;4:S1:x"],
		[{}, "O6:Object0:"], [{ b: 2, a: 1 }, "O6:Object2:4:S1:a3:I1;4:S1:b3:I2;"],
		[{ a: 9, B: 10, c: 8 }, "O6:Object3:4:S1:B4:I10;4:S1:a3:I9;4:S1:c3:I8;"],
	]
		AssertEqual(Row[2], _LLM_Engine_EncodeSemanticValue(Row[1]), "case " . A_Index)
	AssertEqual("4:text", _LLM_Engine_FrameSignaturePart("text"), "a part is framed by its length")
}
Test("LLM engine settings: a value is signed with its type, order and length", _LEST_Encoding)

_LEST_Sorting() {
	for Row in [["", ""], ["a", "a"], ["b a", "a b"], ["c b a", "a b c"], ["b c a", "a b c"], ["a c b d", "a b c d"],
			["a B", "B a"], ["d c b a e", "a b c d e"]] {
		Entries := []
		for Key in StrSplit(Row[1], " ")
			Entries.Push(Map("sort_key", Key, "key", Key, "value", Key))
		_LLM_Engine_SortSignatureEntries(Entries)
		Sorted := ""
		for Entry in Entries
			Sorted .= (A_Index == 1 ? "" : " ") . Entry["key"]
		AssertEqual(Row[2], Sorted, "<" . Row[1] . ">")
	}
	Twins := [Map("sort_key", "a", "value", 1), Map("sort_key", "a", "value", 2)]
	_LLM_Engine_SortSignatureEntries(Twins)
	AssertEqual(1, Twins[1]["value"], "equal keys keep their order")
}
Test("LLM engine settings: the signed entries are sorted by key, case included", _LEST_Sorting)

_LEST_SignatureComparison() {
	for Row in [["a", "a", true], ["a", "A", false], ["a", "ab", false], ["", "", true], [1, 1, false],
			["1", 1, false], [1, "1", false]]
		AssertEqual(Row[3], _LLM_Engine_SignaturesEqual(Row[1], Row[2]) ? true : false, "case " . A_Index)
}
Test("LLM engine settings: two signatures match as text, case included", _LEST_SignatureComparison)

_LEST_ConfigSignature() {
	Base := Map()
	for Key in _LEST_SemanticKeys()
		Base[Key] := "same"
	Reference := _LLM_Engine_BuildSemanticConfigSignature(Base)
	for Key in _LEST_SemanticKeys() {
		Changed := Base.Clone()
		Changed[Key] := "other"
		AssertFalse(_LLM_Engine_BuildSemanticConfigSignature(Changed) == Reference, Key . ": a change is signed")
		Changed.Delete(Key)
		AssertContains(_LLM_Engine_BuildSemanticConfigSignature(Changed),
			"22:S18:engine_key_missing", Key . ": its absence is signed as such")
	}
	Changed := Base.Clone()
	Changed["show_info_bar"] := "other"
	AssertEqual(Reference, _LLM_Engine_BuildSemanticConfigSignature(Changed), "a display option is not signed")
	AssertEqual("", _LLM_Engine_BuildSemanticConfigSignature("state"), "a state that is no record has no signature")
	_LEST_Run(_Live)
	_Live() {
		global _LLM_Engine
		_LLM_Engine := Base
		AssertEqual(Reference, _LLM_Engine_BuildSemanticConfigSignature(), "the running engine by default")
	}
}
Test("LLM engine settings: every option the model sees is signed", _LEST_ConfigSignature)

_LEST_RequestSignature() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine
		_LLM_Engine["semantic_config_signature"] := "base"
		Profile := Map("id", "p")
		Plain := "4:base4:S1:p20:M2:On1:5:S2:id4:S1:p"
		Counted := "43:M2:On1:28:S24:num_predictions_override3:I"
		Live := "27:M2:On1:12:S9:live_mode3:I1;"
		AssertEqual(Plain, _LLM_Engine_RequestSemanticSignature("p", Profile), "an ordinary request")
		AssertEqual(Plain . Counted . "2;", _LLM_Engine_RequestSemanticSignature("p", Profile, 2), "a count of its own")
		AssertEqual(Plain . Live, _LLM_Engine_RequestSemanticSignature("p", Profile, 0, true), "a live request")
		AssertEqual(Plain . Counted . "1;" . Live, _LLM_Engine_RequestSemanticSignature("p", Profile, 1, true), "both")
		Mine := Map("id", "user_mine", "label", "Mine", "system_single", "x", "batch", false)
		_LLM_Engine["user_profiles"] := [Mine]
		AssertEqual(_LLM_Engine_RequestSemanticSignature("user_mine", Mine),
			_LLM_Engine_RequestSemanticSignature("user_mine"), "the user's own prompt is found by its id")
		_LLM_Engine.Delete("semantic_config_signature")
		AssertEqual("0:4:S1:p20:M2:On1:5:S2:id4:S1:p", _LLM_Engine_RequestSemanticSignature("p", Profile),
			"an engine that was never signed")

		_LLM_Engine["last_semantic_signature"] := "sig"
		AssertTrue(_LLM_Engine_CacheOwnsRequest("sig"), "the cached prediction answers the same request")
		AssertFalse(_LLM_Engine_CacheOwnsRequest("SIG"), "and no other")
		_LLM_Engine.Delete("last_semantic_signature")
		AssertFalse(_LLM_Engine_CacheOwnsRequest("sig"), "an engine that cached nothing")
	}
}
Test("LLM engine settings: a request is signed with its prompt, count and mode", _LEST_RequestSignature)





; ==============================
; ==============================
; ======= 4/ Publication =======
; ==============================
; ==============================

_LEST_Refresh() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine
		State := { Stops: 0, Critical: 0, Fail: false }
		_LEST_With([[LLM_Engine_StopGeneration, _Stop]], _Refresh)
		_Stop(Self) {
			State.Stops += 1
			State.Critical := A_IsCritical
			if State.Fail
				throw Error("the timer could not be cancelled")
		}
		_Refresh() {
			_LLM_Engine["semantic_config_signature"] := _LLM_Engine_BuildSemanticConfigSignature()
			Plan := _LLM_Engine_Plan()
			Plan.OnSent(1000)
			Previous := Critical(37)
			try {
				AssertEqual(false, _LLM_Engine_RefreshSemanticConfig(), "the same settings change nothing")
				AssertEqual(0, State.Stops, "and stop nothing")
				AssertEqual(1000, Plan.LastSentMs, "the rate floor is kept")
				AssertEqual(37, A_IsCritical, "with the caller's critical setting")

				Before := _LLM_Engine["semantic_config_signature"]
				_LLM_Engine["model"] := "another"
				State.Fail := true
				AssertThrows(_LLM_Engine_RefreshSemanticConfig, "a stop that fails is not hidden")
				AssertEqual(Before, _LLM_Engine["semantic_config_signature"], "the old signature stays, so it is retried")
				AssertEqual(37, A_IsCritical, "the critical setting is given back then too")
				State.Fail := false
				AssertEqual(true, _LLM_Engine_RefreshSemanticConfig(), "another model is a change")
				AssertEqual(37, A_IsCritical, "given back")
			} finally Critical(Previous)
			AssertEqual(2, State.Stops, "the running generation is stopped")
			AssertTrue(State.Critical > 0, "with the engine held")
			AssertEqual(_LLM_Engine_BuildSemanticConfigSignature(), _LLM_Engine["semantic_config_signature"],
				"the new settings are signed")
			AssertEqual("", Plan.LastSentMs, "and the rate floor starts again")
		}
	}
}
Test("LLM engine settings: a change the model sees stops the running generation", _LEST_Refresh)

; Option, a value the engine publishes as it is.
_LEST_Options() {
	return [
		["model", "model-x"], ["profile_id", "advanced"], ["backend", "ollama"], ["n_predictions", 2],
		["min_words", 2], ["max_words", 9], ["debounce_ms", 640], ["min_request_interval_ms", 410],
		["ctx_chars", 320], ["language", "eo"], ["temperature", "0.70"], ["instant_on_word_end", false],
		["after_hotstring", false], ["while_hotstring_tooltip", "both"], ["reset_on_nav", false],
		["disable_url_bars", true], ["disable_password_fields", false], ["show_info_bar", false],
		["streaming", false], ["show_all_at_once", true], ["pred_indent", 0], ["auto_raise_temp", false],
		["nav_modifiers", "ctrl"], ["val_modifiers", "alt"], ["inline_autotype", true], ["api_entry_id", "entry-x"],
		["ollama_port", 11999],
	]
}

_LEST_InitPublishesEachOption() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine
		_LLM_Engine["enabled"] := false
		for Row in _LEST_Options() {
			_LLM_Engine[Row[1]] := "before"
			LLM_Engine_Init(Map(Row[1], Row[2]))
			AssertEqual(Row[2], _LLM_Engine[Row[1]], Row[1] . " is published")
		}
		AssertTrue(_LLM_Engine["enabled"], "the engine runs once initialised")
		Profiles := [Map("id", "user_a", "label", "A", "system_single", "x", "batch", false)]
		Entries := [Map("Id", "e", "Provider", "openai", "Token", "t", "Model", "m")]
		LLM_Engine_Init(Map("user_profiles", Profiles, "disabled_apps", ["word"], "api_entries", Entries,
			"app_profile_overrides", Map("word", "user_a")))
		AssertEqual("user_a", _LLM_Engine["user_profiles"][1]["id"], "the prompts of the user")
		AssertEqual("word", _LLM_Engine["disabled_apps"][1], "the excluded applications")
		AssertEqual("e", _LLM_Engine["api_entries"][1]["Id"], "the API entries")
		AssertEqual("user_a", _LLM_Engine["app_profile_overrides"]["word"], "the prompts by application")
		AssertTrue(_LLM_Engine_SignaturesEqual(_LLM_Engine_BuildSemanticConfigSignature(),
			_LLM_Engine["semantic_config_signature"]), "and all of it is signed")
	}
}
Test("LLM engine settings: each option of an initialisation is published", _LEST_InitPublishesEachOption)

_LEST_InitRefusals() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine
		_LLM_Engine["enabled"] := false
		_LLM_Engine["model"] := "before"
		for Row in [
			["model", "LLM_Engine_Init options must be a Map."],
			[Map("model", "after", "n_predictions", "many"), "LLM_Engine_Init rejected invalid option 'n_predictions'."],
			[Map("model", "after", "api_entries", "none"), "LLM_Engine_Init rejected invalid option 'api_entries'."],
			[Map("model", "after", "user_profiles", 1), "LLM_Engine_Init rejected invalid option 'user_profiles'."],
			[Map("model", "after", "disabled_apps", 1), "LLM_Engine_Init rejected invalid option 'disabled_apps'."],
			[Map("model", "after", "app_profile_overrides", 1),
				"LLM_Engine_Init rejected invalid option 'app_profile_overrides'."],
		] {
			Refusal := ""
			try
				LLM_Engine_Init(Row[1])
			catch TypeError as Err
				Refusal := Err.Message
			AssertEqual(Row[2], Refusal, "case " . A_Index . ": refused")
			AssertEqual("before", _LLM_Engine["model"], "case " . A_Index . ": no option is published")
			AssertFalse(_LLM_Engine["enabled"], "case " . A_Index . ": and the engine does not start")
		}
	}
}
Test("LLM engine settings: one invalid option refuses the whole initialisation", _LEST_InitRefusals)

_LEST_InitDerivedValues() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine, _I18nLocale
		Previous := Critical(37)
		try {
			LLM_Engine_Init(Map("backend", "ollama", "streaming", true))
			AssertEqual(37, A_IsCritical, "the caller's critical setting is given back")
		} finally Critical(Previous)
		AssertEqual(true, _LLM_Engine["streaming"], "Ollama streams when asked")
		LLM_Engine_Init(Map("backend", "api"))
		AssertEqual(false, _LLM_Engine["streaming"], "a remote backend never does")
		_LLM_Engine.Delete("backend")
		LLM_Engine_Init(Map("streaming", true))
		AssertEqual(true, _LLM_Engine["streaming"], "an engine that names no backend runs Ollama")
		_LLM_Engine.Delete("streaming")
		LLM_Engine_Init(Map())
		AssertEqual(false, _LLM_Engine["streaming"], "and streams only when asked")

		_LLM_Engine["language"] := "before"
		_I18nLocale := ""
		LLM_Engine_Init(Map())
		AssertEqual("before", _LLM_Engine["language"], "without an interface language nothing changes")
		_I18nLocale := "de"
		LLM_Engine_Init(Map())
		AssertEqual("de", _LLM_Engine["language"], "the predictions follow the interface language")
		LLM_Engine_Init(Map("language", "it"))
		AssertEqual("it", _LLM_Engine["language"], "unless one is given")
	}
}
Test("LLM engine settings: streaming and language are derived at the initialisation", _LEST_InitDerivedValues)

; Turned off, the AI forgets live mode: turned on again it must not resume it.
_LEST_Switch() {
	_LEST_Run(_Body)
	_Body() {
		global _LLM_Engine
		State := { Timers: 0, Reasons: [] }
		_LEST_With([
			[LLM_Engine_CancelTimer, (Self) => State.Timers += 1],
			[LLM_Engine_LiveStop, (Self, Reason) => State.Reasons.Push(Reason)],
		], _Switch)
		_Switch() {
			LLM_Engine_SetEnabled(true)
			AssertTrue(_LLM_Engine["enabled"], "on")
			AssertEqual(0, State.Timers + State.Reasons.Length, "turning on cancels nothing")
			LLM_Engine_SetEnabled(false)
			AssertFalse(_LLM_Engine["enabled"], "off")
			AssertEqual(1, State.Timers, "the waiting prediction is cancelled")
			AssertEqual(1, State.Reasons.Length, "live mode is ended")
			AssertEqual("the AI was turned off", State.Reasons[1], "and the log says why")
		}
	}
}
Test("LLM engine settings: turning the AI off ends the wait and live mode", _LEST_Switch)
