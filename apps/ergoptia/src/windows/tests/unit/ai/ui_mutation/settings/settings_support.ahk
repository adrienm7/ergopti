; tests/unit/ai/ui_mutation/settings_support.ahk

; ==============================================================================
; MODULE: AI Settings Mutation Fixtures
; DESCRIPTION:
; Shared seams of the settings mutation tests: replaced functions, a captured
; logger and a menu state that are restored on every exit.
; ==============================================================================

#Requires AutoHotkey v2.0


; Runs Body with each function's call replaced, then puts every one back.
; @param {Array} Pairs Alternating function and replacement; a replacement
;     receives the replaced function first.
_SET_Stubs(Pairs, Body) {
	Done := []
	try {
		Index := 1
		while (Index < Pairs.Length) {
			Pairs[Index].DefineProp("Call", { Call: Pairs[Index + 1] })
			Done.Push(Pairs[Index])
			Index += 2
		}
		Body.Call()
	} finally {
		for Fn in Done
			Fn.DeleteProp("Call")
	}
}

; Runs Body(Lines) with every log line captured.
_SET_WithLog(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED
	SavedSink := _LOGGER_TEST_SINK
	SavedInfo := _LOGGER_INFO_ENABLED
	Lines := []
	try {
		_LOGGER_INFO_ENABLED := true
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call(Lines)
	} finally {
		_LOGGER_TEST_SINK := SavedSink
		_LOGGER_INFO_ENABLED := SavedInfo
	}
}

; How many captured lines carry Needle.
_SET_Lines(Lines, Needle) {
	Count := 0
	for Line in Lines
		if InStr(Line, Needle)
			Count += 1
	return Count
}

; A menu state whose every value differs from the shared defaults below.
_SET_Menu() {
	return Map(
		"enabled", true, "backend", "ollama", "model", "local-a", "profile_id", "mine",
		"n_predictions", 3, "ctx_chars", 800, "min_words", 4, "max_words", 20,
		"temperature", "0.50", "debounce_ms", 700, "min_request_interval_ms", 450,
		"disabled_apps", [], "pred_indent", 2, "show_all_at_once", false,
		"streaming", true, "show_info_bar", true, "inline_autotype", false,
		"auto_raise_temp", false, "reset_on_nav", true, "instant_on_word_end", true,
		"after_hotstring", false, "disable_url_bars", true, "disable_password_fields", false,
		"nav_modifiers", "", "val_modifiers", "alt",
		"user_profiles", [Map("id", "mine", "label", "Mine", "system_single", "Complete this",
			"system_multi", "", "batch", false)])
}

_SET_Defaults() {
	return Map("llm_debounce_ms", 500, "llm_min_request_interval_ms", 300,
		"llm_num_predictions", 5, "llm_context_length", 600, "llm_min_words", 2,
		"llm_max_words", 12, "llm_temperature", 0.3, "llm_pred_indent", 1,
		"llm_ollama_owned_port", 11500, "llm_ollama_port", 11434,
		"llm_val_modifiers", "alt", "llm_test_prediction_temperature", 0.9)
}

; Runs Body(Menu) with a private menu state and private shared defaults.
_SET_WithMenu(Body) {
	global _LLM_Menu, LLM_Defaults
	HadDefaults := IsSet(LLM_Defaults)
	SavedDefaults := HadDefaults ? LLM_Defaults : 0
	SavedMenu := _LLM_Menu
	SavedSuspend := A_IsSuspended
	try {
		Suspend(false)
		_LLM_Menu := _SET_Menu()
		LLM_Defaults := _SET_Defaults()
		Body.Call(_LLM_Menu)
	} finally {
		Suspend(SavedSuspend)
		_LLM_Menu := SavedMenu
		LLM_Defaults := HadDefaults ? SavedDefaults : unset
	}
}

; A recording stand-in for the configuration transaction.
_SET_Commit(Log, Self, Context, MutateFn, ApplyFn := 0, Rest*) {
	Log.Push({ Context: Context, Mutate: MutateFn, Apply: ApplyFn, Rest: Rest })
	return "committed"
}

; Applies a recorded mutation to a copy of the menu and returns the copy.
_SET_Mutated(Call, Menu_) {
	Candidate := Menu_.Clone()
	AssertEqual(true, Call.Mutate.Call(Candidate), "the recorded mutation applies")
	return Candidate
}

; The translation of Key filled with the value a row shows.
_SET_Caption(Key, Value) {
	Text := t(Key)
	AssertTrue(InStr(Text, "%s") > 0, "the label takes a value: " . Key)
	return StrReplace(Text, "%s", Value)
}
