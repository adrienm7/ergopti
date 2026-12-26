; tests/unit/ai/vision/test_binding_and_configuration.ahk

; ==============================================================================
; MODULE: Screen Reading Binding and Configuration (Windows)
; DESCRIPTION:
; The edges of the value a key binding stores, the model it resolves to, the
; screen actions, and each field vision.json must hold for the file to be used.
;
; ROOT CAUSE ENCODED:
; A binding is typed by hand and the file is edited by hand. What is wrong must
; be named where it is read, not sent to a provider as half a request.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ The stored binding =======
; =====================================
; =====================================

_LVBC_Valid() {
	Accent := Chr(0x00E9)
	Longest := "", Accents := ""
	loop 200
		Longest .= "m"
	loop 100
		Accents .= Accent
	for Row in [
		["a", "a", ""], ["local", "local", ""], ["open_ai2", "open_ai2", ""],
		["openai|m", "openai", "m"], ["openai|a b", "openai", "a b"], ["openai|hf.co/o/r:Q4", "openai", "hf.co/o/r:Q4"],
		["openai|" . Longest, "openai", Longest], ["openai|" . Accents, "openai", Accents],
		["openai|" . Accent, "openai", Accent],
	] {
		Reason := "stale"
		Parsed := LLM_Vision_Parse(Row[1], &Reason)
		AssertTrue(Parsed is Map, "case " . A_Index . " parses")
		AssertEqual("", Reason, "case " . A_Index . " has no refusal")
		AssertEqual(Row[2], Parsed["backend"])
		AssertEqual(Row[3], Parsed.Get("model", ""))
		AssertEqual(Row[3] == "" ? 1 : 2, Parsed.Count, "case " . A_Index . " holds a model only when one is named")
		AssertEqual(true, LLM_Vision_IsValid(Row[1]))
	}
}
Test("vision binding: a backend, or a backend and a model of at most 200 bytes", _LVBC_Valid)

_LVBC_Refused() {
	TooLong := "", TooManyBytes := "a"
	loop 201
		TooLong .= "m"
	loop 100
		TooManyBytes .= Chr(0x00E9)
	for Reason, Values in Map(
		"not a string", [12, 0, Map()],
		"invalid backend id", ["", "|", "|m", "OpenAI", "1a", "_a", "a-b", "a b", "local`n", "openai`n|m", "É"],
		"invalid model length", ["openai|", "openai|" . TooLong, "openai|" . TooManyBytes],
		"invalid model name", ["openai|a|b", "openai||", "openai|a" . Chr(1) . "b", "openai|a" . Chr(0x1F) . "b",
			"openai|a" . Chr(0x7F) . "b", "openai|a`nb", "openai| a", "openai|a ", "openai| "],
	)
		for Value in Values {
			AssertEqual("", LLM_Vision_Parse(Value, &Why), Reason . ", case " . A_Index)
			AssertEqual(Reason, Why, Reason . ", case " . A_Index . ": the reason")
			AssertEqual(false, LLM_Vision_IsValid(Value))
		}
}
Test("vision binding: a malformed value is refused with its reason", _LVBC_Refused)

_LVBC_Model() {
	Config := Map("default_models", Map("local", "default-m", "broken", 12))
	for Row in [
		[Map("backend", "local"), Config, "default-m", "the backend's default"],
		[Map("backend", "local", "model", "own"), Config, "own", "the binding's own model"],
		[Map("backend", "openai"), Config, "", "a backend without a default"],
		[Map("backend", "broken"), Config, "", "a default that is no text"],
		[Map("backend", "local"), Map(), "", "a file without defaults"],
		[Map("backend", "local"), Map("default_models", "m"), "", "defaults that are no table"],
		[Map("backend", "local"), "", "", "no file"],
	]
		AssertEqual(Row[3], LLM_Vision_ResolveModel(Row[1], Row[2]), Row[4])
}
Test("vision binding: the model it runs, never a guess", _LVBC_Model)

_LVBC_Composed() {
	for Row in [
		["openai", " m ", "d", "openai|m"], ["openai", "m", "", "openai|m"], ["openai", "`t ", "d", "openai"],
		["openai", "", "d", "openai"], ["cerebras", "", "", "cerebras|"], ["cerebras", " ", "", "cerebras|"],
	]
		AssertEqual(Row[4], LLM_Vision_ComposeParameter(Row[1], Row[2], Row[3]), "case " . A_Index)
}
Test("vision binding: the value of a picked backend and a typed model", _LVBC_Composed)

_LVBC_Actions() {
	Actions := LLM_VisionActions()
	AssertEqual(3, Actions.Count)
	for Row in [["llm_screen_region", "region", "answers"], ["llm_screen_full", "full", "answers"],
			["llm_screen_error", "region", "error_answers"]] {
		AssertEqual(Row[2], Actions[Row[1]], Row[1] . ": its capture")
		AssertEqual(Row[3], LLM_Vision_AnswersKey(Row[1]), Row[1] . ": its answers")
	}
	AssertEqual("LLM_Vision_AnswersKey: unknown screen action llm_screen.",
		_LNQF_Refusal(LLM_Vision_AnswersKey.Bind("llm_screen")), "another action is named in the refusal")
}
Test("vision binding: each screen action has its capture and its answers", _LVBC_Actions)





; =========================================
; =========================================
; ======= 2/ The configuration file =======
; =========================================
; =========================================

; The smallest file the screen actions accept.
_LVBC_Config(Changes*) {
	Config := Map("screen_tag", "S:", "answer_tag", "A:", "image_mime", "image/png", "read_prompt", "Read.",
		"max_image_edge", 1, "read_max_tokens", 1, "answer_max_tokens", 1, "default_models", Map(),
		"answers", [Map("id", "a", "prompt", "P")], "error_answers", [Map("id", "", "prompt", "P")])
	loop Changes.Length // 2
		Config[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Config
}

_LVBC_Verdict(Config) {
	return _LNQF_Refusal(_LLM_Vision_ValidateConfig.Bind(Config, "v.json"))
}

_LVBC_ConfigRefusals() {
	AssertEqual("", _LVBC_Verdict(_LVBC_Config()), "the smallest file is accepted")
	AssertEqual("v.json: the root must be an object.", _LVBC_Verdict([]))
	AssertEqual("v.json: the root must be an object.", _LVBC_Verdict(""))
	for Key in ["screen_tag", "answer_tag", "image_mime", "read_prompt"] {
		AssertEqual("v.json: " . Key . " must be a non-empty string.", _LVBC_Verdict(_LVBC_Config(Key, "")), Key . " empty")
		AssertEqual("v.json: " . Key . " must be a non-empty string.", _LVBC_Verdict(_LVBC_Config(Key, 12)), Key . " a number")
	}
	for Key in ["max_image_edge", "read_max_tokens", "answer_max_tokens"]
		for Value in [0, -1, "5", 1.5, ""]
			AssertEqual("v.json: " . Key . " must be a positive integer.", _LVBC_Verdict(_LVBC_Config(Key, Value)),
				Key . ", case " . A_Index)
	for Value in ["", [], 0]
		AssertEqual("v.json: default_models must be an object.", _LVBC_Verdict(_LVBC_Config("default_models", Value)))
}
Test("vision configuration: each wrong field is named", _LVBC_ConfigRefusals)

_LVBC_AnswerRefusals() {
	for Key in ["answers", "error_answers"] {
		for Value in ["", Map(), []]
			AssertEqual("v.json: " . Key . " must be a non-empty array.", _LVBC_Verdict(_LVBC_Config(Key, Value)),
				Key . ", case " . A_Index)
		Good := Map("id", "a", "prompt", "P")
		for Entry in ["P", Map("id", 12, "prompt", "P"), Map("id", "a", "prompt", 12), Map("id", "a", "prompt", "")] {
			AssertEqual("v.json: every entry of " . Key . " needs an id and a prompt.",
				_LVBC_Verdict(_LVBC_Config(Key, [Good, Entry])), Key . ", entry " . A_Index)
		}
		AssertEqual("", _LVBC_Verdict(_LVBC_Config(Key, [Good, Good])), Key . ": several entries")
	}
	; What is absent is refused with the same words as what is wrong.
	for Key, Needed in Map("screen_tag", "a non-empty string", "answer_tag", "a non-empty string", "image_mime", "a non-empty string",
			"read_prompt", "a non-empty string", "max_image_edge", "a positive integer", "read_max_tokens", "a positive integer",
			"answer_max_tokens", "a positive integer", "default_models", "an object", "answers", "a non-empty array",
			"error_answers", "a non-empty array") {
		Config := _LVBC_Config()
		Config.Delete(Key)
		AssertEqual("v.json: " . Key . " must be " . Needed . ".", _LVBC_Verdict(Config), "a file without " . Key)
	}
	for Entry in [Map("id", "a"), Map("prompt", "P")]
		AssertEqual("v.json: every entry of answers needs an id and a prompt.", _LVBC_Verdict(_LVBC_Config("answers", [Entry])),
			"an incomplete answer, case " . A_Index)
}
Test("vision configuration: each answer needs an id and a prompt", _LVBC_AnswerRefusals)

Test("vision configuration: the file is checked at its first use, then kept",
	_LOCH_Verdict.Bind("reads", "LLM_Vision_Config", "vision_file_body.ahk"))

_LVBC_ReadOnce() {
	First := LLM_Vision_Config()
	AssertEqual("SCREEN:", First["screen_tag"], "the shipped file")
	AssertEqual(ObjPtr(First), ObjPtr(LLM_Vision_Config()), "is read once and kept")
}
Test("vision configuration: the shipped file is read once", _LVBC_ReadOnce)
