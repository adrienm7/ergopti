; tests/unit/ai/ui_mutation/test_persist_sync.ahk

; ==============================================================================
; MODULE: AI Menu Persistence Mutation Tests: Feature Sync
; DESCRIPTION:
; _LLM_Menu_SyncToFeatures: every menu key reaches exactly its Features leaf,
; and any invalid or missing key refuses the whole sync.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Every value differs from the skeleton tree and, where types allow, from its
; neighbours, so a swapped or dropped assignment is visible.
_Persist_SyncMenu() => Map(
	"enabled", true, "model", "model-x", "backend", "ollama", "profile_id", "profile-x",
	"n_predictions", 4, "auto_profile_for_model", false, "temperature", "0.70",
	"min_words", 2, "max_words", 21, "ctx_chars", 700, "auto_raise_temp", true,
	"reset_on_nav", false, "show_info_bar", true, "streaming", true,
	"show_all_at_once", true, "pred_indent", 2, "debounce_ms", 250,
	"min_request_interval_ms", 200, "instant_on_word_end", false, "after_hotstring", true,
	"inline_autotype", false, "disable_url_bars", true, "disable_password_fields", false,
	"val_modifiers", "shift+ctrl")

_Persist_Skeleton() {
	llm := Map("marker", "kept")
	for Name in ["models", "profiles", "generation", "display", "trigger", "navigation"]
		llm[Name] := Map()
	return Map("llm", llm)
}

_Persist_SyncedTree() => Map("llm", Map(
	"marker", "kept",
	"enabled", true,
	"models", Map("ollama", "model-x", "selected", "ollama"),
	"profiles", Map("active", "profile-x", "num_predictions", 4, "auto_profile_for_model", false),
	"generation", Map("temperature", 0.7, "min_words", 2, "max_words", 21, "context_length", 700,
		"auto_raise_temp", true, "reset_on_nav", false),
	"display", Map("show_info_bar", true, "streaming", true, "streaming_multi", false, "pred_indent", 2),
	"trigger", Map("debounce_ms", 250, "min_request_interval_ms", 200, "instant_on_word_end", false,
		"after_hotstring", true, "inline_autotype", false, "url_bar_filter_enabled", true,
		"secure_filter_enabled", false),
	"navigation", Map("val_modifiers", ["ctrl", "shift"])))

_Persist_Sync(Target, Menu, Results) {
	Results.Push(_LLM_Menu_SyncToFeatures(Target, Menu))
}

_Persist_RefusalLine(Key) => "[ERROR] [LLM] Refusing to sync invalid option '" . Key . "' into Features."

; Asserts one refused sync: false, the exact log line and an untouched target.
_Persist_AssertRefused(Menu, Key) {
	Target := _Persist_Skeleton(), Results := []
	Lines := _Persist_Logs(_Persist_Sync.Bind(Target, Menu, Results))
	AssertEqual(false, Results[1], Key)
	_Persist_Same(_Persist_Skeleton(), Target, Key)
	_Persist_Same([_Persist_RefusalLine(Key)], Lines, Key)
}






; =================================
; =================================
; ======= 2/ Accepted syncs =======
; =================================
; =================================

_Persist_SyncFullTree() {
	Target := _Persist_Skeleton(), Results := []
	Lines := _Persist_Logs(_Persist_Sync.Bind(Target, _Persist_SyncMenu(), Results))
	AssertEqual(true, Results[1])
	_Persist_Same([], Lines)
	_Persist_Same(_Persist_SyncedTree(), Target)
}
Test("persist sync: each menu value reaches its own Features leaf", _Persist_SyncFullTree)

_Persist_SyncStreamingAndTemperature() {
	Menu := _Persist_SyncMenu()
	Menu["backend"] := "api", Menu["temperature"] := 1, Menu["show_all_at_once"] := false
	Target := _Persist_Skeleton()
	AssertTrue(_LLM_Menu_SyncToFeatures(Target, Menu))
	AssertEqual(false, Target["llm"]["display"]["streaming"], "the API backend cannot stream")
	AssertEqual("Float", Type(Target["llm"]["generation"]["temperature"]))
	AssertEqual(1.0, Target["llm"]["generation"]["temperature"])
	AssertEqual(true, Target["llm"]["display"]["streaming_multi"])
	Menu["backend"] := "ollama", Menu["streaming"] := false
	Target := _Persist_Skeleton()
	AssertTrue(_LLM_Menu_SyncToFeatures(Target, Menu))
	AssertEqual(false, Target["llm"]["display"]["streaming"])
}
Test("persist sync: the effective streaming and a Float temperature are stored", _Persist_SyncStreamingAndTemperature)

_Persist_SyncOptionalSettings() {
	Menu := _Persist_SyncMenu()
	Menu["agent_system1"] := "one", Menu["agent_system2"] := "two"
	Menu["agent_mode"] := "auto", Menu["agent_disabled_apps"] := ["Foo.EXE"]
	Menu["while_hotstring_tooltip"] := "both"
	Target := _Persist_Skeleton()
	AssertTrue(_LLM_Menu_SyncToFeatures(Target, Menu))
	Expected := _Persist_SyncedTree()
	Expected["llm"]["agent_system1"] := "one", Expected["llm"]["agent_system2"] := "two"
	Expected["llm"]["agent_mode"] := "auto", Expected["llm"]["agent_disabled_apps"] := ["foo.exe"]
	Expected["llm"]["trigger"]["while_hotstring_tooltip"] := "both"
	_Persist_Same(Expected, Target)

	; A partial set publishes only what the menu carries.
	Menu := _Persist_SyncMenu()
	Menu["agent_mode"] := "off"
	Target := _Persist_Skeleton()
	AssertTrue(_LLM_Menu_SyncToFeatures(Target, Menu))
	Expected := _Persist_SyncedTree()
	Expected["llm"]["agent_mode"] := "off"
	_Persist_Same(Expected, Target)
}
Test("persist sync: agent settings and the tooltip mode ride along when present", _Persist_SyncOptionalSettings)

_Persist_SyncDefaultOwners() {
	global Features, _LLM_Menu
	SavedFeatures := Features, SavedMenu := _LLM_Menu
	try {
		Features := _Persist_Skeleton()
		_LLM_Menu := _Persist_SyncMenu()
		AssertEqual(true, _LLM_Menu_SyncToFeatures())
		_Persist_Same(_Persist_SyncedTree(), Features)
		; Explicit arguments win over the live globals.
		Features := _Persist_Skeleton()
		Other := _Persist_SyncMenu()
		Other["model"] := "explicit"
		Target := _Persist_Skeleton()
		AssertEqual(true, _LLM_Menu_SyncToFeatures(Target, Other))
		AssertEqual("explicit", Target["llm"]["models"]["ollama"])
		_Persist_Same(_Persist_Skeleton(), Features)
	} finally {
		Features := SavedFeatures, _LLM_Menu := SavedMenu
	}
}
Test("persist sync: the live menu and Features are the default owners", _Persist_SyncDefaultOwners)






; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_Persist_SyncMissingOwners() {
	global Features, _LLM_Menu
	SavedFeatures := Features, SavedMenu := _LLM_Menu
	try {
		Target := _Persist_Skeleton()
		_LLM_Menu := unset
		AssertEqual(false, _LLM_Menu_SyncToFeatures(Target))
		_Persist_Same(_Persist_Skeleton(), Target)
		Features := unset
		AssertEqual(false, _LLM_Menu_SyncToFeatures(0, _Persist_SyncMenu()))
		Features := "not a map"
		AssertEqual(false, _LLM_Menu_SyncToFeatures(0, _Persist_SyncMenu()))
		AssertEqual(false, _LLM_Menu_SyncToFeatures(Map(), _Persist_SyncMenu()))
		NotMap := Map("llm", "scalar")
		AssertEqual(false, _LLM_Menu_SyncToFeatures(NotMap, _Persist_SyncMenu()))
		_Persist_Same(Map("llm", "scalar"), NotMap)
	} finally {
		Features := SavedFeatures, _LLM_Menu := SavedMenu
	}
}
Test("persist sync: a missing menu or llm tree refuses without a write", _Persist_SyncMissingOwners)

_Persist_SyncEveryKeyIsRequired() {
	Count := 0
	for Key, _ in _Persist_SyncMenu() {
		Menu := _Persist_SyncMenu()
		Menu.Delete(Key)
		_Persist_AssertRefused(Menu, Key)
		Menu := _Persist_SyncMenu()
		Menu[Key] := Map()
		_Persist_AssertRefused(Menu, Key)
		Count += 1
	}
	AssertEqual(24, Count)
}
Test("persist sync: each menu key is required and validated", _Persist_SyncEveryKeyIsRequired)

_Persist_SyncInvalidOptional() {
	for Key in ["agent_system1", "agent_system2", "agent_mode", "agent_disabled_apps", "while_hotstring_tooltip"] {
		Menu := _Persist_SyncMenu()
		Menu[Key] := Map()
		_Persist_AssertRefused(Menu, Key)
	}
}
Test("persist sync: an invalid agent setting or tooltip mode refuses the sync", _Persist_SyncInvalidOptional)
