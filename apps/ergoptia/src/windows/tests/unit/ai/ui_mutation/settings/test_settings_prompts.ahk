; tests/unit/ai/ui_mutation/test_settings_prompts.ahk

; ==============================================================================
; MODULE: AI Settings Prompt Mutation Tests
; DESCRIPTION:
; The input validators, prompts and apply owners of ai/ui/menu/settings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0


_SET_InvalidInput() {
	Seen := [], Boxes := []
	AssertEqual(false, _LLM_Menu_NotifyInvalidInput((Args*) => Seen.Push(Args)))
	AssertEqual(1, Seen.Length)
	AssertEqual(t("menu.llm.invalid_input"), Seen[1][1])
	AssertEqual(t("common.error_title"), Seen[1][2])
	_SET_Stubs([Ui_MsgBox, (Self, Args*) => Boxes.Push(Args)],
		() => AssertEqual(false, _LLM_Menu_NotifyInvalidInput()))
	AssertEqual(1, Boxes.Length)
	AssertEqual(t("menu.llm.invalid_input"), Boxes[1][1])
	AssertEqual(t("common.error_title"), Boxes[1][2])
	AssertEqual("Icon!", Boxes[1][3])
}
Test("settings prompts: invalid input is told through the notifier or a box", _SET_InvalidInput)

_SET_IntegerPrompt() {
	Seen := []
	Notify_ := (Args*) => Seen.Push(Args)
	Value := 99
	AssertFalse(_LLM_Menu_TryNormalizeIntegerPrompt("Cancel", "5", "min_words", &Value, Notify_))
	AssertEqual(false, Value)
	AssertEqual(0, Seen.Length, "a cancelled box says nothing")
	AssertTrue(_LLM_Menu_TryNormalizeIntegerPrompt("OK", "7", "min_words", &Value, Notify_))
	AssertEqual(7, Value)
	AssertTrue(_LLM_Menu_TryNormalizeIntegerPrompt("OK", "", "min_words", &Value, Notify_), "blank resets")
	AssertEqual(Integer(ManifestDefaultFor(ConfigKey.LLM_GENERATION_MIN_WORDS)), Value)
	AssertEqual(0, Seen.Length)
	AssertFalse(_LLM_Menu_TryNormalizeIntegerPrompt("OK", "abc", "min_words", &Value, Notify_))
	AssertEqual(false, Value)
	AssertEqual(t("dialog.value_check.title"), Seen[1][2], "a declared key names its range")
	; An undeclared key has the plain integer grammar.
	AssertTrue(_LLM_Menu_TryNormalizeIntegerPrompt("OK", "-3", "pred_indent", &Value, Notify_))
	AssertEqual(-3, Value)
	for Bad in ["x", "99"] {
		Seen.Length := 0
		AssertFalse(_LLM_Menu_TryNormalizeIntegerPrompt("OK", Bad, "pred_indent", &Value, Notify_), Bad)
		AssertEqual(false, Value)
		AssertEqual(1, Seen.Length)
		AssertEqual(t("menu.llm.invalid_input"), Seen[1][1], Bad)
	}
}
Test("settings prompts: an integer answer is parsed, reset or refused", _SET_IntegerPrompt)

_SET_Refusal() {
	Seen := [], Shown := []
	Entry := ValueCheckEntryFor(ConfigKey.LLM_GENERATION_TEMPERATURE)
	Typed := Map("ok", false, "reason", "wrong_type", "min", Entry["min"], "max", Entry["max"])
	_SET_WithLog(_Body)
	_Body(Lines) {
		AssertEqual(false, _LLM_Menu_NotifyRefusal(ConfigKey.LLM_GENERATION_TEMPERATURE, Typed, "9", (Args*) => Seen.Push(Args)))
		AssertEqual(1, Seen.Length)
		AssertEqual(ValueCheckRenderMessage(ValueCheckMessageParts(Entry, Typed), (K) => t(K)), Seen[1][1])
		AssertEqual(t("dialog.value_check.title"), Seen[1][2])
		AssertEqual(1, _SET_Lines(Lines, "wrong_type"))
		AssertEqual(1, _SET_Lines(Lines, "Typed value for " . ConfigKey.LLM_GENERATION_TEMPERATURE))
	}
	_SET_Stubs([ValueCheckShowRefusal, (Self, Args*) => Shown.Push(Args)],
		() => AssertEqual(false, _LLM_Menu_NotifyRefusal("key.x", Typed, "raw")))
	AssertEqual(1, Shown.Length)
	AssertEqual("key.x", Shown[1][1])
	AssertEqual("raw", Shown[1][3])
}
Test("settings prompts: a schema refusal names its range", _SET_Refusal)

_SET_PortPrompt() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Seen := [], Value := 5
		Notify_ := (Args*) => Seen.Push(Args)
		AssertFalse(_LLM_Menu_TryNormalizePortPrompt("Cancel", "12000", &Value, Notify_))
		AssertEqual(false, Value)
		AssertEqual(0, Seen.Length)
		AssertTrue(_LLM_Menu_TryNormalizePortPrompt("OK", "12000", &Value, Notify_))
		AssertEqual(12000, Value)
		AssertFalse(_LLM_Menu_TryNormalizePortPrompt("OK", "11434", &Value, Notify_), "the stock port")
		AssertEqual(1, Seen.Length)
		AssertEqual(t("menu.llm.invalid_input"), Seen[1][1])
	}
}
Test("settings prompts: a port answer is bounded and never the stock port", _SET_PortPrompt)

_SET_TemperaturePrompt() {
	Seen := [], Value := 5
	Notify_ := (Args*) => Seen.Push(Args)
	AssertFalse(_LLM_Menu_TryNormalizeTemperaturePrompt("Cancel", "0.5", &Value, Notify_))
	AssertEqual(false, Value)
	AssertTrue(_LLM_Menu_TryNormalizeTemperaturePrompt("OK", "0,5", &Value, Notify_), "a decimal comma")
	Dotted := 0
	AssertTrue(LLM_Option_TryNormalizeTemperature("0.5", &Dotted))
	AssertEqual(Dotted, Value)
	AssertTrue(_LLM_Menu_TryNormalizeTemperaturePrompt("OK", "", &Value, Notify_), "blank resets")
	Default_ := 0
	AssertTrue(LLM_Option_TryNormalizeTemperature(
		Format("{:.2f}", ManifestDefaultFor(ConfigKey.LLM_GENERATION_TEMPERATURE) + 0), &Default_))
	AssertEqual(Default_, Value)
	AssertEqual(0, Seen.Length)
	AssertFalse(_LLM_Menu_TryNormalizeTemperaturePrompt("OK", "99", &Value, Notify_))
	AssertEqual(false, Value)
	Entry := ValueCheckEntryFor(ConfigKey.LLM_GENERATION_TEMPERATURE)
	Refusal := Map("ok", false, "reason", "wrong_type", "min", Entry["min"], "max", Entry["max"])
	AssertEqual(ValueCheckRenderMessage(ValueCheckMessageParts(Entry, Refusal), (K) => t(K)), Seen[1][1])
}
Test("settings prompts: a temperature answer takes a comma, resets or is refused", _SET_TemperaturePrompt)

_SET_TextPrompts() {
	Seen := [], Value := "keep", Id := "keep"
	Notify_ := (Args*) => Seen.Push(Args)
	AssertFalse(_LLM_Menu_TryRequiredPrompt("Cancel", "a", &Value, Notify_))
	AssertEqual("", Value)
	AssertEqual(0, Seen.Length)
	AssertTrue(_LLM_Menu_TryRequiredPrompt("OK", "  a  ", &Value, Notify_))
	AssertEqual("a", Value)
	AssertFalse(_LLM_Menu_TryRequiredPrompt("OK", "   ", &Value, Notify_))
	AssertEqual("", Value)
	AssertEqual(1, Seen.Length)
	Providers := Map("openai", 1)
	AssertFalse(_LLM_Menu_TryProviderPrompt("Cancel", "openai", Providers, &Id, Notify_))
	AssertEqual("", Id)
	AssertEqual(1, Seen.Length)
	AssertTrue(_LLM_Menu_TryProviderPrompt("OK", " openai ", Providers, &Id, Notify_))
	AssertEqual("openai", Id)
	AssertFalse(_LLM_Menu_TryProviderPrompt("OK", "other", Providers, &Id, Notify_))
	AssertEqual("", Id)
	AssertEqual(2, Seen.Length)
	AssertFalse(_LLM_Menu_TryProviderPrompt("OK", "openai", ["openai"], &Id, Notify_), "providers are a Map")
	AssertEqual(3, Seen.Length)
}
Test("settings prompts: required and provider answers are trimmed or refused", _SET_TextPrompts)

; Records an input box, its Critical state, and answers it.
_SET_Box(Boxes, Answer, Self, Prompt, Title, Options, Default_) {
	Boxes.Push({ Prompt: Prompt, Title: Title, Options: Options, Default: Default_, Critical: A_IsCritical })
	return Answer
}

_SET_NumericPrompts() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		for Vector in [
			{ Run: LLM_Menu_PromptNumeric.Bind("min_words", "T", "P"), Key: "min_words", Title: "T", Prompt: "P",
				Raw: "6", Value: 6, Context: "the LLM numeric 'min_words' setting" },
			{ Run: LLM_Menu_PromptMaxWords, Key: "max_words", Title: t("menu.llm.generation_menu_title"),
				Prompt: t("menu.llm.max_words_prompt"), Raw: "9", Value: 9, Context: "the LLM maximum-word setting" },
			{ Run: LLM_Menu_PromptTemperature, Key: "temperature", Title: t("menu.llm.generation_menu_title"),
				Prompt: t("menu.llm.temperature_prompt"), Raw: "0,7", Value: "", Context: "the LLM temperature setting" }] {
			_SET_CheckPrompt(Menu_, Vector)
		}
	}
}
_SET_CheckPrompt(Menu_, Vector) {
	Boxes := [], Log := []
	Expected := Vector.Value
	if Vector.Key == "temperature" {
		Normalized := 0
		LLM_Option_TryNormalizeTemperature("0.7", &Normalized)
		Expected := Normalized
	}
	Run_ := Vector.Run
	_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log),
		Ui_InputBox, _SET_Box.Bind(Boxes, { Result: "OK", Value: Vector.Raw })], _Ok)
	_Ok() {
		PreviousCritical := Critical("On")
		try {
			Run_.Call()
			AssertTrue(A_IsCritical, "the inherited Critical is restored " . Vector.Key)
		} finally Critical(PreviousCritical)
		AssertEqual(1, Boxes.Length)
		AssertEqual(0, Boxes[1].Critical, "a dialog never runs under Critical " . Vector.Key)
		AssertEqual(Vector.Prompt, Boxes[1].Prompt)
		AssertEqual(Vector.Title, Boxes[1].Title)
		AssertEqual("w400 h120", Boxes[1].Options)
		AssertEqual(Menu_[Vector.Key], Boxes[1].Default)
		AssertEqual(1, Log.Length)
		AssertEqual(Vector.Context, Log[1].Context)
		AssertTrue(Log[1].Apply == _LLM_Menu_ApplyStandardCommitted)
		AssertEqual(Expected, _SET_Mutated(Log[1], Menu_)[Vector.Key])
		Run_.Call()
		AssertEqual(2, Boxes.Length, "without Critical too")
		AssertEqual(2, Log.Length)
	}
	_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log),
		Ui_InputBox, _SET_Box.Bind(Boxes, { Result: "Cancel", Value: Vector.Raw })], _Cancel)
	_Cancel() {
		Count := Log.Length
		Run_.Call()
		AssertEqual(Count, Log.Length, "a cancelled box commits nothing " . Vector.Key)
	}
}
Test("settings prompts: a numeric answer is committed outside Critical", _SET_NumericPrompts)

_SET_ModifierPrompts() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		for Vector in [
			{ Run: LLM_Menu_PromptNavModifiers, Key: "nav_modifiers", Prompt: "menu.llm.nav_modifiers_prompt" },
			{ Run: LLM_Menu_PromptValModifiers, Key: "val_modifiers", Prompt: "menu.llm.val_modifiers_prompt" }]
			_SET_CheckModifierPrompt(Menu_, Vector)
	}
}
_SET_CheckModifierPrompt(Menu_, Vector) {
	Boxes := [], Commits := []
	Run_ := Vector.Run
	_SET_Stubs([LLM_Menu_CommitNavModifier, (Self, Args*) => (Commits.Push(Args), "nav"),
		Ui_InputBox, _SET_Box.Bind(Boxes, { Result: "OK", Value: "shift" })], _Ok)
	_Ok() {
		PreviousCritical := Critical("On")
		try {
			AssertEqual("nav", Run_.Call())
			AssertTrue(A_IsCritical)
		} finally Critical(PreviousCritical)
		AssertEqual(0, Boxes[1].Critical)
		AssertEqual(t(Vector.Prompt), Boxes[1].Prompt)
		AssertEqual(t("menu.llm.nav_menu_title"), Boxes[1].Title)
		AssertEqual(Menu_[Vector.Key], Boxes[1].Default)
		AssertEqual(1, Commits.Length)
		AssertEqual(Vector.Key, Commits[1][1])
		AssertEqual("shift", Commits[1][2])
	}
	_SET_Stubs([LLM_Menu_CommitNavModifier, (Self, Args*) => Commits.Push(Args),
		Ui_InputBox, _SET_Box.Bind(Boxes, { Result: "Cancel", Value: "shift" })], () => Run_.Call())
	AssertEqual(1, Commits.Length, "a cancelled box commits nothing")
}
Test("settings prompts: a modifier answer reaches its own setting", _SET_ModifierPrompts)

_SET_PromptRoutes() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Seen := []
		_SET_Stubs([LLM_Menu_PromptNumeric, (Self, Args*) => Seen.Push(Args)], _Check)
		_Check() {
			LLM_Menu_PromptDebounce()
			LLM_Menu_PromptMinRequestInterval()
			LLM_Menu_PromptCtxChars()
			LLM_Menu_PromptMinWords()
			for Index, Expected in [
				["debounce_ms", "menu.llm.trigger_menu_title", t("menu.llm.debounce_prompt")],
				["min_request_interval_ms", "menu.llm.trigger_menu_title", StrReplace(t("menu.settings.min_interval_prompt"), "%s", 300)],
				["ctx_chars", "menu.llm.generation_menu_title", t("menu.llm.context_length_prompt")],
				["min_words", "menu.llm.generation_menu_title", t("menu.llm.min_words_prompt")]] {
				AssertEqual(Expected[1], Seen[Index][1])
				AssertEqual(t(Expected[2]), Seen[Index][2])
				AssertEqual(Expected[3], Seen[Index][3])
			}
		}
	}
}
Test("settings prompts: each setting opens its own titled prompt", _SET_PromptRoutes)

_SET_OllamaPortPrompt() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Boxes := [], Log := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log),
			Ui_InputBox, _SET_Box.Bind(Boxes, { Result: "OK", Value: "12001" })], _Ok)
		_Ok() {
			PreviousCritical := Critical("On")
			try {
				LLM_Menu_PromptOllamaPort()
				AssertTrue(A_IsCritical)
			} finally Critical(PreviousCritical)
			AssertEqual(0, Boxes[1].Critical)
			AssertEqual(11500, Boxes[1].Default, "an unset port offers the shared one")
			Expected := StrReplace(StrReplace(t("menu.llm.server_port_prompt"), "%s", "Ollama", , , 1), "%s", 11500)
			AssertEqual(Expected, Boxes[1].Prompt)
			AssertContains(Boxes[1].Prompt, "11500")
			AssertEqual(StrReplace(t("menu.llm.server_port_title"), "%s", "Ollama"), Boxes[1].Title)
			AssertEqual("w400 h120", Boxes[1].Options)
			Menu_["ollama_port"] := 11600
			LLM_Menu_PromptOllamaPort()
			AssertEqual(11600, Boxes[2].Default)
			_SET_CheckPortCommit(Log[1], Menu_, "the Ollama port setting", 12001)
			AssertEqual("committed", LLM_Menu_ResetOllamaPort(11500))
			_SET_CheckPortCommit(Log[3], Menu_, "the Ollama port reset", 11500)
		}
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log),
			Ui_InputBox, _SET_Box.Bind(Boxes, { Result: "Cancel", Value: "12001" })], () => LLM_Menu_PromptOllamaPort())
		AssertEqual(3, Log.Length, "a cancelled box commits nothing")
	}
}
_SET_CheckPortCommit(Call, Menu_, Context, Port) {
	Candidate := Menu_.Clone()
	Candidate["ollama_port"] := 1
	AssertEqual(Context, Call.Context)
	AssertTrue(Call.Apply == _LLM_Menu_ApplyOllamaPortCommitted)
	AssertTrue(Call.Mutate.Call(Candidate))
	AssertEqual(Port, Candidate["ollama_port"])
	AssertEqual(7, Call.Rest.Length)
	Loop 5
		AssertEqual(0, Call.Rest[A_Index])
	AssertTrue(Call.Rest[6] == _LLM_Menu_PrepareOllamaPortCandidate)
	AssertTrue(Call.Rest[7] == _LLM_Menu_PublishOllamaPortCandidate)
}
Test("settings prompts: the Ollama port is asked and reset through its own owners", _SET_OllamaPortPrompt)

_SET_ApplyPort() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Events := [], Accept := [false]
		_SET_Stubs([LLM_Ollama_SetPort, (Self, Port) => (Events.Push("port " . Port), Accept[1]),
			LLM_Menu_BuildOpts, (*) => "opts",
			LLM_Engine_Init, (Self, Opts) => Events.Push("init " . Opts),
			LLM_Menu_RequestBuild, (Self, Reason) => Events.Push("build " . Reason),
			LLM_Menu_ScheduleBackendLifecycle, (Self, Arg) => Events.Push("lifecycle " . Arg)], _Check)
		_Check() {
			AssertFalse(_LLM_Menu_ApplyOllamaPortCommitted(Map("ollama_port", 12000, "enabled", true, "backend", "ollama")))
			AssertEqual(1, Events.Length, "a refused port applies nothing")
			Accept[1] := true
			for Vector in [[Map("enabled", true, "backend", "ollama"), 4], [Map("enabled", false, "backend", "ollama"), 3],
				[Map("enabled", true, "backend", "api"), 3], [Map("backend", "ollama"), 3], [Map("enabled", true), 3]] {
				Events.Length := 0
				Candidate := Vector[1]
				Candidate["ollama_port"] := 12000
				AssertTrue(_LLM_Menu_ApplyOllamaPortCommitted(Candidate))
				AssertEqual(Vector[2], Events.Length)
				AssertEqual("port 12000", Events[1])
				AssertEqual("init opts", Events[2])
				AssertEqual("build ollama_port_committed", Events[3])
				if Vector[2] == 4
					AssertEqual("lifecycle 0", Events[4])
			}
		}
	}
}
Test("settings prompts: a committed port rebuilds the engine and restarts only a live Ollama", _SET_ApplyPort)

_SET_ApplyNav() {
	Seen := []
	_SET_Stubs([_LLM_Menu_ApplyStandardCommitted, (Self, Args*) => (Seen.Push(1), "applied")],
		() => AssertEqual("applied", _LLM_Menu_ApplyNavCommitted(Map())))
	AssertEqual(1, Seen.Length)
}
Test("settings prompts: committed navigation modifiers take the standard apply", _SET_ApplyNav)
