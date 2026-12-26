; tests/unit/ai/ui_mutation/test_agentinit_init_restore.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu state restore
; DESCRIPTION:
; The published snapshot, the AI switch, the saved-option restore and the boot
; port of ai/ui/menu/init.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A published menu state holding every persisted field, detached from the suite's.
_AIR_State() {
	global _LLM_Menu
	State := LLM_Menu_DeepClone(_LLM_Menu)
	for Key, Value in Map("enabled", false, "backend", "ollama", "model", "m0", "profile_id", "basic",
		"temperature", "0.10", "nav_modifiers", "", "val_modifiers", "alt", "api_entry_id", "",
		"agent_system1", "", "agent_system2", "", "agent_mode", "off", "while_hotstring_tooltip", "keep",
		"n_predictions", 3, "min_words", 3, "max_words", 15, "debounce_ms", 500,
		"min_request_interval_ms", 300, "ctx_chars", 500, "pred_indent", 0, "ollama_port", 11435,
		"streaming", false, "disabled_apps", [], "agent_disabled_apps", [], "user_profiles", [],
		"app_profile_overrides", Map())
		State[Key] := Value
	return State
}

; Runs Body with State as the published menu, then restores the owners.
_AIR_WithMenu(State, Loaded, Body) {
	global _LLM_Menu, _LLM_Menu_Loaded
	SavedMenu := _LLM_Menu, SavedLoaded := _LLM_Menu_Loaded
	try {
		_LLM_Menu := State
		_LLM_Menu_Loaded := Loaded
		Body.Call()
	} finally {
		_LLM_Menu := SavedMenu
		_LLM_Menu_Loaded := SavedLoaded
	}
}

class _AIR_CriticalProbe extends Map {
	Get(Key, Default*) {
		this.Observed := A_IsCritical
		return super.Get(Key, Default*)
	}
}





; ======================================
; ======================================
; ======= 2/ Snapshot and switch =======
; ======================================
; ======================================

_AIR_SnapshotUnavailable(Loaded, State) {
	_AIR_WithMenu(State, Loaded, _Body)
	_Body() {
		Snapshot := LLM_Menu_HealthSnapshot()
		AssertEqual(1, Snapshot.Count, "an unpublished menu reports nothing else")
		AssertEqual(0, Snapshot["available"])
	}
}
Test("agentinit: the health snapshot is unavailable before the restore",
	_AIR_SnapshotUnavailable.Bind(false, Map("enabled", true)))
Test("agentinit: the health snapshot is unavailable without a menu state",
	_AIR_SnapshotUnavailable.Bind(true, ""))

_AIR_SnapshotValues() {
	State := _AIR_CriticalProbe("enabled", "yes", "backend", "api", "profile_id", "legal",
		"model", "m-1", "n_predictions", 7, "streaming", 0)
	_AIR_WithMenu(State, true, _Body.Bind(State))
	_Body(State) {
		Previous := Critical("Off")
		try {
			Snapshot := LLM_Menu_HealthSnapshot()
			After := A_IsCritical
		} finally Critical(Previous)
		AssertEqual(0, After, "the caller's Critical setting is restored")
		Assert(State.Observed != 0, "the fields are read under one Critical section")
		AssertEqual(7, Snapshot.Count)
		AssertEqual(1, Snapshot["available"])
		AssertTrue(Snapshot["enabled"] == 1, "the switch is published as a Boolean")
		AssertEqual("api", Snapshot["backend"])
		AssertEqual("legal", Snapshot["profile_id"])
		AssertEqual("m-1", Snapshot["model"])
		AssertEqual(7, Snapshot["n_predictions"])
		AssertEqual(0, Snapshot["streaming"])
	}
}
Test("agentinit: the health snapshot publishes the menu's own values atomically", _AIR_SnapshotValues)

_AIR_SnapshotDefaults() {
	_AIR_WithMenu(Map(), true, _Body)
	_Body() {
		Snapshot := LLM_Menu_HealthSnapshot()
		AssertEqual(1, Snapshot["available"])
		AssertEqual(0, Snapshot["enabled"])
		AssertEqual("unknown", Snapshot["backend"])
		AssertEqual("unknown", Snapshot["profile_id"])
		AssertEqual("n/a", Snapshot["model"])
		AssertEqual("n/a", Snapshot["n_predictions"])
		AssertEqual("n/a", Snapshot["streaming"])
	}
}
Test("agentinit: the health snapshot names the missing values", _AIR_SnapshotDefaults)

_AIR_AiEnabled() {
	for Vector in [[Map(), 0], [Map("enabled", false), 0], [Map("enabled", true), 1],
		[Map("enabled", "on"), 1], [Map("enabled", ""), 0], ["not a map", 0]] {
		_AIR_WithMenu(Vector[1], false, _Body.Bind(Vector[2]))
		_Body(Expected) {
			Enabled := LLM_Menu_AiEnabled()
			AssertEqual("Integer", Type(Enabled))
			AssertEqual(Expected, Enabled)
		}
	}
}
Test("agentinit: the AI switch is on only for a published enabled state", _AIR_AiEnabled)





; ================================
; ================================
; ======= 3/ Saved options =======
; ================================
; ================================

_AIR_RestoreOnce() {
	State := _AIR_State()
	_AIR_WithMenu(State, true, _Refused.Bind(State))
	_Refused(State) {
		AssertEqual(0, _LLM_Menu_RestoreSavedOptsOnce(Map("model", "late")) ? 1 : 0)
		AssertEqual("m0", State["model"], "a restored menu is never replayed")
	}
	_AIR_WithMenu(State, false, _First.Bind(State))
	_First(State) {
		AssertEqual(1, _LLM_Menu_RestoreSavedOptsOnce(Map("model", "boot")) ? 1 : 0)
		AssertEqual("boot", State["model"])
	}
}
Test("agentinit: saved options are restored only while the menu is not loaded", _AIR_RestoreOnce)

_AIR_RestoreTypeErrors() {
	for Vector in [["x", Map(), "The LLM menu state must be a Map."],
		[Map(), "x", "LLM saved options must be a Map."]] {
		Message := ""
		try _LLM_Menu_RestoreSavedOpts(Vector[1], Vector[2])
		catch TypeError as Err
			Message := Err.Message
		AssertEqual(Vector[3], Message)
	}
}
Test("agentinit: the restore rejects a non-Map state or options", _AIR_RestoreTypeErrors)

; One field of every persisted group: the normalized value is installed.
_AIR_RestoreAccepted() {
	global _LLM_Menu
	State := _AIR_State()
	State["backend"] := "ollama"
	Saved := Map("model", "m2", "temperature", "0.5", "ollama_port", "12001", "n_predictions", 5.0,
		"enabled", 1, "streaming", 1, "disabled_apps", ["Slack.EXE"], "agent_mode", "action",
		"app_profile_overrides", Map("code.exe", "raw"))
	AssertEqual(1, _LLM_Menu_RestoreSavedOpts(State, Saved) ? 1 : 0)
	for Key in ["temperature", "disabled_apps", "app_profile_overrides", "ollama_port", "n_predictions"]
		AssertTrue(LLM_Option_TryNormalize(Key, Saved[Key], &Normalized), Key)
	AssertEqual("m2", State["model"])
	AssertTrue(LLM_Option_TryNormalize("temperature", "0.5", &Temperature))
	AssertTrue(State["temperature"] == Temperature)
	AssertEqual("Integer", Type(State["ollama_port"]))
	AssertEqual(12001, State["ollama_port"])
	AssertEqual("Integer", Type(State["n_predictions"]))
	AssertEqual(5, State["n_predictions"])
	AssertEqual(1, State["enabled"])
	AssertEqual(1, State["streaming"], "Ollama keeps streaming")
	AssertEqual("slack.exe", State["disabled_apps"][1])
	AssertEqual("action", State["agent_mode"])
	AssertEqual(1, State["app_profile_overrides"].Count)
	AssertEqual("raw", State["app_profile_overrides"]["code.exe"])
}
Test("agentinit: the restore installs the normalized value of every persisted group", _AIR_RestoreAccepted)

_AIR_RestoreAbsentAndStreaming() {
	State := _AIR_State()
	Before := LLM_Menu_DeepClone(State)
	AssertEqual(1, _LLM_Menu_RestoreSavedOpts(State, Map()) ? 1 : 0)
	for Key, Value in Before {
		if !IsObject(Value)
			AssertTrue(State[Key] == Value, "an absent option keeps the state's own " . Key)
	}
	AssertEqual(0, State["disabled_apps"].Length)
	State["streaming"] := true
	State["backend"] := "api"
	_LLM_Menu_RestoreSavedOpts(State, Map())
	AssertEqual(0, State["streaming"], "a buffered backend cannot keep streaming checked")
}
Test("agentinit: absent options change nothing and streaming follows the backend", _AIR_RestoreAbsentAndStreaming)

_AIR_RestoreRejected(Key, Bad, Reason) {
	State := _AIR_State()
	Before := State[Key]
	_AIA_CaptureLog(_Body)
	_Body(Log) {
		AssertEqual(1, _LLM_Menu_RestoreSavedOpts(State, Map(Key, Bad)) ? 1 : 0)
		AssertTrue(IsObject(Before) ? State[Key] == Before : State[Key] == Before, "the state keeps its own " . Key)
		AssertEqual(1, _AIA_CountLines(Log, "Ignoring persisted '" . Key . "' because " . Reason))
	}
}
for _AIR_Case in [["model", 5, "its scalar type is invalid."],
	["n_predictions", "many", "it is not an integer."],
	["enabled", "yes", "it is not a Boolean."],
	["disabled_apps", "slack.exe", "its array shape is invalid."],
	["app_profile_overrides", "x", "its map shape is invalid."]]
	Test("agentinit: the restore ignores and reports an invalid " . _AIR_Case[1],
		_AIR_RestoreRejected.Bind(_AIR_Case*))

_AIR_RestoreModifiers(Key) {
	global LLM_Defaults
	State := _AIR_State()
	State[Key] := "bogus+"
	Had := IsSet(LLM_Defaults)
	Saved := Had ? LLM_Defaults : 0
	try {
		LLM_Defaults := Map("llm_nav_modifiers", "ctrl", "llm_val_modifiers", "shift")
		_AIA_CaptureLog(_Body)
	} finally {
		LLM_Defaults := Had ? Saved : unset
	}
	_Body(Log) {
		_LLM_Menu_RestoreSavedOpts(State, Map())
		AssertEqual(Key == "nav_modifiers" ? "ctrl" : "shift", State[Key], "the shared default replaces it")
		AssertEqual(1, _AIA_CountLines(Log, "Ignoring invalid persisted " . Key . " value: 'bogus+'."))
		AssertEqual(1, _AIA_CountLines(Log, "Ignoring invalid persisted"), "the valid one is kept")
		AssertEqual(Key == "nav_modifiers" ? "alt" : "", State[Key == "nav_modifiers" ? "val_modifiers" : "nav_modifiers"])
	}
}
Test("agentinit: an invalid navigation modifier returns to the shared default",
	_AIR_RestoreModifiers.Bind("nav_modifiers"))
Test("agentinit: an invalid selection modifier returns to the shared default",
	_AIR_RestoreModifiers.Bind("val_modifiers"))





; ==========================================
; ==========================================
; ======= 4/ Boot port and lifecycle =======
; ==========================================
; ==========================================

_AIR_PortRefusals() {
	for Vector in [["x", "LLM boot state has no Ollama port."], [Map(), "LLM boot state has no Ollama port."],
		[Map("ollama_port", 80), "LLM boot state contains an invalid Ollama port."]] {
		Message := "", Calls := []
		try _LLM_Menu_ApplyOllamaPortAtBoot(Vector[1], (Port) => (Calls.Push(Port), 1))
		catch as Err
			Message := Err.Message
		AssertEqual(Vector[2], Message)
		AssertEqual(0, Calls.Length, "the client is not touched")
	}
	Message := ""
	try _LLM_Menu_ApplyOllamaPortAtBoot(Map("ollama_port", 13000), (Port) => 2)
	catch as Err
		Message := Err.Message
	AssertEqual("The Ollama client refused the validated boot port 13000.", Message)
}
Test("agentinit: the boot port is refused without a valid port or client receipt", _AIR_PortRefusals)

_AIR_PortDefaultClient() {
	Calls := []
	State := Map("ollama_port", "12002")
	Scope := _APDL_SetPort(LLM_Ollama_SetPort, (This, Port) => (Calls.Push(Port), 1))
	try AssertEqual(1, _LLM_Menu_ApplyOllamaPortAtBoot(State) ? 1 : 0)
	finally _APDL_RestorePort(Scope)
	AssertEqual(1, Calls.Length)
	AssertEqual(12002, Calls[1])
	AssertEqual("Integer", Type(State["ollama_port"]))
}
Test("agentinit: the boot port reaches the real Ollama client by default", _AIR_PortDefaultClient)

_AIR_ShouldSchedule() {
	for Vector in [[true, Map("enabled", true), 1], [false, Map("enabled", true), 0],
		[true, Map("enabled", false), 0], [true, Map(), 0], [true, "x", 0]]
		AssertEqual(Vector[3], _LLM_Menu_ShouldScheduleInitialBackendLifecycle(Vector[1], Vector[2]) ? 1 : 0)
}
Test("agentinit: the initial backend lifecycle needs a first restore of an enabled state", _AIR_ShouldSchedule)
