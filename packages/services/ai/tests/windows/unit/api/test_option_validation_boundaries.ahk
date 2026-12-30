; packages/services/ai/tests/windows/unit/api/test_option_validation_boundaries.ahk

; ==============================================================================
; MODULE: AI Option Validation Boundaries
; DESCRIPTION:
; Calls ai/engine/api/option_validation.ahk at every admission budget and type
; edge: what a config file, a menu or the engine may publish as an option, and
; the exact value the accepted ones become.
;
; ROOT CAUSE ENCODED:
; These validators are the only gate between a hand-edited config.toml and the
; running engine: one budget or type read too widely boots on a value no code
; downstream can handle, one too narrowly drops the user's setting.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A string of exactly Length characters.
_LOVB_Text(Length, Char := "a") {
	Text := Char
	while StrLen(Text) < Length
		Text .= Text
	return SubStr(Text, 1, Length)
}

; An array of Count distinct short strings.
_LOVB_Items(Count) {
	Items := []
	loop Count
		Items.Push("i" . A_Index)
	return Items
}

; A map of Count distinct keys, with the given members added.
_LOVB_Fields(Count, Extra*) {
	Out := Map(Extra*)
	while Out.Count < Count
		Out["k" . Out.Count] := 1
	return Out
}

_LOVB_Join(Items) {
	Out := ""
	for Item in Items
		Out .= (A_Index == 1 ? "" : ",") . Item
	return Out
}

; "refused", or the accepted value as Type:value.
_LOVB_Try(Key, Value) {
	Normalized := "stale"
	if !LLM_Option_TryNormalize(Key, Value, &Normalized)
		return "refused"
	return Type(Normalized) . ":" . (IsObject(Normalized) ? "" : Normalized)
}





; =====================================
; =====================================
; ======= 2/ Strings and arrays =======
; =====================================
; =====================================

_LOVB_StringBudget() {
	Total := 1048576 - 3
	AssertEqual(1, _LLM_Option_TryConsumeString("abc", &Total))
	AssertEqual(1048576, Total, "the last characters of the budget are admitted")
	AssertEqual(1, _LLM_Option_TryConsumeString("", &Total))
	AssertEqual(0, _LLM_Option_TryConsumeString("a", &Total))
	AssertEqual(1048576, Total, "a refusal consumes nothing")
	Total := 0
	AssertEqual(1, _LLM_Option_TryConsumeString(_LOVB_Text(65536), &Total))
	AssertEqual(65536, Total)
	AssertEqual(0, _LLM_Option_TryConsumeString(_LOVB_Text(65537), &Total))
	AssertEqual(0, _LLM_Option_TryConsumeString("", &Total, false))
	AssertEqual(1, _LLM_Option_TryConsumeString("a", &Total, false))
	AssertEqual(0, _LLM_Option_TryConsumeString(5, &Total))
}
Test("LLM options: one string and the whole record have a budget", _LOVB_StringBudget)

_LOVB_StringArrays() {
	Out := LLM_Option_NormalizeStringArray([" B ", "a", "b", "a`t"])
	AssertEqual("B,a,b", _LOVB_Join(Out), "trimmed, deduplicated, case kept")
	AssertEqual("b,a", _LOVB_Join(LLM_Option_NormalizeStringArray([" B ", "a", "b"], true)))
	AssertEqual(0, LLM_Option_NormalizeStringArray([]).Length)
	for Bad in ["a", Map(), [1], ["a", "  "], [""], [_LOVB_Text(65537)]]
		AssertEqual(0, LLM_Option_NormalizeStringArray(Bad), "row " . A_Index)
	AssertEqual(512, LLM_Option_NormalizeStringArray(_LOVB_Items(512)).Length)
	AssertEqual(0, LLM_Option_NormalizeStringArray(_LOVB_Items(513)))
	Big := []
	loop 16
		Big.Push(_LOVB_Text(65536))
	AssertEqual(1, LLM_Option_NormalizeStringArray(Big).Length, "exactly the whole budget")
	Big.Push("b")
	AssertEqual(0, LLM_Option_NormalizeStringArray(Big))
}
Test("LLM options: a string array is normalized or refused whole", _LOVB_StringArrays)

_LOVB_Modifiers() {
	AssertEqual("ctrl,shift", _LOVB_Join(LLM_Option_NormalizeModifierArray(["Shift", "control"])))
	AssertEqual(0, LLM_Option_NormalizeModifierArray([]).Length)
	for Bad in ["ctrl", ["ctrl", 1], ["hyper"], ["a"]]
		AssertEqual(0, LLM_Option_NormalizeModifierArray(Bad), "row " . A_Index)
	for Row in [["", ""], ["  ", ""], ["CTRL", "ctrl"], [" shift , ctrl ", "ctrl+shift"],
		["shift+alt+ctrl", "ctrl+alt+shift"], ["ctrl+control", "ctrl"]]
		AssertEqual(Row[2], LLM_Option_NormalizeModifierString(Row[1]), "row " . A_Index)
	for Bad in [5, "ctrl+", "ctrl+a", "+", _LOVB_Text(65537, " ")]
		AssertEqual(0, LLM_Option_NormalizeModifierString(Bad), "row " . A_Index)
}
Test("LLM options: modifiers are spelled in one canonical order", _LOVB_Modifiers)

; The settings are read at boot, possibly before the chord grammar.
_LOVB_ModifiersBeforeGrammar() {
	global CHORD_SEPARATOR
	Saved := CHORD_SEPARATOR
	try {
		CHORD_SEPARATOR := unset
		for Empty in ["", "  "]
			AssertEqual("", LLM_Option_NormalizeModifierString(Empty), "row " . A_Index)
	} finally CHORD_SEPARATOR := Saved
}
Test("LLM options: no modifier is a choice even before the chord grammar loads", _LOVB_ModifiersBeforeGrammar)





; =======================================
; =======================================
; ======= 3/ Port and temperature =======
; =======================================
; =======================================

_LOVB_WithDefaults(Defaults, Body) {
	global LLM_Defaults
	HadDefaults := IsSet(LLM_Defaults)
	Saved := HadDefaults ? LLM_Defaults : 0
	try {
		LLM_Defaults := Defaults
		Body.Call()
	} finally {
		LLM_Defaults := HadDefaults ? Saved : unset
	}
}

_LOVB_PortDomain() {
	AssertEqual(1, LLM_Option_IsStockOllamaPort(2000))
	AssertEqual(0, LLM_Option_IsStockOllamaPort(2001))
	for Row in [[1024, "1024"], [65535, "65535"], ["1999", "1999"]] {
		Port := "stale"
		AssertEqual(1, LLM_Option_TryNormalizeOllamaPort(Row[1], &Port), "row " . A_Index)
		AssertEqual(Row[2], String(Port))
		AssertEqual("Integer", Type(Port))
	}
	for Bad in [1023, 65536, 2000, "2000", "a", "", 1024.5, 3000.0, Map()] {
		Port := "stale"
		AssertEqual(0, LLM_Option_TryNormalizeOllamaPort(Bad, &Port), "row " . A_Index)
		AssertEqual(0, Port, "a refusal publishes no port")
	}
	AssertEqual("Integer:1025", _LOVB_Try("ollama_port", 1025))
	AssertEqual("refused", _LOVB_Try("ollama_port", 2000))
}
Test("LLM options: the port is in range and never the stock one",
	_LOVB_WithDefaults.Bind(Map("llm_ollama_port", 2000), _LOVB_PortDomain))

_LOVB_StockUnknown() {
	AssertEqual(0, LLM_Option_IsStockOllamaPort(2000))
}
_LOVB_StockUnloaded() {
	for Defaults in [Map(), ""]
		_LOVB_WithDefaults(Defaults, _LOVB_StockUnknown)
}
Test("LLM options: no port is stock while the defaults do not name one", _LOVB_StockUnloaded)

_LOVB_Temperature() {
	for Row in [["0", "0.00"], ["1", "1.00"], ["0.5", "0.50"], ["1.25", "1.25"], ["1.30", "1.30"], [0, "0.00"],
		[1, "1.00"], [1.3, "1.30"], [0.1 + 0.2, "0.30"], [0.50000000001, "0.50"]] {
		Text := "stale"
		AssertEqual(1, LLM_Option_TryNormalizeTemperature(Row[1], &Text), "row " . A_Index)
		AssertEqual(Row[2], Text, "row " . A_Index)
	}
	for Bad in ["", "1.234", "01", "00", " 1", "1 ", "+1", "1.", ".5", "3", "2", "1.31", "1e0", "0x1", "1,5",
		-0.1, 1.31, 2, 0.123, 0.500000001, Map(), []] {
		Text := "stale"
		AssertEqual(0, LLM_Option_TryNormalizeTemperature(Bad, &Text), "row " . A_Index)
		AssertEqual(0, Text, "a refusal publishes no temperature")
	}
	AssertEqual("String:0.70", _LOVB_Try("temperature", "0.7"))
	AssertEqual("refused", _LOVB_Try("temperature", 5))
}
Test("LLM options: a temperature is at most two decimals within its range", _LOVB_Temperature)





; ====================================
; ====================================
; ======= 4/ The option schema =======
; ====================================
; ====================================

_LOVB_StringKeys() {
	for Key in ["model", "profile_id", "language", "backend", "api_entry_id", "agent_system1", "agent_system2"] {
		AssertEqual("String:v", _LOVB_Try(Key, "v"), Key)
		AssertEqual("String:", _LOVB_Try(Key, ""), Key)
		AssertEqual("refused", _LOVB_Try(Key, 1), Key)
		AssertEqual("refused", _LOVB_Try(Key, _LOVB_Text(65537)), Key)
	}
	AssertEqual("refused", _LOVB_Try("unknown_option", "v"), "an unknown option fails closed")
}
Test("LLM options: a text option is stored as given", _LOVB_StringKeys)

_LOVB_IntegerKeys() {
	for Row in [["n_predictions", 1, 10], ["min_words", 1, 20], ["max_words", 0, 10000],
		["min_request_interval_ms", 0, 10000], ["ctx_chars", 80, 4000], ["debounce_ms", 50, 10000]] {
		Key := Row[1]
		AssertEqual("Integer:" . Row[2], _LOVB_Try(Key, Row[2]), Key)
		AssertEqual("Integer:" . Row[3], _LOVB_Try(Key, Row[3] + 0.0), Key)
		for Bad in [Row[2] - 1 - (Key == "debounce_ms"), Row[3] + 1, Row[2] + 0.5, "" . Row[2], []]
			AssertEqual("refused", _LOVB_Try(Key, Bad), Key . " row " . A_Index)
	}
	AssertEqual("Integer:-1", _LOVB_Try("debounce_ms", -1), "never")
}
Test("LLM options: a whole number stays within its declared range", _LOVB_IntegerKeys)

_LOVB_Booleans() {
	for Key in ["enabled", "auto_profile_for_model", "instant_on_word_end", "after_hotstring", "reset_on_nav",
		"disable_url_bars", "disable_password_fields", "show_info_bar", "streaming", "show_all_at_once",
		"auto_raise_temp", "onboarding_seen", "inline_autotype"] {
		AssertEqual("Integer:0", _LOVB_Try(Key, 0), Key)
		AssertEqual("Integer:1", _LOVB_Try(Key, 1), Key)
		for Bad in [2, -1, "1", 1.0]
			AssertEqual("refused", _LOVB_Try(Key, Bad), Key . " <" . Bad . ">")
	}
}
Test("LLM options: a switch takes 0 or 1 only", _LOVB_Booleans)

_LOVB_Lists() {
	for Key in ["nav_modifiers", "val_modifiers"] {
		AssertEqual("String:ctrl+alt", _LOVB_Try(Key, "alt,ctrl"), Key)
		AssertEqual("refused", _LOVB_Try(Key, "a"), Key)
	}
	for Key in ["disabled_apps", "agent_disabled_apps"] {
		Out := "stale"
		AssertEqual(1, LLM_Option_TryNormalize(Key, ["A", "a"], &Out), Key)
		AssertEqual("a", _LOVB_Join(Out), Key)
		AssertEqual("refused", _LOVB_Try(Key, "a"), Key)
	}
	for Value in [-7, 0, 7]
		AssertEqual("Integer:" . Value, _LOVB_Try("pred_indent", Value + 0.0))
	for Bad in [-8, 8, 0.5, "0", []]
		AssertEqual("refused", _LOVB_Try("pred_indent", Bad), "indent row " . A_Index)
	for Mode in ["off", "action", "auto"]
		AssertEqual("String:" . Mode, _LOVB_Try("agent_mode", Mode))
	for Bad in ["Off", "", 1, "always"]
		AssertEqual("refused", _LOVB_Try("agent_mode", Bad), "<" . Bad . ">")
	for Mode in ["wait", "both"]
		AssertEqual("String:" . Mode, _LOVB_Try("while_hotstring_tooltip", Mode))
	for Bad in ["Wait", "", 1]
		AssertEqual("refused", _LOVB_Try("while_hotstring_tooltip", Bad), "<" . Bad . ">")
	AssertEqual("String:both", _LOVB_Try("while_hotstring_tooltip", LLM_HOTSTRING_TOOLTIP_SHOW_BOTH),
		"the value the engine shows both on is one the option accepts")
}
Test("LLM options: modifiers, applications, offsets and choices", _LOVB_Lists)

_LOVB_Records() {
	for Row in [["user_profiles", [Map("id", "a")], "Array:"], ["user_profiles", [Map()], "refused"],
		["api_entries", [Map("Id", "a")], "Array:"], ["api_entries", [Map()], "refused"],
		["app_profile_overrides", Map("a", "raw"), "Map:"], ["app_profile_overrides", [], "refused"]]
		AssertEqual(Row[3], _LOVB_Try(Row[1], Row[2]), "row " . A_Index)
}
Test("LLM options: record options go through their own validators", _LOVB_Records)

_LOVB_DebouncePeriod() {
	AssertEqual(-50, LLM_Option_DebounceTimerPeriod(50))
	AssertEqual(-700, LLM_Option_DebounceTimerPeriod(700.0))
	for Bad in [-1, 49, 10001, "500"] {
		Reason := "(accepted)"
		try LLM_Option_DebounceTimerPeriod(Bad)
		catch ValueError as Refusal
			Reason := Refusal.Message
		AssertEqual("Invalid LLM debounce delay.", Reason, "<" . Bad . ">")
	}
}
Test("LLM options: a debounce delay becomes a one-shot timer period", _LOVB_DebouncePeriod)

_LOVB_ConfigBooleans() {
	for Row in [[0, 0], [1, 1], ["1", 1], [" TRUE ", 1], ["true", 1], ["0", 0], ["False", 0]] {
		Value := "stale"
		AssertEqual(1, LLM_Option_TryParseConfigBoolean(Row[1], &Value), "row " . A_Index)
		AssertEqual(Row[2], Value, "row " . A_Index)
	}
	for Bad in [2, -1, 1.0, "", "yes", "2", [], Map()] {
		Value := "stale"
		AssertEqual(0, LLM_Option_TryParseConfigBoolean(Bad, &Value), "row " . A_Index)
		AssertEqual(0, Value, "a refusal publishes false")
	}
}
Test("LLM options: a persisted switch reads 0, 1, true or false", _LOVB_ConfigBooleans)

_LOVB_ProfilePowerBounds() {
	global _LLM_IndexCache
	Models := LLM_GetModelIndex()
	Saved := _LLM_IndexCache
	try {
		_LLM_IndexCache := Map()
		for Row in [[1.9, 0, "basic"], [2.0, 0, "advanced"], [3.9, 0, "advanced"], [4.0, 0, "batch_advanced"],
			[30.0, 1.0, "basic"]] {
			_LLM_IndexCache["m"] := Map("type", "chat", "params_b", Row[1], "active_b", Row[2])
			AssertEqual(Row[3], LLM_RecommendProfileForModel("m"), "row " . A_Index)
		}
	} finally {
		_LLM_IndexCache := Saved
	}
}
Test("LLM options: the model size picks the profile at its thresholds", _LOVB_ProfilePowerBounds)
