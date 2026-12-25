; tests/unit/ai/ui_mutation/actions_fixture.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions fixture
; DESCRIPTION:
; Owns every global the action handlers read or write: a private configuration
; file, a full tray state, a recording build coordinator, log and notification
; capture. Close restores all of it and retires every timer a handler armed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Lifetime =======
; ===========================
; ===========================

_AMA_Menu() {
	return Map(
		"enabled", true, "backend", "ollama", "ollama_port", 11435,
		"model", "ama-model", "profile_id", "basic", "user_profiles", [],
		"n_predictions", 3, "min_words", 2, "max_words", 12,
		"debounce_ms", 250, "min_request_interval_ms", 300, "ctx_chars", 800,
		"temperature", "0.70", "instant_on_word_end", true, "after_hotstring", true,
		"reset_on_nav", true, "disable_url_bars", false, "disable_password_fields", false,
		"disabled_apps", [], "show_info_bar", true, "streaming", true,
		"show_all_at_once", false, "pred_indent", 1, "auto_raise_temp", true,
		"nav_modifiers", "", "val_modifiers", "", "inline_autotype", false,
		"app_profile_overrides", Map(), "auto_profile_for_model", false,
		"onboarding_seen", false, "bridge_pending", false, "bootstrap_pending", false,
		"api_entries", [], "api_entry_id", "")
}

_AMA_Features() {
	return Map("llm", Map(
		"enabled", true,
		"models", Map("ollama", "ama-model", "selected", "ollama"),
		"profiles", Map("active", "basic", "num_predictions", 3,
			"auto_profile_for_model", false),
		"generation", Map("temperature", 0.7, "min_words", 2, "max_words", 12,
			"context_length", 800, "auto_raise_temp", true, "reset_on_nav", true),
		"display", Map("show_info_bar", true, "streaming", true,
			"streaming_multi", true, "pred_indent", 1),
		"trigger", Map("debounce_ms", 250, "min_request_interval_ms", 300,
			"instant_on_word_end", true, "after_hotstring", true,
			"inline_autotype", false, "url_bar_filter_enabled", false,
			"secure_filter_enabled", false),
		"navigation", Map("val_modifiers", [])))
}

_AMA_FreshCoordinator() {
	return {requested_generation: 0, committed_generation: 0, settled_generation: 0,
		terminal_required_generation: 0, bound_path: "", bound_path_key: "",
		reload_required: false, timer_armed: false, reported_failure_generation: 0}
}

_AMA_Open(Extra := "") {
	static Sequence := 0
	global Features, _LLM_Menu, ConfigurationFile, _LLM_Engine, LLM_PROFILE_HOTKEY_LIMIT
	global _LLM_MenuBuildCoordinator, _LOGGER_TEST_SINK, _NotifierDisplaySink
	global _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_DEDUP_KEY
	global _LLM_Deps_State, _LLM_Deps_Checking, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	global _DriverInputInitPending, _DriverReady, _ConfigBootReadFailed, _SaveFullConfigReady
	global _LLM_Bridge_Active, _PrefixInputHook
	global _LLM_Menu_DeleteReconcilePending, LLM_HEALTH_PROBE_IDLE_MAX_MS
	global LLM_HEALTH_PROBE_INTERVAL_MS, LLM_HEALTH_PROBE_THROTTLE_MS
	H := {Builds: [], Logs: [], Notices: [], Dialogs: [], Saved: Map()}
	H.HadReconcile := IsSet(_LLM_Menu_DeleteReconcilePending)
	H.Reconcile := H.HadReconcile ? _LLM_Menu_DeleteReconcilePending : 0
	H.HadIdle := IsSet(LLM_HEALTH_PROBE_IDLE_MAX_MS), H.Idle := H.HadIdle ? LLM_HEALTH_PROBE_IDLE_MAX_MS : 0
	H.HadInterval := IsSet(LLM_HEALTH_PROBE_INTERVAL_MS), H.Interval := H.HadInterval ? LLM_HEALTH_PROBE_INTERVAL_MS : 0
	H.HadThrottle := IsSet(LLM_HEALTH_PROBE_THROTTLE_MS), H.Throttle := H.HadThrottle ? LLM_HEALTH_PROBE_THROTTLE_MS : 0
	global KeyboardShortcutAssignments
	H.HadShortcuts := IsSet(KeyboardShortcutAssignments)
	H.Shortcuts := H.HadShortcuts ? KeyboardShortcutAssignments : 0
	KeyboardShortcutAssignments := Map()
	global LLM_MENU_INDENT_OPTIONS
	H.HadIndent := IsSet(LLM_MENU_INDENT_OPTIONS), H.Indent := H.HadIndent ? LLM_MENU_INDENT_OPTIONS : 0
	LLM_MENU_INDENT_OPTIONS := [-7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7]
	global KEYBOARD_SHORTCUT_DEFAULTS, LLM_INSTALLED_CACHE_TTL_MS
	H.HadDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS)
	H.Defaults := H.HadDefaults ? KEYBOARD_SHORTCUT_DEFAULTS : 0
	KEYBOARD_SHORTCUT_DEFAULTS := Map()
	H.Ttl := LLM_INSTALLED_CACHE_TTL_MS
	; A recent cache stamp keeps an incidental probe from starting.
	LLM_INSTALLED_CACHE_TTL_MS := 60000
	_LLM_Menu_DeleteReconcilePending := Map()
	LLM_HEALTH_PROBE_IDLE_MAX_MS := 0x7FFFFFFF
	LLM_HEALTH_PROBE_INTERVAL_MS := 60000
	LLM_HEALTH_PROBE_THROTTLE_MS := 3000
	Keep(Name, Value) => H.Saved[Name] := Value
	Keep("features", Features), Keep("menu", _LLM_Menu), Keep("path", ConfigurationFile)
	Keep("engine", _LLM_Engine.Clone()), Keep("coordinator_menu", _LLM_MenuBuildCoordinator)
	Keep("sink", _LOGGER_TEST_SINK), Keep("notifier", _NotifierDisplaySink)
	Keep("debug", _LOGGER_DEBUG_ENABLED), Keep("info", _LOGGER_INFO_ENABLED)
	Keep("deps", _LLM_Deps_State), Keep("checking", _LLM_Deps_Checking)
	Keep("bridge", _LLM_Bridge_Active)
	Keep("tags_at", _LLM_InstalledTagsCacheAt)
	Keep("suspended", A_IsSuspended), Keep("critical", A_IsCritical)
	Keep("save_state", _ConfigFullSaveCoordinator())
	H.HadTags := IsSet(_LLM_InstalledTagsCache), H.Tags := H.HadTags ? _LLM_InstalledTagsCache : 0
	H.HadPending := IsSet(_DriverInputInitPending), H.Pending := H.HadPending ? _DriverInputInitPending : 0
	H.HadReady := IsSet(_DriverReady), H.Ready := H.HadReady ? _DriverReady : 0
	H.HadSaveReady := IsSet(_SaveFullConfigReady), H.SaveReady := H.HadSaveReady ? _SaveFullConfigReady : 0
	H.HadHook := IsSet(_PrefixInputHook), H.Hook := H.HadHook ? _PrefixInputHook : 0
	H.HadBootFailed := IsSet(_ConfigBootReadFailed), H.BootFailed := H.HadBootFailed ? _ConfigBootReadFailed : 0
	H.HadLimit := IsSet(LLM_PROFILE_HOTKEY_LIMIT), H.Limit := H.HadLimit ? LLM_PROFILE_HOTKEY_LIMIT : 0

	Suspend(false)
	Critical("Off")
	_DriverInputInitPending := false
	_ConfigBootReadFailed := false
	LLM_PROFILE_HOTKEY_LIMIT := 9
	_LOGGER_DEBUG_ENABLED := true
	_LOGGER_INFO_ENABLED := true
	_LOGGER_DEDUP_KEY := ""
	_ConfigFullSaveCoordinator(_AMA_FreshCoordinator())
	LoggerSetTestSink(_AMA_StaleCheckSink.Bind(H))
	; Every dialog is recorded and answered No.
	TestMsgBoxResponder((Text, Title, *) => (H.Dialogs.Push({Text: Text, Title: Title}), "No"))
	NotifierSetDisplaySink((Message, Title, Flag) =>
		(H.Notices.Push({Message: Message, Title: Title, Flag: Flag}), 1))
	Coordinator := LLMMenuBuildCoordinator(
		(*) => H.Builds.Push(_LLM_MenuBuildCoordinator.LatestReason),
		(*) => false, (*) => 0)
	_LLM_MenuBuildCoordinator := Coordinator

	H.Root := A_Temp . "\ergopti_ama_" . DllCall("GetCurrentProcessId", "uint") . "_" . A_TickCount . "_" . ++Sequence
	DirCreate(H.Root)
	H.Path := H.Root . "\config.toml"
	ConfigurationFile := H.Path
	ConfigMigrateBoot(H.Path)
	_AMA_WriteConfig(H, Extra)
	Features := _AMA_Features()
	_LLM_Menu := _AMA_Menu()
	return H
}

; Writes a current-schema private configuration holding Extra.
_AMA_WriteConfig(H, Extra := "") {
	try FileDelete(H.Path)
	FileAppend("_meta.schema_version = " . ConfigMigrateCurrentVersion() . "`n" . Extra, H.Path, "UTF-8-RAW")
}

_AMA_Close(H) {
	global Features, _LLM_Menu, ConfigurationFile, _LLM_Engine, LLM_PROFILE_HOTKEY_LIMIT
	global _LLM_MenuBuildCoordinator, _LOGGER_TEST_SINK, _NotifierDisplaySink
	global _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_DEDUP_KEY
	global _LLM_Deps_State, _LLM_Deps_Checking, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	global _DriverInputInitPending, _DriverReady, _ConfigBootReadFailed, _SaveFullConfigReady
	global _LLM_Bridge_Active, _PrefixInputHook, _LLM_Deps_Epoch
	global _LLM_Menu_DeleteReconcilePending, LLM_HEALTH_PROBE_IDLE_MAX_MS
	global LLM_HEALTH_PROBE_INTERVAL_MS, LLM_HEALTH_PROBE_THROTTLE_MS
	Saved := H.Saved
	TestMsgBoxResponder("")
	global KEYBOARD_SHORTCUT_DEFAULTS, LLM_INSTALLED_CACHE_TTL_MS
	KEYBOARD_SHORTCUT_DEFAULTS := H.HadDefaults ? H.Defaults : unset
	LLM_INSTALLED_CACHE_TTL_MS := H.Ttl
	; No probe a test dispatched may stay owned.
	LLM_AuxRetirePrefix("menu_")
	global LLM_MENU_INDENT_OPTIONS
	LLM_MENU_INDENT_OPTIONS := H.HadIndent ? H.Indent : unset
	global KeyboardShortcutAssignments
	KeyboardShortcutAssignments := H.HadShortcuts ? H.Shortcuts : unset
	; Retire what a handler armed before the globals it reads go back.
	SetTimer(_LLM_Menu_FireHealthProbe, 0)
	SetTimer(_SaveFullConfigDeferred, 0)
	LLM_Menu_BackendLifecycleInvalidate(false)
	_LLM_Deps_Epoch += 1
	Suspend(Saved["suspended"])
	Features := Saved["features"], _LLM_Menu := Saved["menu"], ConfigurationFile := Saved["path"]
	_LLM_Engine.Clear()
	for Key, Value in Saved["engine"]
		_LLM_Engine[Key] := Value
	_LLM_MenuBuildCoordinator := Saved["coordinator_menu"]
	_LOGGER_TEST_SINK := Saved["sink"], _NotifierDisplaySink := Saved["notifier"]
	_LOGGER_DEBUG_ENABLED := Saved["debug"], _LOGGER_INFO_ENABLED := Saved["info"]
	_LOGGER_DEDUP_KEY := ""
	_LLM_Deps_State := Saved["deps"], _LLM_Deps_Checking := Saved["checking"]
	_LLM_Bridge_Active := Saved["bridge"]
	_LLM_InstalledTagsCacheAt := Saved["tags_at"]
	_ConfigFullSaveCoordinator(Saved["save_state"])
	_LLM_InstalledTagsCache := H.HadTags ? H.Tags : unset
	_DriverInputInitPending := H.HadPending ? H.Pending : unset
	_DriverReady := H.HadReady ? H.Ready : unset
	_SaveFullConfigReady := H.HadSaveReady ? H.SaveReady : unset
	_PrefixInputHook := H.HadHook ? H.Hook : unset
	_ConfigBootReadFailed := H.HadBootFailed ? H.BootFailed : unset
	LLM_PROFILE_HOTKEY_LIMIT := H.HadLimit ? H.Limit : unset
	_LLM_Menu_DeleteReconcilePending := H.HadReconcile ? H.Reconcile : unset
	LLM_HEALTH_PROBE_IDLE_MAX_MS := H.HadIdle ? H.Idle : unset
	LLM_HEALTH_PROBE_INTERVAL_MS := H.HadInterval ? H.Interval : unset
	LLM_HEALTH_PROBE_THROTTLE_MS := H.HadThrottle ? H.Throttle : unset
	Critical(Saved["critical"])
	try DirDelete(H.Root, true)
}





; The install check is a 50 ms timer that pings the daemon. Staling its epoch on
; the line logged just before it is armed means no worker can ever start,
; however long the host takes.
_AMA_StaleCheckSink(H, Line) {
	global _LLM_Deps_Epoch
	H.Logs.Push(Line)
	if InStr(Line, "Scheduling async Ollama reachability check")
		_LLM_Deps_Epoch += 1
}





; ============================
; ============================
; ======= 2/ Observers =======
; ============================
; ============================

; Number of captured log lines holding Needle.
_AMA_Logged(H, Needle) {
	Count := 0
	for Line in H.Logs {
		if InStr(Line, Needle, true)
			Count += 1
	}
	return Count
}

_AMA_Forget(H) {
	global _LOGGER_DEDUP_KEY
	_LOGGER_DEDUP_KEY := ""
	H.Logs.Length := 0
	H.Builds.Length := 0
	H.Notices.Length := 0
	H.Dialogs.Length := 0
}

_AMA_Disk(H) {
	return TOML_ParseDocument(FSReadUtf8Exact(H.Path))
}

; The persisted value at a dotted path, the manifest default when omitted.
_AMA_Persisted(H, Path) {
	Read := _TOML_DocumentLookup(ConfigTomlSourceDocument(FSReadUtf8Exact(H.Path)), StrSplit(Path, "."))
	Value := Read["found"] ? Read["value"] : ManifestDefaultFor(Path)
	return Value is TOML_Bool ? Value.Value : Value
}

_AMA_Epoch() {
	global _LLM_BackendLifecycleEpoch
	return _LLM_BackendLifecycleEpoch
}

; Polls Check until true or the deadline; returns the final verdict.
_AMA_Await(Check) {
	Started := A_TickCount
	while !Check.Call() {
		if TickElapsed(Started) > TEST_NATIVE_SETTLE_TIMEOUT_MS
			return false
		Sleep(10)
	}
	return true
}

; A tray state whose engine and private file agree, as the sourced rows require.
_AMA_Admit(H) {
	global _LLM_Menu, _LLM_Engine
	_AMA_WriteConfig(H, '[llm]`nenabled = true`n[llm.models]`nselected = "ollama"`n'
		. "[llm.profiles]`nnum_predictions = 3`n"
		. "[llm.display]`nshow_info_bar = true`npred_indent = 1`nstreaming_multi = true`n"
		. "[llm.trigger]`nurl_bar_filter_enabled = false`nsecure_filter_enabled = false`n"
		. "[private]`nfuture = 42`n")
	for Key in ["enabled", "backend", "show_info_bar", "pred_indent", "n_predictions",
			"show_all_at_once", "disable_url_bars", "disable_password_fields"]
		_LLM_Engine[Key] := _LLM_Menu[Key]
}
