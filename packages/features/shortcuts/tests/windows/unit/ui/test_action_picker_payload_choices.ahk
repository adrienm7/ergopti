; tests/unit/shortcuts/ui/test_action_picker_payload_choices.ahk

; ==============================================================================
; MODULE: Action Picker Choice Data Tests
; DESCRIPTION:
; The parameter editors' texts and choice lists, the discovered programs, and
; the locale and address the page is loaded with.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPS_Strings(F) {
	Data := JsonParse(_ActPickWeb_ParameterStringsJson())
	for Field, Key in Map("save", "button.save", "back", "dialog.action_picker.back",
			"captureKey", "dialog.action_picker.capture_key", "captureShortcut", "dialog.action_picker.capture_shortcut",
			"promptLabel", "dialog.action_picker.prompt_label", "countLabel", "dialog.action_picker.count_label",
			"countDefault", "dialog.action_picker.count_default",
			"visionProviderLabel", "dialog.action_picker.vision_provider_label",
			"visionModelLabel", "dialog.action_picker.vision_model_label",
			"visionModelDefault", "dialog.action_picker.vision_model_default",
			"visionModelRequired", "dialog.action_picker.vision_model_required",
			"languageLabel", "dialog.action_picker.language_label",
			"programExecutableLabel", "dialog.action_picker.program_executable",
			"programArgumentsLabel", "dialog.action_picker.program_arguments",
			"programAddLabel", "dialog.action_picker.program_add_argument",
			"programRemoveLabel", "dialog.action_picker.program_remove_argument") {
		AssertTrue(t(Key) != "" && t(Key) != Key, "the locale holds " . Key)
		AssertEqual(t(Key), Data[Field], Field)
	}
	AssertEqual(18, Data.Count)
	Prompts := Data["prompts"], Errors := Data["errors"]
	for Kind, Action in Map("text", "send_text", "key", "send_key", "shortcut", "send_shortcut",
			"llm_prompt", "llm_prompt_prediction", "llm_vision", "llm_screen_region",
			"llm_language", "llm_translate_selection")
		AssertEqual(GestureActionParameterPrompt(Action), Prompts[Kind], "prompt of " . Kind)
	AssertEqual(t("dialog.gestures.param_program"), Prompts["program"])
	AssertEqual(7, Prompts.Count)
	for Kind in ["text", "key", "shortcut"]
		AssertEqual(GestureSendKeysErrorText(Kind), Errors[Kind], "refusal of " . Kind)
	for Kind in ["llm_prompt", "llm_vision", "llm_language", "program"]
		AssertEqual(t("dialog.gestures.param_err_" . Kind), Errors[Kind], "refusal of " . Kind)
	AssertEqual(7, Errors.Count)
}
Test("action picker choices: each parameter editor gets its texts (action-picker-ui-choices)",
	(*) => TAPW_With(TAPW_Scope(), _TAPS_Strings))

_TAPS_Same(Json, Choices, Fields) {
	Data := JsonParse(Json)
	AssertTrue(Choices.Length > 1, "several choices exercise the separators")
	AssertEqual(Choices.Length, Data.Length)
	for Index, Choice in Choices {
		AssertEqual(Fields.Length, Data[Index].Count)
		for Field in Fields
			AssertEqual(Choice[Field], Data[Index][Field], Field . " " . Index)
	}
}

_TAPS_Lists(F) {
	_TAPS_Same(_ActPickWeb_PromptChoicesJson(), LLM_Menu_PromptChoices(), ["value", "label"])
	_TAPS_Same(_ActPickWeb_VisionChoicesJson(), LLM_Vision_BackendChoices(), ["value", "label", "defaultModel"])
	_TAPS_Same(_ActPickWeb_LanguageChoicesJson(), LLM_Translate_ShippedChoices(), ["value", "label"])
}
Test("action picker choices: prompts, vision backends and languages (action-picker-ui-choices)",
	(*) => TAPW_With(TAPW_Scope(), _TAPS_Lists))

_TAPS_Count(F) {
	global _LLM_Menu
	_LLM_Menu["n_predictions"] := 5
	AssertEqual("5", _ActPickWeb_DefaultCount())
	_LLM_Menu["n_predictions"] := "07"
	AssertEqual("7", _ActPickWeb_DefaultCount(), "a stored text of digits is a number")
	for Bad in ["many", 2.5] {
		_LLM_Menu["n_predictions"] := Bad
		Message := ""
		try _ActPickWeb_DefaultCount()
		catch TypeError as Failure
			Message := Failure.Message
		AssertEqual("The AI menu's prediction count must be an integer, got " . Type(Bad) . ".", Message)
	}
}
Test("action picker choices: the menu's prediction count (action-picker-ui-choices)",
	(*) => TAPW_With(TAPW_Scope(), _TAPS_Count))

_TAPS_Programs(F) {
	global _ActPickWeb_ProgramPacket
	_ActPickWeb_ProgramPacket := Map("unavailable", true, "choices", [])
	AssertEqual('{"unavailable":true}', _ActPickWeb_ProgramPacketJson())
	for Truncated in [true, false] {
		_ActPickWeb_ProgramPacket := Map("unavailable", false, "truncated", Truncated,
			"choices", [Map("key", "1:1", "provider", "python", "label", 'a "b".py'),
				Map("key", "1:2", "provider", "powershell", "label", "c.ps1")],
			"providers", [Map("id", "python", "available", true), Map("id", "powershell", "available", false)])
		Json := _ActPickWeb_ProgramPacketJson()
		AssertContains(Json, '"truncated":' . (Truncated ? "true" : "false") . "}")
		AssertContains(Json, '{"id":"python","available":true},{"id":"powershell","available":false}')
		Data := JsonParse(Json)
		AssertEqual(3, Data.Count)
		AssertEqual(2, Data["choices"].Length)
		AssertEqual("1:1", Data["choices"][1]["key"])
		AssertEqual("python", Data["choices"][1]["provider"])
		AssertEqual('a "b".py', Data["choices"][1]["label"])
		AssertEqual("1:2", Data["choices"][2]["key"])
		AssertEqual("powershell", Data["choices"][2]["provider"])
		AssertEqual("c.ps1", Data["choices"][2]["label"])
	}
}
Test("action picker choices: the discovered programs (action-picker-ui-choices)",
	(*) => TAPW_With(TAPW_Scope(), _TAPS_Programs))

_TAPS_Page(F) {
	global _I18nLocale
	Had := IsSet(_I18nLocale)
	Saved := Had ? _I18nLocale : ""
	Prefix := "window.__i18n_base='https://ergopti.actionpicker/core/i18n/data/locales/';window._i18n_locale='"
	try {
		for Locale in ["fr", "de"] {
			_I18nLocale := Locale
			AssertEqual(Prefix . Locale . "';" . ReadingPrefs_SeedScript(), _ActPickWeb_I18nSeed())
		}
		_I18nLocale := unset
		AssertEqual(Prefix . "en';" . ReadingPrefs_SeedScript(), _ActPickWeb_I18nSeed(), "English before a choice")
	} finally _I18nLocale := Had ? Saved : unset
	Before := A_TickCount
	Url := _ActPickWeb_HtmlUrl()
	Head := "https://ergopti.actionpicker/ui/action_picker/index.html?cb="
	AssertEqual(Head, SubStr(Url, 1, StrLen(Head)))
	Stamp := Integer(SubStr(Url, StrLen(Head) + 1))
	AssertTrue(Stamp >= Before && Stamp <= A_TickCount, "each launch asks for a fresh document")
}
Test("action picker choices: the locale and address of the page (action-picker-ui-choices)",
	(*) => TAPW_With(TAPW_Scope(), _TAPS_Page))
