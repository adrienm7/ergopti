; tests/unit/ai/ui_mutation/menu/test_idxkill_state.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu module load
; DESCRIPTION:
; The suite declares its own menu state, so ai/ui/menu/_index.ahk runs here in a
; private child interpreter, in the production load order: the shared defaults
; are read first, then the menu module. One child reads the real shared
; defaults and then drives the module's public functions; the others read a
; private defaults.json whose values differ from every built-in placeholder.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Child interpreter =======
; ====================================
; ====================================

; Everything the child runs after its includes. The few functions defined here
; belong to other modules; none of them is under test.
_IDXKILL_Body() {
	return '
	( `
	_Line(Name, Value) {
		global _IDXKILL_Report
		FileAppend(Name . "=" . Value . "`n", _IDXKILL_Report, "UTF-8-RAW")
	}
	_Dump(Prefix, State) {
		for Key, Value in State {
			if Value is Array
				_Line(Prefix . Key, "array:" . Value.Length)
			else if Value is Map
				_Line(Prefix . Key, "map:" . Value.Count)
			else
				_Line(Prefix . Key, Value)
		}
	}
	_Behaviour() {
		global _LLM_Menu, _LLM_Menu_Loaded, _DriverInputInitPending
		global LLM_PROFILE_BUILTIN_ORDER := [], LLM_TONE_LADDER := [], LLM_PROFILE_LIVE_TRANSLATIONS := []
		global LLM_LOCAL_API_SERVERS := Map()
		_Line("idle_limit", LLM_HEALTH_PROBE_IDLE_MAX_MS)
		_Line("snapshot_available", LLM_Menu_HealthSnapshot()["available"])
		_Line("restore_admitted", _LLM_Menu_RestoreSavedOptsOnce(Map()))
		Profiles := []
		Loop 12
			Profiles.Push(Map("id", "user" . A_Index))
		Order := LLM_Menu_GetHotkeyProfileOrder(Map(ConfigLeaf.USER_PROFILES, Profiles))
		_Line("hotkey_slots", Order.Length)
		_Line("hotkey_last", Order[Order.Length])
		_LLM_Menu["enabled"] := true
		Sent := []
		Dispatch := (Done, Owner) => Sent.Push(Owner)
		for Tick in [100000, 102999, 103000] {
			Before := Sent.Length
			_LLM_Menu_FireHealthProbe(true, Tick, Dispatch)
			_Line("probe_at_" . Tick, Sent.Length - Before)
		}
		Armed := []
		_LLM_Menu_Loaded := true
		LLM_Menu_ActivateRuntime((*) => 0, (*) => 0, (Callback, Period) => Armed.Push(Period))
		_Line("health_timers", Armed.Length)
		_Line("health_period", Armed.Length ? Armed[1] : 0)
	}
	_Run(Mode) {
		global _LLM_Menu, _LLM_Menu_Defaults, LLM_Defaults
		_Dump("loaded.", _LLM_Menu_Defaults)
		if Mode == "real" {
			_Behaviour()
		} else {
			LLM_Defaults["llm_min_request_interval_ms"] := 777
			LLM_Menu_ApplySharedDefaults()
			_Line("interval_applied", _LLM_Menu[ConfigLeaf.MIN_REQUEST_INTERVAL_MS])
			LLM_Defaults.Delete("llm_min_request_interval_ms")
			LLM_Menu_ApplySharedDefaults()
			_Line("interval_kept", _LLM_Menu[ConfigLeaf.MIN_REQUEST_INTERVAL_MS])
		}
		_Line("done", 1)
	}
	LoggerError(*) => 0
	LoggerWarn(*) => 0
	LoggerInfo(*) => 0
	LoggerDone(*) => 0
	LoggerDebug(*) => 0
	KeyboardShortcutsFollowAiSwitch(*) => 0
	LLM_OllamaRequestOrigin(*) => "http://127.0.0.1:1"
	LLM_AuxBegin(Kind, Context) => Context
	LLM_AuxFinish(*) => 0
	class TrayRootRetryPendingError extends Error {
	}
	)'
}

; Writes one private subject script and returns what it reported. The error
; handler is installed before any production code, so a failed load reports its
; message and exits instead of waiting on a dialog.
_IDXKILL_Spawn(Mode, DefaultsJson := "") {
	global _DriverDir, _SharedDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	Directory := A_Temp . "\ergopti_idxkill_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Directory)
	try {
		Shared := _SharedDir
		if DefaultsJson != "" {
			Shared := Directory . "\shared"
			DirCreate(Shared . "\ai\data")
			FileAppend(DefaultsJson, Shared . "\ai\data\defaults.json", "UTF-8-RAW")
		}
		Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, Off`n"
			. "global _IDXKILL_Report := A_Args[1], _SharedDir := A_Args[2]`n"
			. "OnError(_IDXKILL_Fail)`n"
			. '_IDXKILL_Fail(Failure, *) {' . "`n"
			. 'FileAppend("error=" . Failure.Message . "``nwhere=" . Failure.Extra . " @ "' . "`n"
			. '. Failure.File . ":" . Failure.Line . "``n", A_Args[1], "UTF-8-RAW")' . "`n"
			. "ExitApp(3)`n}`n"
		; settings.ahk reads the shared manifest while it is included, so these
		; owners precede the module.
		Included := Map()
		for Symbol in ["JsonParse", "ManifestFindEntryByPath", "LLM_DisplayIndentValues",
			"LLM_Defaults_Load", "LLM_Option_TryNormalizeOllamaPort",
			"LLM_EffectiveStreaming", "TickElapsed64"] {
			Root := Symbol == "LLM_DisplayIndentValues" ? _DriverDir . "\..\_shared" : _DriverDir
			Owner := _DriverProductionFileForSymbol(Symbol, Root)
			if !Included.Has(Owner) {
				Included[Owner] := true
				Source .= "#Include " . Owner . "`n"
			}
		}
		Source .= '_LLM_LOCAL_DEFAULTS["llm_backend"] := "'
			. (Mode == "real" ? "ollama" : "api") . '"' . "`n"
			. "LLM_Defaults_Load()`n_SharedDir := A_Args[3]`n"
			. "#Include " . _DriverProductionFileForSymbol("LLM_Menu_ApplySharedDefaults") . "`n"
			. '_Run("' . Mode . '")' . "`nExitApp(0)`n" . _IDXKILL_Body() . "`n"
		Script := Directory . "\subject.ahk"
		Output := Directory . "\report.txt"
		FileAppend(Source, Script, "UTF-8")
		Run('"' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script . '" "' . Output . '" "' . Shared . '" "' . _SharedDir . '"',
			Directory, "Hide", &Pid)
		if ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) {
			ProcessClose(Pid)
			throw Error("The child that loads the menu module never ended.")
		}
		AssertTrue(FileExist(Output) != "", "the child must report, so it loaded its script")
		Read := Map()
		for Line in StrSplit(FileRead(Output, "UTF-8"), "`n", "`r") {
			Cut := InStr(Line, "=")
			if Cut
				Read[SubStr(Line, 1, Cut - 1)] := SubStr(Line, Cut + 1)
		}
		return Read
	} finally
		DirDelete(Directory, true)
}

_IDXKILL_Real() {
	static Seen := 0
	if !IsObject(Seen) {
		Read := _IDXKILL_Spawn("real")
		AssertEqual("", Read.Get("error", ""), "the menu module must load in the production order " . Read.Get("where", ""))
		AssertEqual("1", Read.Get("done", "0"), "the child must finish its observations")
		Seen := Read
	}
	return Seen
}

_IDXKILL_DefaultsJson(Port) {
	return '{"llm_enabled": true, "llm_show_info_bar": false, "llm_streaming": false,'
		. ' "llm_streaming_multi": true, "llm_instant_on_word_end": false,'
		. ' "llm_after_hotstring": false, "llm_reset_on_nav": false, "llm_auto_raise_temp": false,'
		. ' "llm_disable_url_bars": true, "llm_disable_password_fields": true,'
		. ' "llm_num_predictions": 7, "llm_debounce_ms": 811, "llm_context_length": 912,'
		. ' "llm_min_words": 4, "llm_max_words": 21, "llm_pred_indent": -5, "llm_min_request_interval_ms": 345,'
		. ' "llm_ollama_port": 11434, "llm_ollama_owned_port": ' . Port . ','
		. ' "llm_active_profile": "fixture_profile", "llm_ollama_keep_alive": "1m",'
		. ' "llm_test_prediction_temperature": 1.0, "llm_temperature": 0.77,'
		. ' "llm_nav_modifiers": ["alt", "ctrl"], "llm_val_modifiers": ["shift"]}'
}

_IDXKILL_Sentinel() {
	static Seen := 0
	if !IsObject(Seen) {
		Read := _IDXKILL_Spawn("sentinel", _IDXKILL_DefaultsJson(11999))
		AssertEqual("", Read.Get("error", ""), "the menu module must load with the private defaults")
		AssertEqual("1", Read.Get("done", "0"), "the child must finish its observations")
		Seen := Read
	}
	return Seen
}





; ================================
; ================================
; ======= 2/ Loaded state ========
; ================================
; ================================

_IDXKILL_SharedValuesLand() {
	Seen := _IDXKILL_Sentinel()
	Expected := Map(
		"profile_id", "fixture_profile",
		"model", "Qwen3.5-0.8B",
		"backend", "api",
		"ollama_port", "11999",
		"n_predictions", "7",
		ConfigLeaf.MIN_WORDS, "4",
		ConfigLeaf.MAX_WORDS, "21",
		ConfigLeaf.DEBOUNCE_MS, "811",
		"ctx_chars", "912",
		ConfigLeaf.PRED_INDENT, "-5",
		"temperature", "0.77",
		ConfigLeaf.SHOW_INFO_BAR, "0",
		"streaming", "0",
		"show_all_at_once", "0",
		ConfigLeaf.INSTANT_ON_WORD_END, "0",
		ConfigLeaf.AFTER_HOTSTRING, "0",
		ConfigLeaf.RESET_ON_NAV, "0",
		ConfigLeaf.AUTO_RAISE_TEMP, "0",
		"disable_url_bars", "1",
		"disable_password_fields", "1",
		ConfigLeaf.NAV_MODIFIERS, "alt+ctrl",
		ConfigLeaf.VAL_MODIFIERS, "shift")
	for Key, Value in Expected
		AssertEqual(Value, Seen.Get("loaded." . Key, "<absent>"), "shared default under " . Key)
}

_IDXKILL_EveryKeyIsNamed() {
	Seen := _IDXKILL_Sentinel()
	AssertFalse(Seen.Has("loaded."), "the loaded state holds no nameless entry")
	AssertTrue(Seen.Has("loaded.enabled"), "the dump reached the state")
}

; The interval is absent from what the loader reads today, so it is handed to the
; mapping directly: the menu must still take it under its own key.
_IDXKILL_IntervalLands() {
	AssertEqual("777", _IDXKILL_Sentinel()["interval_applied"])
}

_IDXKILL_InvalidPortRefusesTheLoad() {
	Read := _IDXKILL_Spawn("sentinel", _IDXKILL_DefaultsJson(70000))
	AssertEqual("Shared LLM default 'llm_ollama_owned_port' is invalid.", Read.Get("error", ""))
	AssertFalse(Read.Has("done"), "nothing runs on an invalid shared port")
}

_IDXKILL_NothingIsChosenBeforeSettings() {
	Seen := _IDXKILL_Real()
	for Key in ["enabled", "bootstrap_pending", ConfigLeaf.ONBOARDING_SEEN, ConfigLeaf.INLINE_AUTOTYPE]
		AssertEqual("0", Seen["loaded." . Key], Key)
	AssertEqual("1", Seen["loaded." . ConfigLeaf.AUTO_PROFILE_FOR_MODEL], "a new model picks its profile")
	for Key in [ConfigLeaf.USER_PROFILES, ConfigLeaf.DISABLED_APPS, "api_entries"]
		AssertEqual("array:0", Seen["loaded." . Key], Key)
	AssertEqual("map:0", Seen["loaded." . ConfigLeaf.APP_PROFILE_OVERRIDES], "no per-application profile")
}

_IDXKILL_IntervalMatchesSharedFile() {
	global _SharedDir
	Shared := JsonParse(FileRead(_SharedDir . "\ai\data\defaults.json", "UTF-8"))
	AssertEqual(String(Shared["llm_min_request_interval_ms"]),
		_IDXKILL_Real()["loaded." . ConfigLeaf.MIN_REQUEST_INTERVAL_MS])
}





; ==================================
; ==================================
; ======= 3/ Module behavior =======
; ==================================
; ==================================

_IDXKILL_StateIsNotYetTheUsers() {
	Seen := _IDXKILL_Real()
	AssertEqual("0", Seen["snapshot_available"], "built-in defaults are not reported as the user's state")
	AssertEqual("1", Seen["restore_admitted"], "the saved options can still be restored")
}

_IDXKILL_NineProfileShortcuts() {
	Seen := _IDXKILL_Real()
	AssertEqual("9", Seen["hotkey_slots"], "Ctrl+1 to Ctrl+9, never Ctrl+0")
	AssertEqual("user9", Seen["hotkey_last"])
}

_IDXKILL_ProbeThrottle() {
	Seen := _IDXKILL_Real()
	AssertEqual("1", Seen["probe_at_100000"], "the first probe runs")
	AssertEqual("0", Seen["probe_at_102999"], "one millisecond short of the floor")
	AssertEqual("1", Seen["probe_at_103000"], "the floor is three seconds")
}

_IDXKILL_ProbeCadence() {
	Seen := _IDXKILL_Real()
	AssertEqual("1", Seen["health_timers"], "one health timer is armed")
	AssertEqual("10000", Seen["health_period"], "a dead daemon shows within ten seconds")
}

_IDXKILL_MissingDefaultKeepsTheValue() {
	AssertEqual("777", _IDXKILL_Sentinel()["interval_kept"], "a default the file lacks changes nothing")
}

_IDXKILL_ProbeIdleLimit() {
	AssertEqual(String(60 * 1000), _IDXKILL_Real()["idle_limit"], "a minute without a key or a click stops the probes")
}

Test("idxkill: a missing shared default keeps the value in place", _IDXKILL_MissingDefaultKeepsTheValue)
Test("idxkill: health probes stop after a minute without input", _IDXKILL_ProbeIdleLimit)
Test("idxkill: every shared default lands under its menu key", _IDXKILL_SharedValuesLand)
Test("idxkill: the loaded menu state holds no nameless entry", _IDXKILL_EveryKeyIsNamed)
Test("idxkill: the request interval default lands under its menu key", _IDXKILL_IntervalLands)
Test("idxkill: an out-of-range shared port refuses the load", _IDXKILL_InvalidPortRefusesTheLoad)
Test("idxkill: nothing is chosen before the saved settings load", _IDXKILL_NothingIsChosenBeforeSettings)
Test("idxkill: the request interval matches the shared defaults file", _IDXKILL_IntervalMatchesSharedFile)
Test("idxkill: the freshly loaded state is not the user's", _IDXKILL_StateIsNotYetTheUsers)
Test("idxkill: nine profiles get a number shortcut", _IDXKILL_NineProfileShortcuts)
Test("idxkill: health probes keep a three second floor", _IDXKILL_ProbeThrottle)
Test("idxkill: the health timer runs every ten seconds", _IDXKILL_ProbeCadence)
