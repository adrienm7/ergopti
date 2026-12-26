; tests/unit/ai/ui_mutation/test_persist_codec.ahk

; ==============================================================================
; MODULE: AI Menu Persistence Mutation Tests: Codecs
; DESCRIPTION:
; Modifier and INI array codecs, the persisted field groups, the validated
; option writer, its log lines and the app-profile override restore of persist.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; Deep, type-strict comparison: the key set, the order and every leaf value.
_Persist_Same(Expected, Actual, Path := "value") {
	AssertEqual(Type(Expected), Type(Actual), Path . " type")
	if Expected is Map {
		AssertEqual(Expected.Count, Actual.Count, Path . " key count")
		for Key, Item in Expected {
			AssertTrue(Actual.Has(Key), Path . " lacks " . Key)
			_Persist_Same(Item, Actual[Key], Path . "." . Key)
		}
	} else if Expected is Array {
		AssertEqual(Expected.Length, Actual.Length, Path . " length")
		for Index, Item in Expected
			_Persist_Same(Item, Actual[Index], Path . "[" . Index . "]")
	} else
		AssertEqual(Expected, Actual, Path)
}

; Runs Body and returns the ERROR and INFO lines persist.ahk logged during it,
; without their timestamp. The logger's suppression layers are held open.
_Persist_Logs(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_INFO_ENABLED, _LOGGER_ERROR_ENABLED
	Saved := [_LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_ERROR_ENABLED]
	Lines := []
	try {
		_LOGGER_REPEAT_ENABLED := false, _LOGGER_INFO_ENABLED := true, _LOGGER_ERROR_ENABLED := true
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink(_Persist_Collect.Bind(Lines))
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved[1], _LOGGER_REPEAT_ENABLED := Saved[2]
		_LOGGER_INFO_ENABLED := Saved[3], _LOGGER_ERROR_ENABLED := Saved[4]
		_LOGGER_DEDUP_KEY := ""
	}
	return Lines
}

_Persist_Collect(Lines, Line) {
	if RegExMatch(Line, "\[(ERROR|INFO)\] \[LLM\] .*$", &Found)
		Lines.Push(Found[0])
}

_Persist_InvalidShapeLine(Key) =>
	"[ERROR] [LLM] Persisted option '" . Key . "' has an invalid type, shape, or value; keeping the validated default."

_Persist_InvalidValueLine(Key, Shown) =>
	"[ERROR] [LLM] Persisted option '" . Key . "' has invalid value '" . Shown . "'; keeping the validated default."






; ============================================
; ============================================
; ======= 2/ Modifier and array codecs =======
; ============================================
; ============================================

_Persist_ModifiersToArray() {
	_Persist_Same(["ctrl", "shift"], _LLM_Menu_ModifiersStringToArray("shift+ctrl"))
	_Persist_Same(["ctrl", "shift"], _LLM_Menu_ModifiersStringToArray("Shift,Control"))
	_Persist_Same(["alt"], _LLM_Menu_ModifiersStringToArray("alt"))
	_Persist_Same([], _LLM_Menu_ModifiersStringToArray(""))
	_Persist_Same([], _LLM_Menu_ModifiersStringToArray("  "))
	AssertEqual(false, _LLM_Menu_ModifiersStringToArray("hyper"))
	AssertEqual(false, _LLM_Menu_ModifiersStringToArray(7))
	AssertEqual(false, _LLM_Menu_ModifiersStringToArray(["alt"]))
}
Test("persist codec: modifier text splits into its canonical parts", _Persist_ModifiersToArray)

_Persist_ModifiersToString() {
	AssertEqual("ctrl+shift", _LLM_Menu_ModifiersArrayToString(["Shift", "control"]))
	AssertEqual("ctrl+alt+shift", _LLM_Menu_ModifiersArrayToString(["shift", "alt", "ctrl"]))
	AssertEqual("alt", _LLM_Menu_ModifiersArrayToString(["alt"]))
	AssertEqual("", _LLM_Menu_ModifiersArrayToString([]))
	AssertEqual(false, _LLM_Menu_ModifiersArrayToString(["hyper"]))
	AssertEqual(false, _LLM_Menu_ModifiersArrayToString([["alt"]]))
	AssertEqual(false, _LLM_Menu_ModifiersArrayToString("alt"))
}
Test("persist codec: a modifier array joins in canonical order", _Persist_ModifiersToString)

_Persist_CoerceArray() {
	_Persist_Same(["a.exe", "B"], _LLM_Menu_CoerceIniArray([" a.exe ", "B", "a.exe"]))
	AssertEqual(false, _LLM_Menu_CoerceIniArray([1]))
	AssertEqual(false, _LLM_Menu_CoerceIniArray(1))
	AssertEqual(false, _LLM_Menu_CoerceIniArray(Map()))
	for Empty in ["_", "", "   ", "[]", "  []  ", "[ , ]"]
		_Persist_Same([], _LLM_Menu_CoerceIniArray(Empty), "<" . Empty . ">")
	_Persist_Same(["a", "b c"], _LLM_Menu_CoerceIniArray('[a, "b c"]'))
	_Persist_Same(["a", "b"], _LLM_Menu_CoerceIniArray('  [ "a" ,,b,a ]  '))
	_Persist_Same(["x"], _LLM_Menu_CoerceIniArray("[x]"))
	_Persist_Same(["solo"], _LLM_Menu_CoerceIniArray("  solo  "))
	_Persist_Same(["a,b"], _LLM_Menu_CoerceIniArray("a,b"))
	_Persist_Same(["[abc"], _LLM_Menu_CoerceIniArray("[abc"))
	_Persist_Same(["abc]"], _LLM_Menu_CoerceIniArray("abc]"))
	_Persist_Same(["["], _LLM_Menu_CoerceIniArray("["))
}
Test("persist codec: every stored array spelling is coerced", _Persist_CoerceArray)






; ========================================================
; ========================================================
; ======= 3/ Field groups and the validated writer =======
; ========================================================
; ========================================================

_Persist_FieldGroups() {
	_Persist_Same([
		["model", "profile_id", "temperature", "nav_modifiers", "val_modifiers", "backend",
			"api_entry_id", "agent_system1", "agent_system2", "agent_mode", "while_hotstring_tooltip"],
		["n_predictions", "min_words", "max_words", "debounce_ms", "min_request_interval_ms",
			"ctx_chars", "pred_indent", "ollama_port"],
		["enabled", "instant_on_word_end", "after_hotstring", "reset_on_nav", "disable_url_bars",
			"disable_password_fields", "show_info_bar", "streaming", "show_all_at_once",
			"auto_raise_temp", "auto_profile_for_model", "onboarding_seen", "inline_autotype"],
		["user_profiles", "disabled_apps", "agent_disabled_apps"],
		["app_profile_overrides"]
	], _LLM_Menu_PersistedFieldGroups())
	AssertEqual("", _LLM_Menu_DefaultApiEntryId())
}
Test("persist codec: the persisted field groups and the neutral API id", _Persist_FieldGroups)

_Persist_LogInvalid() {
	_Persist_Same([_Persist_InvalidValueLine("k.s", "text")],
		_Persist_Logs(() => _LLM_Menu_LogInvalidPersistedOption("k.s", "text")))
	_Persist_Same([_Persist_InvalidValueLine("k.i", "42")],
		_Persist_Logs(() => _LLM_Menu_LogInvalidPersistedOption("k.i", 42)))
	_Persist_Same([_Persist_InvalidValueLine("k.f", "2.5")],
		_Persist_Logs(() => _LLM_Menu_LogInvalidPersistedOption("k.f", 2.5)))
	_Persist_Same([_Persist_InvalidValueLine("k.a", "<Array>")],
		_Persist_Logs(() => _LLM_Menu_LogInvalidPersistedOption("k.a", [1])))
	_Persist_Same([_Persist_InvalidValueLine("k.m", "<Map>")],
		_Persist_Logs(() => _LLM_Menu_LogInvalidPersistedOption("k.m", Map())))
	_Persist_Same([_Persist_InvalidShapeLine("k.u")],
		_Persist_Logs(() => _LLM_Menu_LogInvalidPersistedOption("k.u")))
}
Test("persist codec: a refused option is logged with its displayable value", _Persist_LogInvalid)

_Persist_PutValidated() {
	Opts := Map(), Results := []
	Lines := _Persist_Logs(() => Results.Push(
		_LLM_Menu_PutValidatedPersistedOption(Opts, "enabled", 1, "llm.enabled")))
	_Persist_Same([], Lines)
	AssertTrue(Results[1])
	_Persist_Same(Map("enabled", true), Opts)

	Opts := Map(), Results := []
	Lines := _Persist_Logs(() => Results.Push(
		_LLM_Menu_PutValidatedPersistedOption(Opts, "enabled", 2, "llm.source")))
	AssertFalse(Results[1])
	_Persist_Same(Map(), Opts)
	_Persist_Same([_Persist_InvalidValueLine("llm.source", "2")], Lines)

	Lines := _Persist_Logs(() => _LLM_Menu_PutValidatedPersistedOption(Opts, "enabled", "no"))
	_Persist_Same([_Persist_InvalidValueLine("enabled", "no")], Lines)
	_Persist_Same(Map(), Opts)
}
Test("persist codec: only a normalized value reaches the options", _Persist_PutValidated)






; ===============================================
; ===============================================
; ======= 4/ App-profile override restore =======
; ===============================================
; ===============================================

_Persist_LoadOverrides(Opts, Cache, Results) {
	Results.Push(_LLM_Menu_LoadAppProfileOverridesFromCache(Opts, Cache))
}

_Persist_Overrides() {
	Payload := _LLM_Menu_SerializeAppProfileOverrides(Map("notepad", "basic"))
	Cases := [
		[Map(), true, Map(), []],
		[Map("llm", Map("app_profile_overrides", "_")), true, Map(), []],
		[Map("llm", Map("app_profile_overrides", "")), true, Map(), []],
		[Map("llm", Map("app_profile_overrides", Payload)), true,
			Map("app_profile_overrides", Map("notepad", "basic")), []],
		[Map("llm", Map("app_profile_overrides", "notepad=basic")), false, Map(),
			["[ERROR] [LLM] Persisted app-profile overrides are malformed; refusing partial restore."]],
		[Map("llm", Map("app_profile_overrides", 5)), false, Map(),
			["[ERROR] [LLM] Persisted app-profile overrides have the wrong type; refusing restore."]]
	]
	for Row in Cases {
		Opts := Map(), Results := []
		Lines := _Persist_Logs(_Persist_LoadOverrides.Bind(Opts, Row[1], Results))
		AssertEqual(Row[2], Results[1], "case " . A_Index . " result")
		_Persist_Same(Row[3], Opts, "case " . A_Index . " options")
		_Persist_Same(Row[4], Lines, "case " . A_Index . " log")
	}
}
Test("persist codec: app-profile overrides restore whole or not at all", _Persist_Overrides)

_Persist_OverridesBadArguments() {
	Opts := Map(), Results := []
	Lines := _Persist_Logs(_Persist_LoadOverrides.Bind(Opts, "not a cache", Results))
	Lines2 := _Persist_Logs(_Persist_LoadOverrides.Bind("not options", Map(), Results))
	_Persist_Same([false, false], Results)
	_Persist_Same(Map(), Opts)
	_Persist_Same([], Lines)
	_Persist_Same([], Lines2)
}
Test("persist codec: the override restore refuses non-Map arguments silently", _Persist_OverridesBadArguments)
