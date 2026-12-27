; tests/unit/gestures/engine/test_parameter_refusals.ahk

; ==============================================================================
; MODULE: Parameter Refusals and Prompts
; DESCRIPTION:
; What the user reads when a parameter is refused (one translated sentence per
; kind of parameter) and what each kind of parameter asks for.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Refusals =========
; =============================
; =============================

; @returns {String} The reason shown, or "accepted" when the value passes.
_GPR_Reason(Action, Value) {
	ErrorText := ""
	if GestureValidateActionParameter(Action, Value, &ErrorText) {
		AssertEqual("", ErrorText, "an accepted value leaves no reason for " . Action)
		return "accepted"
	}
	return ErrorText
}

; @returns {String} A translated reason, never its own key.
_GPR_Text(Key) {
	Text := t(Key)
	AssertTrue(Text != "" && Text != Key, "translated: " . Key)
	return Text
}

_GPR_Refusals() {
	global USER_ACTION_MAX_COMMAND_BYTES
	Program := '{"version":1,"executable":"C:\\Windows\\System32\\notepad.exe","arguments":[]}'
	AssertEqual("accepted", _GPR_Reason("run_program", Program))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_program"), _GPR_Reason("run_program", "notepad.exe"))
	AssertEqual("accepted", _GPR_Reason("copy", "anything"), "an action without a parameter takes any value")
	AssertEqual(StrReplace(_GPR_Text("dialog.gestures.param_err_command"), "{1}", USER_ACTION_MAX_COMMAND_BYTES),
		_GPR_Reason("run_command", "not a stored command"))
	AssertContains(_GPR_Reason("run_command", "x"), String(USER_ACTION_MAX_COMMAND_BYTES), "the limit is named")
	AssertEqual(_GPR_Text("dialog.gestures.param_err_path"), _GPR_Reason("open_path", "relative\file"))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_menu_item"), _GPR_Reason("menu_command", "no/such/row"))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_workflow"), _GPR_Reason("run_workflow", "not an id!"))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_llm_prompt"), _GPR_Reason("llm_prompt_prediction", " padded "))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_llm_vision"), _GPR_Reason("llm_screen_full", "OpenAI"))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_app"), _GPR_Reason("open_app", " padded.exe"))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_llm_language"),
		_GPR_Reason("llm_translate_selection", " padded "))
}
Test("parameters: a refused value says why, in the user's language (gesture-parameter-refusals)",
	_GPR_Refusals)

_GPR_LinkRefusals() {
	AssertEqual("accepted", _GPR_Reason("open_url", "  https://example.org/a  "), "a pasted address is trimmed")
	AssertEqual(_GPR_Text("dialog.gestures.param_err_url"), _GPR_Reason("open_url", "ftp://example.org"))
	AssertEqual("accepted", _GPR_Reason("search_web", "https://example.org/?q=%s"))
	AssertEqual("accepted", _GPR_Reason("open_url", "https://example.org/a%sb%s"), "only a search needs %s")
	AssertEqual(_GPR_Text("dialog.gestures.param_err_no_placeholder"),
		_GPR_Reason("search_web", "https://example.org/?q="))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_many_placeholders"),
		_GPR_Reason("search_web", "https://example.org/?q=%s%s"), "two adjacent placeholders are two")
	AssertEqual(_GPR_Text("dialog.gestures.param_err_url"), _GPR_Reason("search_web", "example.org/?q=%s"))
	AssertEqual(_GPR_Text("dialog.gestures.param_err_wrap_pair"), _GPR_Reason("wrap_selection", "not a pair"))
}
Test("parameters: a refused link or search address names the fault (gesture-parameter-refusals)",
	_GPR_LinkRefusals)

_GPR_SendKeysRefusals() {
	Limit := SendKeysVocabulary()["text_max_code_points"]
	for Action, Kind in Map("send_text", "text", "send_key", "key", "send_shortcut", "shortcut") {
		Reason := _GPR_Reason(Action, "")
		AssertEqual(StrReplace(_GPR_Text("dialog.gestures.param_err_" . Kind), "{1}", Limit), Reason, Action)
		AssertEqual(Reason, GestureSendKeysErrorText(Kind), "the picker page shows the native prompt's refusal")
	}
	AssertContains(GestureSendKeysErrorText("text"), String(Limit), "the longest text is named")
}
Test("parameters: an empty text, key or shortcut is refused with the picker page's words (gesture-parameter-refusals)",
	_GPR_SendKeysRefusals)

; A kind the catalogue declares and this driver has no validator for must stop,
; never accept the value.
_GPR_UnknownKind() {
	global GESTURE_ACTION_CATALOGUE
	Actions := GESTURE_ACTION_CATALOGUE.Actions
	AssertFalse(Actions.Has("_gpr_future"), "the probe action is not a real one")
	Actions["_gpr_future"] := { Parameter: "future_kind", Confirm: false, LabelKey: "sg_actions.copy" }
	try {
		AssertThrows(GestureValidateActionParameter.Bind("_gpr_future", "Name"),
			"a parameter kind without a validator is a defect, not an accepted value")
		AssertThrows(GestureActionParameterPrompt.Bind("_gpr_future"), "nor has it a prompt")
	} finally Actions.Delete("_gpr_future")
	AssertThrows(GestureActionParameterPrompt.Bind("copy"), "an action without a parameter is never asked for one")
}
Test("parameters: an unknown parameter kind is never accepted or asked (gesture-parameter-refusals)",
	_GPR_UnknownKind)





; ============================
; ============================
; ======= 2/ Prompts =========
; ============================
; ============================

_GPR_Prompts() {
	UpdaterDoubles_With([[LLM_Menu_PromptChoicesText, (*) => "the prompts to choose"]], _GPR_PromptsBody)
}
_GPR_PromptsBody() {
	global _WS_BUILTIN_PAIRS
	for Action, Key in Map(
			"run_program", "param_program",
			"run_command", "param_command_windows",
			"open_path", "param_path",
			"run_workflow", "param_workflow",
			"menu_command", "param_menu_item",
			"search_web", "param_search_url",
			"open_url", "param_link",
			"open_app", "param_app")
		AssertEqual(_GPR_Text("dialog.gestures." . Key), GestureActionParameterPrompt(Action), Action)
	for Action, Entry in Map(
			"wrap_selection", ["param_wrap_pair", WrapPairDescribe(_WS_BUILTIN_PAIRS)],
			"send_text", ["param_text", SendKeysVocabulary()["text_max_code_points"]],
			"send_key", ["param_key", SendKeysDescribeKeys()],
			"send_shortcut", ["param_shortcut", SendKeysDescribeKeys()],
			"llm_prompt_prediction", ["param_llm_prompt", "the prompts to choose"],
			"llm_screen_full", ["param_llm_vision", LLM_Vision_BackendChoicesText()],
			"llm_translate_selection", ["param_llm_language", LLM_Translate_Config()["max_language_bytes"]]) {
		Template := _GPR_Text("dialog.gestures." . Entry[1])
		AssertContains(Template, "{1}", Entry[1] . " has a place for its choices")
		AssertEqual(StrReplace(Template, "{1}", Entry[2]), GestureActionParameterPrompt(Action), Action)
	}
}
Test("parameters: every kind asks its own question, with its choices listed (gesture-parameter-prompts)",
	_GPR_Prompts)
