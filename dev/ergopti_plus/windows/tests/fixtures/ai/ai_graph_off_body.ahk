; tests/fixtures/ai/ai_graph_off_body.ahk

; ==============================================================================
; MODULE: AI-Off Port Cases
; DESCRIPTION:
; Runs ai/graph_off.ahk beside recording stand-ins, in a private child: it
; defines the names of the AI runtime, so it cannot load in the test runner.
; ==============================================================================

#Requires AutoHotkey v2.0

global Features := Map("llm", Map())
global LLM_AGENT_SETTING_KEYS := ["agent_mode", "agent_model"]
global LLM_AGENT_MODES := ["off", "auto", "manual"]
global AI_OFF_MF_GRAYED := 3
global _LOGO_Snapshot := false
global _LOGO_Rendered := []
global _LOGO_Renders := 0

class ConfigLeaf {
	static AGENT_MODE := "agent_mode"
}

TrayMenuNew() => "empty menu"
TextPressKey(Key, Modifiers) => _LOCH_Note("press " . Key . " " . Modifiers.Length)
_PrefixCommitInputContext(Transaction, Keep) => (_LOCH_Note("commit " . Transaction . " " . Keep), {Id: 7})
_LSCResetFrom(Keys) => _LOCH_Note("layer reset " . Keys.Length)
_PrefixFinishInputContext(Commit) => _LOCH_Note("finish " . Commit.Id)
ManifestDefaultFor(Path) => "default of " . Path
t(Key) => "<" . Key . ">"
TrayMenuStage_Add(Title, Handle) => _LOCH_Note("stage " . Title . " " . Handle)
LoggerWarn(Tag, Text, Values*) => _LOCH_Note("warn " . Tag)
LoggerInfo(Tag, Text, Values*) => _LOCH_Note("info " . Tag)
TOML_Bool(Value) => "toml " . Value
KeyboardShortcutsFollowAiSwitch() => _LOCH_Note("shortcuts follow")
AiOffVariant_CommitAndReload(Key, Value, Row*) => _LOCH_Note("save " . Key . "=" . Value)

AiOffVariant_ReadSnapshot() {
	global _LOGO_Snapshot
	_LOCH_Note("read")
	return _LOGO_Snapshot
}

AiOffVariant_RenderMenu(Rows, LiveFn) {
	global _LOGO_Rendered, _LOGO_Renders
	_LOGO_Rendered := [Rows, LiveFn], _LOGO_Renders += 1
	return "menu of " . Rows.Length
}

; Starts a case on a fresh port with this snapshot; false means none serves the start.
_LOGO_Fresh(Snapshot := false) {
	global _LOGO_Snapshot, _AiGraphOffSnapshot, _LLM_Menu, _LLM_Menu_InTray, _LLM_Menu_RuntimeActivated
	_LOGO_Snapshot := Snapshot, _AiGraphOffSnapshot := false, _LLM_Menu := Map("enabled", false)
	_LLM_Menu_InTray := false, _LLM_Menu_RuntimeActivated := false
	_LOCH_Take()
}

_LOGO_Recorded(State := 0) {
	return Map("n_predictions", 5, "prompt", [Map("value", "a", "label", "A"), Map("value", "b", "label", "B")],
		"vision", [Map("value", "v", "label", "V")], "llm", [{depth: 0, state: State, label: "Enable"}, {depth: 0, state: 0, label: "Other"}],
		"agent", [{depth: 0, state: 0, label: "Mode"}])
}

_LOGO_Idle() {
	_LOCH_Equal(true, AiGraph_IsOff())
	for Answer in [[LLM_Tooltip_GetText, ""], [LLM_Tooltip_TryAcceptTab, false], [LLM_Engine_LiveIsActive, false], [LLM_OllamaCancelWarmupRetry, true],
			[LLM_Deps_PrepareShutdown, true], [_LLM_Bridge_ApplyBufferEdit, ""], [LLM_Ollama_LoadDefaults, true], [LLM_Menu_AiEnabled, false],
			[LLM_Menu_RequestBuild, false]]
		_LOCH_Equal(Answer[2], Answer[1].Call(), Answer[1].Name)
	_LOCH_Equal(false, LLM_Engine_LiveStop("pause"), "nothing live to stop")
	_LOCH_Equal(false, OllamaNativeIdentityReady(Map(), Map()), "no server is trusted")
	for Quiet in [LLM_Tooltip_Hide, LLM_Engine_CancelTimer, LLM_Engine_StopGeneration, _LLM_PointerWatch_Start, _LLM_PointerWatch_Stop, LLM_Bridge_Stop,
			LLMApiLoadTimings]
		Quiet.Call()
	LLM_Tooltip_ReportTabRefusal("gate")
	_LOCH_Equal(0, LLM_Menu_BuildSavedOpts().Count, "nothing is restored")
	_LOCH_Equal("", _LOCH_Take(), "and nothing was asked of the driver")
	_LOCH_Equal(false, LLM_Tooltip_FireTabOrAccept(["shift"]))
	_LOCH_Equal("press Tab 1", _LOCH_Take(), "Tab stays a Tab, with its modifier")
	_LOCH_Equal(false, _LLM_Bridge_Active)
	_LOCH_Equal(0, _LLM_ManagedBootstrap)
	_LOCH_Equal(0, _OllamaIdentityPendingHandles.Count)
	_LOCH_Equal("", LLM_OLLAMA_BASE_URL)
	_LOCH_Equal(false, _LLM_Menu["enabled"])
	_LOCH_Equal("empty menu", _LLM_Menu_Handle)
	_LOCH_Equal("0000", _LLM_Menu_InTray . _LLM_Menu_Loaded . _LLM_Menu_RuntimeActivated . _LLM_Menu_FirstRestoreHotkeysDeferred,
		"no menu, no setting and no runtime are there at first")
}

_LOGO_Refused() {
	for Fn in [LLM_Menu_TriggerPrediction, LLM_Menu_StopLiveMode, LLM_Agent_ToggleAuto, LLM_Agent_TriggerCommand, LLM_Agent_TriggerSelection,
			LLM_ModelBrowser_Show, LLM_Menu_TriggerPredictionWith.Bind("p"), LLM_Menu_ToggleLiveMode.Bind("p"), LLM_Tone_Trigger.Bind(1, 1),
			LLM_Vision_Trigger.Bind("k", "v"), LLM_Translate_Trigger.Bind("fr")] {
		Name := ["LLM_Menu_TriggerPrediction", "LLM_Menu_StopLiveMode", "LLM_Agent_ToggleAuto", "LLM_Agent_TriggerCommand", "LLM_Agent_TriggerSelection",
			"LLM_ModelBrowser_Show", "LLM_Menu_TriggerPredictionWith", "LLM_Menu_ToggleLiveMode", "LLM_Tone_Trigger", "LLM_Vision_Trigger",
			"LLM_Translate_Trigger"][A_Index]
		_LOCH_Throws(Fn, Error, Name . " ran with the AI runtime out of the parse; the action gate refuses AI actions while the AI is off.", Name)
	}
	for Fn in [LLM_Tooltip_GetAcceptSnapshot, _LLM_Automation_Accept.Bind(0)]
		_LOCH_Throws(Fn, Error, "No AI prediction exists while the AI runtime is not loaded.", "no prediction")
}

_LOGO_Recovery() {
	Critical("Off")
	_LOCH_Throws(_LLM_Bridge_RecoverInjectedState.Bind(1), Error, "LLM injected-text recovery requires a Critical output transaction.", "interruptible")
	Critical("On")
	Finish := _LLM_Bridge_RecoverInjectedState(1)
	Critical("Off")
	_LOCH_Equal("commit 0 0 | layer reset 0", _LOCH_Take(), "the prefix context, then the layer")
	Finish.Call()
	_LOCH_Equal("finish 7", _LOCH_Take())
	_AiGraphOff_FinishRecovery(0)
	_LOCH_Equal("", _LOCH_Take(), "nothing committed, nothing to finish")
}

_LOGO_Settings() {
	global Features
	Features := Map("llm", Map("agent_mode", "auto"))
	_LOCH_Equal("auto", LLM_Agent_Setting("agent_mode"))
	_LOCH_Equal("default of llm.agent_model", LLM_Agent_Setting("agent_model"), "a key the file lacks")
	for Key in ["other", "Agent_Mode"]
		_LOCH_Throws(LLM_Agent_Setting.Bind(Key), ValueError, "LLM_Agent_Setting: unknown agent setting " . Key . ".", Key)
}

_LOGO_Menus() {
	global _LOGO_Rendered, _LOGO_Renders, _LLM_Menu, _LLM_Menu_Handle
	_LOGO_Fresh(_LOGO_Recorded())
	_LOGO_Renders := 0
	LLM_Menu_Init(Map(), false)
	_LOCH_Equal("read | stage <menu.llm.title> menu of 2", _LOCH_Take(), "the recorded menu is staged")
	_LOCH_Equal(5, _LLM_Menu["n_predictions"])
	_LOCH_Equal("menu of 2", _LLM_Menu_Handle)
	_LOGO_Rendered[2].Call(["Enable"]).Call()
	_LOCH_Equal("save enabled=toml 1", _LOCH_Take(), "the switch turns the AI on")
	for Path in [["Other"], ["Enable", "Other"], ["Other", "Enable"]]
		_LOCH_Equal(0, _LOGO_Rendered[2].Call(Path), "another row is dead")
	LLM_Menu_Init()
	_LOCH_Equal("stage <menu.llm.title> menu of 2 | shortcuts follow | info LLM", _LOCH_Take(), "staged again without a new reading")
	_LOCH_Equal(1, _LOGO_Renders, "nor a second menu")
	_LOCH_Equal(false, LLM_Menu_ActivateRuntime(), "activated once")
	_LOCH_Equal("", _LOCH_Take())
	_LOGO_Fresh(_LOGO_Recorded(3))
	LLM_Menu_Init(Map(), false)
	_LOCH_Equal(0, _LOGO_Rendered[2].Call(["Enable"]), "a switch greyed in the full menu stays so")
	_LOGO_Fresh(_LOGO_Recorded())
	_LOCH_Equal(true, LLM_Menu_ActivateRuntime())
	_LOCH_Equal("a — A`nb — B", LLM_Menu_PromptChoicesText())
	_LOCH_Equal("v — V", LLM_Vision_BackendChoicesText())
	_LOCH_Equal(2, LLM_Menu_PromptChoices().Length)
	_LOCH_Equal(1, LLM_Vision_BackendChoices().Length)
}

_LOGO_Agent() {
	global _LOGO_Rendered
	_LOGO_Fresh(_LOGO_Recorded())
	_LOCH_Equal("menu of 1", LLM_Agent_MenuBuild())
	_LOCH_Take()
	Live := _LOGO_Rendered[2]
	Live.Call(["Mode", "<menu.agent.mode_auto>"]).Call()
	_LOCH_Equal("save agent_mode=auto", _LOCH_Take())
	Live.Call(["Mode", "<menu.agent.mode_manual>"]).Call()
	_LOCH_Equal("save agent_mode=manual", _LOCH_Take())
	Live.Call(["Mode", "<menu.agent.mode_off>"]).Call("row", 1)
	_LOCH_Equal("", _LOCH_Take(), "the current mode saves nothing")
	for Path in [["Mode"], ["Mode", "other"], ["a", "b", "<menu.agent.mode_auto>"]]
		_LOCH_Equal(0, Live.Call(Path), "another row is dead")
}

_LOGO_NoSnapshot() {
	global _LOGO_Rendered, _LLM_Menu
	_LOGO_Fresh()
	LLM_Menu_Init(Map(), false)
	_LOCH_Equal("read | warn AiOffVariant | stage <menu.llm.title> menu of 1", _LOCH_Take())
	Row := _LOGO_Rendered[1][1]
	_LOCH_Equal("0 0 <menu.llm.enable>", Row.depth . " " . Row.state . " " . Row.label, "the switch alone")
	_LOGO_Rendered[2].Call(["<menu.llm.enable>"]).Call()
	_LOCH_Equal("save enabled=toml 1", _LOCH_Take(), "and it works")
	_LOCH_Equal(1, _LLM_Menu["n_predictions"])
	_LOCH_Equal("", LLM_Menu_PromptChoicesText() . LLM_Vision_BackendChoicesText())
	_LOCH_Equal("menu of 0", LLM_Agent_MenuBuild())
}

for _LOGO_Row in [["idle", _LOGO_Idle], ["refused", _LOGO_Refused], ["recovery", _LOGO_Recovery], ["settings", _LOGO_Settings], ["menus", _LOGO_Menus],
	["agent", _LOGO_Agent], ["bare", _LOGO_NoSnapshot]]
	_LOCH_Case(_LOGO_Row[1], _LOGO_Row[2])
_LOCH_RunAll()
