; tests/unit/ai/settings/test_shared_defaults_file.ahk

; ==============================================================================
; MODULE: Shared Defaults File (Windows)
; DESCRIPTION:
; How ai/engine/defaults.ahk reads defaults.json: each value with its type, the
; loader that refuses a file without one of its keys, and the modifier chords.
;
; ROOT CAUSE ENCODED:
; The shared file is the only source of the AI defaults. A key read as absent, or
; replaced by a value of this driver, makes Windows drift from macOS and Linux
; without a word.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Values =======
; =========================
; =========================

_LSDF_Readers() {
	Raw := '{"s" : "a\"b", "e":"", "n": -3, "f":0.25, "t" : true, "b":false, "l": ["alt", "ctrl"], "z":[], "tail":7}'
	for Row in [["s", 'a\"b'], ["e", ""], ["n", "none"], ["absent", "none"], ["ta", "none"]]
		AssertEqual(Row[2], _LLMD_GetString(Raw, Row[1], "none"), "text " . Row[1])
	for Row in [["n", -3], ["f", 0.25], ["tail", 7], ["s", 9], ["absent", 9]]
		AssertEqual(Row[2], _LLMD_GetNumber(Raw, Row[1], 9), "number " . Row[1])
	AssertTrue(_LLMD_GetNumber(Raw, "n") is Integer, "a number is no text")
	AssertEqual("0.0", String(_LLMD_GetNumber('{"k": -0.0}', "k")), "a zero is shown without a sign")
	for Row in [["t", true, false], ["b", false, true], ["n", true, true], ["absent", false, false]]
		AssertEqual(Row[2], _LLMD_GetBool(Raw, Row[1], Row[3]), "boolean " . Row[1])
	for Row in [["l", "alt,ctrl"], ["z", ""], ["s", "none"], ["absent", "none"]]
		AssertEqual(Row[2], _LLMD_GetStringArray(Raw, Row[1], ",", "none"), "list " . Row[1])
	AssertEqual("alt+ctrl", _LLMD_GetStringArray(Raw, "l", "+"))
	AssertEqual("alt,ctrl", _LLMD_GetStringArray(Raw, "l"), "a comma by default")
	for Row in [["s", true], ["z", true], ["ta", false], ["ail", false], ["alt", false]]
		AssertEqual(Row[2], _LLMD_HasKey(Raw, Row[1]), "key " . Row[1])
	Longer := '{"xs":"v","xn":1,"xb":true,"xl":["a"]}'
	AssertEqual("none", _LLMD_GetString(Longer, "s", "none"), "the end of a longer name is another key")
	AssertEqual(9, _LLMD_GetNumber(Longer, "n", 9))
	AssertEqual(false, _LLMD_GetBool(Longer, "b"))
	AssertEqual("none", _LLMD_GetStringArray(Longer, "l", ",", "none"))
	AssertEqual("", _LLMD_GetString("{}", "s"), "neutral values without a default")
	AssertEqual(0, _LLMD_GetNumber("{}", "s"))
	AssertEqual(false, _LLMD_GetBool("{}", "s"))
	AssertEqual("", _LLMD_GetStringArray("{}", "s"))
	AssertEqual("a", _LLMD_JoinArray(["a"], "+"), "one element has no separator")
	AssertEqual("", _LLMD_JoinArray([], "+"))
}
Test("shared defaults: each kind of value is read, an absent one is not invented", _LSDF_Readers)





; =============================
; =============================
; ======= 2/ The loader =======
; =============================
; =============================

; Every key of the shared file and the value a loaded map must give for it.
_LSDF_Rows() {
	return [["llm_enabled", "true", true], ["llm_show_info_bar", "false", false], ["llm_streaming", "true", true],
		["llm_streaming_multi", "false", false], [MenuCommand.LLM_INSTANT_ON_WORD_END, "true", true],
		[MenuCommand.LLM_AFTER_HOTSTRING, "false", false], [MenuCommand.LLM_RESET_ON_NAV, "true", true],
		["llm_auto_raise_temp", "false", false], ["llm_disable_url_bars", "true", true],
		["llm_disable_password_fields", "true", true], ["llm_num_predictions", "11", 11], ["llm_debounce_ms", "12", 12],
		["llm_context_length", "13", 13], ["llm_min_request_interval_ms", "18", 18],
		["llm_min_words", "14", 14], ["llm_max_words", "15", 15], ["llm_pred_indent", "-3", -3],
		["llm_ollama_port", "16", 16], ["llm_ollama_owned_port", "17", 17], ["llm_active_profile", '"résumé"', "résumé"],
		["llm_ollama_keep_alive", '"5m"', "5m"], ["llm_test_prediction_temperature", "0.3", 0.3], ["llm_temperature", "0.1", "0.10"],
		["llm_nav_modifiers", "[]", ""], ["llm_val_modifiers", '["alt","ctrl"]', "alt+ctrl"]]
}

; Runs Body, then gives the loaded defaults back, or their absence.
_LSDF_KeepDefaults(Body) {
	global LLM_Defaults
	Saved := IsSet(LLM_Defaults) ? LLM_Defaults : 0
	try Body.Call()
	finally {
		LLM_Defaults := unset
		if IsObject(Saved)
			LLM_Defaults := Saved
	}
}

; Loads a file holding every row but those Without names, then gives Body the map.
_LSDF_Load(Body, Without*) {
	global LLM_Defaults
	Text := ""
	for Row in _LSDF_Rows() {
		Left := false
		for Name in Without
			Left := Left || Name == Row[1]
		if !Left
			Text .= (Text == "" ? "" : ",`n") . '"' . Row[1] . '": ' . Row[2]
	}
	_LSDF_KeepDefaults(_LCMN_WithShared.Bind(Map("defaults.json", "{" . Text . "}"),
		() => (LLM_Defaults_Load(), Body.Call(LLM_Defaults))))
}

_LSDF_Loads() {
	global _LLM_LOCAL_DEFAULTS
	_LSDF_Load(Body)
	Body(Defaults) {
		for Row in _LSDF_Rows()
			AssertEqual(Row[3], Defaults[Row[1]], Row[1])
		AssertEqual(_LSDF_Rows().Length + 2, Defaults.Count, "nothing else but the driver's own two keys")
		AssertEqual("ollama", Defaults["llm_backend"])
		AssertEqual(_LLM_LOCAL_DEFAULTS["llm_model"], Defaults["llm_model"])
		AssertTrue(Defaults["llm_test_prediction_temperature"] is Float, "sent as a number")
		AssertTrue(Defaults["llm_temperature"] is String, "shown with two decimals")
	}
}
_LSDF_LoadIsLogged() {
	Lines := _LACR_Detailed(_LSDF_Load.Bind((*) => 0))
	AssertEqual(1, _LPP_LinesWith(Lines, "DONE", "Loaded " . (_LSDF_Rows().Length + 2) . " default values"), "how many values are ready")
}
Test("shared defaults: the log counts what was loaded", _LSDF_LoadIsLogged)

Test("shared defaults: every key of the file reaches the loaded map", _LSDF_Loads)

_LSDF_Refusals() {
	global LLM_Defaults
	_LSDF_KeepDefaults(EachKey)
	EachKey() {
		Before := Map()
		for Row in _LSDF_Rows() {
			LLM_Defaults := Before
			Refusal := _LNQF_Refusal(_LSDF_Load.Bind((*) => 0, Row[1]))
			AssertEqual("defaults.json is missing required key(s): " . Row[1], SubStr(Refusal, InStr(Refusal, "defaults.json")))
			AssertEqual(ObjPtr(Before), ObjPtr(LLM_Defaults), "a refused file changes no default")
		}
	}
	AssertContains(_LNQF_Refusal(_LSDF_Load.Bind((*) => 0, "llm_enabled", "llm_min_words")), ": llm_enabled, llm_min_words",
		"every missing key is named")
	for Files in [Map(), Map("defaults.json", "")]
		_LCMN_WithShared(Files, () => AssertContains(_LNQF_Refusal(LLM_Defaults_Load), "is required but was not found"))
	Lines := _LACN_Logged(() => (_LCMN_WithShared(Map(), _LNQF_Refusal.Bind(LLM_Defaults_Load)),
		_LNQF_Refusal(_LSDF_Load.Bind((*) => 0, "llm_enabled", "llm_min_words"))))
	AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "defaults.json not found or empty at"), "the log tells the missing file")
	AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "missing required key(s): llm_enabled, llm_min_words"), "and the missing keys")
}
Test("shared defaults: a file without one of its keys is refused by name", _LSDF_Refusals)

_LSDF_Path() {
	global _SharedDir
	_LCMN_WithShared(Map("here.json", "{}"), Body)
	Body() {
		AssertEqual(_SharedDir . "\ai\data\here.json", LLM_GetSharedPath("here.json"))
		AssertEqual("", LLM_GetSharedPath("absent.json"))
	}
}
Test("shared defaults: a shared file is named only when it exists", _LSDF_Path)





; ==================================
; ==================================
; ======= 3/ Modifier chords =======
; ==================================
; ==================================

_LSDF_Chords() {
	global LLM_Defaults
	_LSDF_KeepDefaults(Body)
	Body() {
		LLM_Defaults := Map("llm_val_modifiers", "alt+ctrl", "llm_nav_modifiers", "")
		AssertEqual("alt+ctrl", LLM_Defaults_ModifierString("llm_val_modifiers"))
		AssertEqual("", LLM_Defaults_ModifierString("llm_nav_modifiers"), "no modifier is a choice")
		AssertEqual("Unknown LLM modifier default: llm_model", _LNQF_Refusal(LLM_Defaults_ModifierString.Bind("llm_model")))
		for Loaded in [Map("llm_nav_modifiers", ""), 0] {
			LLM_Defaults := Loaded
			AssertEqual("LLM defaults are not loaded; llm_val_modifiers has no source.",
				_LNQF_Refusal(LLM_Defaults_ModifierString.Bind("llm_val_modifiers")))
		}
		LLM_Defaults := unset
		AssertContains(_LNQF_Refusal(LLM_Defaults_ModifierString.Bind("llm_nav_modifiers")), "are not loaded")
	}
}
Test("shared defaults: a chord is given only once loaded", _LSDF_Chords)

; A refusal names the reader, not the code that asked it.
_LSDF_ChordRefusals() {
	_LSDF_KeepDefaults(Body)
	Body() {
		global LLM_Defaults
		LLM_Defaults := Map()
		for Key in ["llm_model", "llm_val_modifiers"] {
			Raised := 0
			try LLM_Defaults_ModifierString(Key)
			catch as Err
				Raised := Err
			AssertEqual("LLM_Defaults_ModifierString", Raised.What, Key)
		}
	}
}
Test("shared defaults: a refused chord names its reader", _LSDF_ChordRefusals)
