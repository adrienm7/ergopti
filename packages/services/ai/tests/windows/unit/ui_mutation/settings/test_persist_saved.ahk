; tests/unit/ai/ui_mutation/test_persist_saved.ahk

; ==============================================================================
; MODULE: AI Menu Persistence Mutation Tests: Saved Options
; DESCRIPTION:
; LLM_Menu_BuildSavedOpts: the exact options read from a Features tree and a
; configuration cache, and the log line of every refused value.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_Persist_Source() => Map("llm", Map(
	"enabled", true,
	"models", Map("ollama", "model-x", "selected", "api"),
	"profiles", Map("active", "profile-x", "num_predictions", 4, "auto_profile_for_model", false),
	"generation", Map("temperature", 0.7, "min_words", 2, "max_words", 21, "context_length", 700,
		"auto_raise_temp", true, "reset_on_nav", false),
	"display", Map("show_info_bar", true, "streaming", false, "streaming_multi", false, "pred_indent", 2),
	"trigger", Map("debounce_ms", 250, "min_request_interval_ms", 200, "instant_on_word_end", false,
		"after_hotstring", true, "inline_autotype", false, "url_bar_filter_enabled", true,
		"secure_filter_enabled", false),
	"navigation", Map("val_modifiers", ["shift", "ctrl"])))

_Persist_ExpectedOpts() => Map(
	"enabled", true, "model", "model-x", "backend", "api", "profile_id", "profile-x",
	"n_predictions", 4, "auto_profile_for_model", false, "min_words", 2, "max_words", 21,
	"ctx_chars", 700, "debounce_ms", 250, "min_request_interval_ms", 200,
	"instant_on_word_end", false, "after_hotstring", true, "reset_on_nav", false,
	"auto_raise_temp", true, "inline_autotype", false, "show_info_bar", true,
	"streaming", false, "show_all_at_once", true, "pred_indent", 2,
	"disable_url_bars", true, "disable_password_fields", false,
	"temperature", "0.70", "val_modifiers", "ctrl+shift")

_Persist_Build(Results, Args*) {
	Results.Push(LLM_Menu_BuildSavedOpts(Args*))
}

; Builds from the arguments, asserting the exact options and log lines.
_Persist_AssertBuild(Expected, Lines, Args*) {
	Results := []
	Logged := _Persist_Logs(_Persist_Build.Bind(Results, Args*))
	AssertEqual(1, Results.Length, "the build returns one option map")
	_Persist_Same(Expected, Results[1], "options")
	_Persist_Same(Lines, Logged, "log")
}






; ================================
; ================================
; ======= 2/ Features tree =======
; ================================
; ================================

_Persist_BuildFull() {
	_Persist_AssertBuild(_Persist_ExpectedOpts(), [], unset, _Persist_Source())
	Source := _Persist_Source()
	Source["llm"]["display"]["streaming_multi"] := true
	Source["llm"]["generation"]["temperature"] := 1
	Source["llm"]["navigation"]["val_modifiers"] := "shift,alt"
	Expected := _Persist_ExpectedOpts()
	Expected["show_all_at_once"] := false, Expected["temperature"] := "1.00"
	Expected["val_modifiers"] := "alt+shift"
	_Persist_AssertBuild(Expected, [], unset, Source)
}
Test("persist saved: every Features leaf becomes its own option", _Persist_BuildFull)

_Persist_BuildOptionalFeatures() {
	Source := _Persist_Source()
	Source["llm"]["trigger"]["while_hotstring_tooltip"] := "both"
	Source["llm"]["agent_system1"] := "one", Source["llm"]["agent_system2"] := "two"
	Source["llm"]["agent_mode"] := "auto", Source["llm"]["agent_disabled_apps"] := ["Foo.EXE"]
	Expected := _Persist_ExpectedOpts()
	Expected["while_hotstring_tooltip"] := "both"
	Expected["agent_system1"] := "one", Expected["agent_system2"] := "two"
	Expected["agent_mode"] := "auto", Expected["agent_disabled_apps"] := ["foo.exe"]
	_Persist_AssertBuild(Expected, [], unset, Source)

	Source["llm"]["trigger"]["while_hotstring_tooltip"] := "never-a-mode"
	Source["llm"]["agent_mode"] := "bogus"
	Expected.Delete("while_hotstring_tooltip"), Expected.Delete("agent_mode")
	_Persist_AssertBuild(Expected, [
		_Persist_InvalidValueLine("llm.trigger.while_hotstring_tooltip", "never-a-mode"),
		_Persist_InvalidValueLine("llm.agent_mode", "bogus")], unset, Source)
}
Test("persist saved: the tooltip mode and agent settings are optional and validated", _Persist_BuildOptionalFeatures)

_Persist_BuildRefusedLeaves() {
	Leaves := [
		["enabled", "", "enabled", "llm.enabled"],
		["model", "models", "ollama", "llm.models.ollama"],
		["backend", "models", "selected", "llm.models.selected"],
		["profile_id", "profiles", "active", "llm.profiles.active"],
		["n_predictions", "profiles", "num_predictions", "llm.profiles.num_predictions"],
		["auto_profile_for_model", "profiles", "auto_profile_for_model", "llm.profiles.auto_profile_for_model"],
		["min_words", "generation", "min_words", "llm.generation.min_words"],
		["max_words", "generation", "max_words", "llm.generation.max_words"],
		["ctx_chars", "generation", "context_length", "llm.generation.context_length"],
		["debounce_ms", "trigger", "debounce_ms", "llm.trigger.debounce_ms"],
		["min_request_interval_ms", "trigger", "min_request_interval_ms", "llm.trigger.min_request_interval_ms"],
		["instant_on_word_end", "trigger", "instant_on_word_end", "llm.trigger.instant_on_word_end"],
		["after_hotstring", "trigger", "after_hotstring", "llm.trigger.after_hotstring"],
		["reset_on_nav", "generation", "reset_on_nav", "llm.generation.reset_on_nav"],
		["auto_raise_temp", "generation", "auto_raise_temp", "llm.generation.auto_raise_temp"],
		["inline_autotype", "trigger", "inline_autotype", "llm.trigger.inline_autotype"],
		["show_info_bar", "display", "show_info_bar", "llm.display.show_info_bar"],
		["streaming", "display", "streaming", "llm.display.streaming"],
		["pred_indent", "display", "pred_indent", "llm.display.pred_indent"],
		["disable_url_bars", "trigger", "url_bar_filter_enabled", "llm.trigger.url_bar_filter_enabled"],
		["disable_password_fields", "trigger", "secure_filter_enabled", "llm.trigger.secure_filter_enabled"]]
	for Leaf in Leaves {
		Source := _Persist_Source()
		Node := Leaf[2] == "" ? Source["llm"] : Source["llm"][Leaf[2]]
		Node[Leaf[3]] := Map()
		Expected := _Persist_ExpectedOpts()
		Expected.Delete(Leaf[1])
		_Persist_AssertBuild(Expected, [_Persist_InvalidValueLine(Leaf[4], "<Map>")], unset, Source)
	}
}
Test("persist saved: each refused leaf is dropped and named in the log", _Persist_BuildRefusedLeaves)

_Persist_BuildRefusedSpecialLeaves() {
	Source := _Persist_Source()
	Source["llm"]["display"]["streaming_multi"] := Map()
	Expected := _Persist_ExpectedOpts()
	Expected.Delete("show_all_at_once")
	_Persist_AssertBuild(Expected,
		[_Persist_InvalidValueLine("llm.display.streaming_multi", "<Map>")], unset, Source)

	Expected := _Persist_ExpectedOpts()
	Expected.Delete("temperature")
	Source := _Persist_Source()
	Source["llm"]["generation"]["temperature"] := "0.70"
	_Persist_AssertBuild(Expected, [_Persist_InvalidShapeLine("llm.generation.temperature")], unset, Source)
	Source["llm"]["generation"]["temperature"] := 9
	_Persist_AssertBuild(Expected,
		[_Persist_InvalidValueLine("llm.generation.temperature", "9.00")], unset, Source)

	Expected := _Persist_ExpectedOpts()
	Expected.Delete("val_modifiers")
	for Refused in [["hyper"], "hyper", 3] {
		Source := _Persist_Source()
		Source["llm"]["navigation"]["val_modifiers"] := Refused
		_Persist_AssertBuild(Expected,
			[_Persist_InvalidShapeLine("llm.navigation.val_modifiers")], unset, Source)
	}
}
Test("persist saved: temperature and validation modifiers refuse bad shapes", _Persist_BuildRefusedSpecialLeaves)

_Persist_BuildWithoutSource() {
	global Features
	SavedFeatures := Features
	try {
		Features := _Persist_Source()
		_Persist_AssertBuild(_Persist_ExpectedOpts(), [])
		; An explicit source wins over the live tree.
		_Persist_AssertBuild(Map(), [], unset, Map())
		_Persist_AssertBuild(Map(), [], unset, "not a tree")
		Features := "not a tree"
		_Persist_AssertBuild(Map(), [])
		Features := Map("other", 1)
		_Persist_AssertBuild(Map(), [])
		Features := unset
		_Persist_AssertBuild(Map(), [])
	} finally {
		Features := SavedFeatures
	}
}
Test("persist saved: the live tree is the default source and no tree gives no option", _Persist_BuildWithoutSource)






; ======================================
; ======================================
; ======= 3/ Configuration cache =======
; ======================================
; ======================================

; Builds over the cache with a known stock Ollama port.
_Persist_AssertCache(Cache, Changes, Lines, Removed := []) {
	global LLM_Defaults
	WasSet := IsSet(LLM_Defaults), Saved := WasSet ? LLM_Defaults : 0
	try {
		LLM_Defaults := Map("llm_ollama_port", 11434)
		Expected := _Persist_ExpectedOpts()
		for Key, Value in Changes
			Expected[Key] := Value
		for Key in Removed
			Expected.Delete(Key)
		_Persist_AssertBuild(Expected, Lines, Cache, _Persist_Source())
		AssertEqual(11434, LLM_Defaults["llm_ollama_port"], "a build leaves the stock port default alone")
	} finally {
		LLM_Defaults := WasSet ? Saved : unset
	}
}

_Persist_CacheAbsent() {
	_Persist_AssertCache(Map(), Map(), [])
}
Test("persist saved: an empty cache leaves the Features options alone", _Persist_CacheAbsent)

_Persist_CacheValues() {
	Profiles := [Map("id", "user_a", "label", "A", "system_single", "s", "system_multi", "m", "batch", false)]
	Cache := Map(
		"llm", Map("ollama_port", 11500, "api_entry_id", "api-x",
			"user_profiles", _LLM_Menu_SerializeUserProfiles(Profiles), "onboarding_seen", "true"),
		"llm.navigation", Map("val_modifiers", "[alt]", "nav_modifiers", ["shift", "ctrl"]),
		"llm.trigger", Map("disabled_apps", ["A.EXE", "a.exe", "b"]))
	_Persist_AssertCache(Cache, Map("ollama_port", 11500, "api_entry_id", "api-x",
		"user_profiles", Profiles, "onboarding_seen", true, "val_modifiers", "alt",
		"nav_modifiers", "ctrl+shift", "disabled_apps", ["a.exe", "b"]), [])
}
Test("persist saved: the cache supplies the keys Features lacks", _Persist_CacheValues)

_Persist_CacheUnderscore() {
	Cache := Map(
		"llm", Map("ollama_port", "_", "api_entry_id", "_", "user_profiles", "_", "onboarding_seen", "_"),
		"llm.navigation", Map("val_modifiers", "_", "nav_modifiers", "_"),
		"llm.trigger", Map("disabled_apps", "_"))
	_Persist_AssertCache(Cache, Map(), [])
}
Test("persist saved: the absent sentinel is neither an option nor an error", _Persist_CacheUnderscore)

_Persist_CacheStockPort() {
	_Persist_AssertCache(Map("llm", Map("ollama_port", 11434)), Map(),
		["[INFO] [LLM] Saved Ollama port 11434 is the stock port; Ergopti's own Ollama keeps its port."])
	_Persist_AssertCache(Map("llm", Map("ollama_port", 80)), Map(),
		[_Persist_InvalidValueLine("llm.ollama_port", "80")])
}
Test("persist saved: the stock port is dropped as information and a bad port as an error", _Persist_CacheStockPort)

_Persist_CacheRefusals() {
	_Persist_AssertCache(Map("llm", Map("api_entry_id", ["x"])), Map(),
		[_Persist_InvalidValueLine("llm.api_entry_id", "<Array>")])
	for Payload in [["v1:x"], "plain text"]
		_Persist_AssertCache(Map("llm", Map("user_profiles", Payload)), Map(),
			[_Persist_InvalidShapeLine("llm.user_profiles")])
	_Persist_AssertCache(Map("llm", Map("onboarding_seen", "maybe")), Map(),
		[_Persist_InvalidShapeLine("llm.onboarding_seen")])
	for Refused in ["hyper", 3]
		_Persist_AssertCache(Map("llm.navigation", Map("nav_modifiers", Refused)), Map(),
			[_Persist_InvalidShapeLine("llm.navigation.nav_modifiers")])
	for Refused in [[1], 3]
		_Persist_AssertCache(Map("llm.trigger", Map("disabled_apps", Refused)), Map(),
			[_Persist_InvalidShapeLine("llm.trigger.disabled_apps")])
}
Test("persist saved: a malformed cache value is refused and named", _Persist_CacheRefusals)

_Persist_CacheBadValModifiers() {
	; The cache is the authored source: a bad value also withdraws the one the
	; Features tree supplied.
	for Refused in ["hyper", 3]
		_Persist_AssertCache(Map("llm.navigation", Map("val_modifiers", Refused)), Map(),
			[_Persist_InvalidShapeLine("llm.navigation.val_modifiers")], ["val_modifiers"])
	; With nothing from Features to withdraw, the refusal stays a plain log line.
	Source := _Persist_Source()
	Source["llm"]["navigation"]["val_modifiers"] := 3
	Expected := _Persist_ExpectedOpts()
	Expected.Delete("val_modifiers")
	; Both refusals share one line, which the logger folds into one.
	_Persist_AssertBuild(Expected, [_Persist_InvalidShapeLine("llm.navigation.val_modifiers")],
		Map("llm.navigation", Map("val_modifiers", 3)), Source)
}
Test("persist saved: a bad cached validation modifier withdraws the Features one", _Persist_CacheBadValModifiers)






; =====================================
; =====================================
; ======= 4/ Bootstrap snapshot =======
; =====================================
; =====================================

; A real private bootstrap source with no AI key: the admitted snapshot, unlike
; a plain cache, answers these four reads with their manifest defaults.
_Persist_BootDefaults() {
	global ConfigurationFile, _BootConfigSnapshot
	FileWasSet := IsSet(ConfigurationFile), SavedFile := FileWasSet ? ConfigurationFile : ""
	SnapshotWasSet := IsSet(_BootConfigSnapshot), SavedSnapshot := SnapshotWasSet ? _BootConfigSnapshot : 0
	Root := A_Temp . "\ergopti_persist_boot_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Root)
	try {
		ConfigurationFile := Root . "\config.toml"
		AssertTrue(FSWriteCreateDurable(ConfigurationFile,
			"[_meta]`nschema_version = " . ConfigMigrateCurrentVersion() . "`n"))
		AssertEqual("current", ConfigMigrateBoot(ConfigurationFile).Get("status", "missing"))
		Cache := ParseConfigTomlFile(ConfigurationFile)
		Expected := _Persist_ExpectedOpts()
		Expected["onboarding_seen"] := !!ManifestDefaultFor("llm.onboarding_seen")
		Expected["val_modifiers"] := _LLM_Menu_ModifiersArrayToString(
			ManifestDefaultFor("llm.navigation.val_modifiers"))
		Expected["nav_modifiers"] := _LLM_Menu_ModifiersArrayToString(
			ManifestDefaultFor("llm.navigation.nav_modifiers"))
		Expected["disabled_apps"] := []
		_Persist_AssertBuild(Expected, [], Cache, _Persist_Source())
	} finally {
		_TOML_InvalidateParseCache(ConfigurationFile)
		ConfigurationFile := FileWasSet ? SavedFile : unset
		_BootConfigSnapshot := SnapshotWasSet ? SavedSnapshot : unset
		DirDelete(Root, true)
	}
}
Test("persist saved: the bootstrap snapshot answers with the manifest defaults", _Persist_BootDefaults)
