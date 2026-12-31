; ai/graph_off.ahk

; ==============================================================================
; MODULE: AI Runtime Off Port
; DESCRIPTION:
; Stands in for ai/graph.ahk while the AI switch and the agent mode are both
; off (ai/off_variant.ahk selects it): every symbol of the runtime the rest of
; the driver reads without an IsSet guard, with its answer when nothing of the
; AI runs. About a fifth of the parse is left out
; ({ergoptia.docs}/design/windows-ai-parse-split.md).
;
; FEATURES & RATIONALE:
; 1. Same names and parameters as the runtime:
;    {tools.test}/test-ahk-ai-runtime-boundary.cjs compares the signatures and
;    requires every unguarded reference to name a symbol defined here.
; 2. Nothing runs, so nothing stops: the lifecycle's pause, resume and quit
;    steps succeed, the bridge hooks do nothing, Tab stays a plain Tab.
; 3. The switches read off. The IA and agent submenus are the full driver's
;    snapshot, greyed but for the AI switch and the agent mode; using either
;    saves it and reloads into the full graph.
; 4. A gesture trigger throws: the action gate refuses every llm_ action while
;    the AI is off, so reaching one is a bug.
; ==============================================================================

#Requires AutoHotkey v2.0

global _LLM_Bridge_Active := false
global _LLM_ManagedBootstrap := 0
global _OllamaIdentityPendingHandles := Map()
global LLM_OLLAMA_BASE_URL := ""
; Filled from the snapshot by LLM_Menu_Init; the switch reads off.
global _LLM_Menu := Map("enabled", false)
global _LLM_Menu_Handle := TrayMenuNew()
global _LLM_Menu_InTray := false
; The full save collects the [llm] keys only once the AI menu has loaded: they
; stay as config.toml holds them.
global _LLM_Menu_Loaded := false
global _LLM_Menu_RuntimeActivated := false
global _LLM_Menu_FirstRestoreHotkeysDeferred := false
global _AiGraphOffSnapshot := false





; =================================
; =================================
; ======= 1/ Graph Identity =======
; =================================
; =================================

/** True: the AI runtime is out of the parse. */
AiGraph_IsOff() {
	return true
}





; ==============================================
; ==============================================
; ======= 2/ Nothing Runs, Nothing Stops =======
; ==============================================
; ==============================================

LLM_Tooltip_Hide(accepted := false) {
}

LLM_Tooltip_GetText() {
	return ""
}

LLM_Tooltip_GetAcceptSnapshot() {
	throw Error("No AI prediction exists while the AI runtime is not loaded.")
}

LLM_Tooltip_ReportTabRefusal(Gate) {
}

LLM_Tooltip_TryAcceptTab(TabProvenance := false, Modifiers := [], InputSnapshot := unset, AcceptFn := unset) {
	return false
}

; No prediction is shown, so the Tab is typed.
LLM_Tooltip_FireTabOrAccept(Modifiers := [], TabProvenance := false,
		ModifierIsHeldFn := 0) {
	TextPressKey("Tab", Modifiers)
	return false
}

LLM_Engine_LiveIsActive() {
	return false
}

LLM_Engine_LiveStop(Reason) {
	return false
}

LLM_Engine_CancelTimer() {
}

LLM_Engine_StopGeneration() {
}

LLM_OllamaCancelWarmupRetry(reset_backoff := false) {
	return true
}

_LLM_PointerWatch_Start(Port := 0) {
}

_LLM_PointerWatch_Stop(Port := 0) {
}

LLM_Deps_PrepareShutdown() {
	return true
}

LLM_Bridge_Stop() {
}

_LLM_Bridge_ApplyBufferEdit(DeleteFromEnd := unset, InsertedText := "") {
	return ""
}

_LLM_Automation_Accept(State, InputSnapshot := unset, AcceptFn := unset) {
	throw Error("No AI prediction exists while the AI runtime is not loaded.")
}

; The injected-text recovery without the AI buffer: the prefix context and the
; layer-switch state are reset as the runtime's recovery does.
_LLM_Bridge_RecoverInjectedState(Transaction, CommitError := "") {
	if !A_IsCritical
		throw Error("LLM injected-text recovery requires a Critical output transaction.")
	Commit := _PrefixCommitInputContext(0, false)
	_LSCResetFrom([])
	return _AiGraphOff_FinishRecovery.Bind(Commit)
}

_AiGraphOff_FinishRecovery(Commit) {
	if IsObject(Commit)
		_PrefixFinishInputContext(Commit)
}

LLMApiLoadTimings() {
}

LLM_Ollama_LoadDefaults(SetPortFn := 0) {
	return true
}

OllamaNativeIdentityReady(Receipt, Target) {
	return false
}





; =========================================================
; =========================================================
; ======= 3/ Refused: The Action Gate Refuses First =======
; =========================================================
; =========================================================

_AiGraphOff_Refuse(Name) {
	throw Error(Name . " ran with the AI runtime out of the parse; the action gate refuses AI actions while the AI is off.")
}

LLM_Menu_TriggerPrediction(FireFn := 0) {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Menu_TriggerPredictionWith(ProfileId, NumPredictions := 0, FireFn := 0, TranslationTarget := "") {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Menu_ToggleLiveMode(ProfileId, NumPredictions := 0, TranslationTarget := "") {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Menu_StopLiveMode() {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Tone_Trigger(Direction, Cycle) {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Vision_Trigger(Kind, Value, AnswersKey := "answers") {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Translate_Trigger(Value) {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Agent_ToggleAuto() {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Agent_TriggerCommand() {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_Agent_TriggerSelection() {
	_AiGraphOff_Refuse(A_ThisFunc)
}

LLM_ModelBrowser_Show() {
	_AiGraphOff_Refuse(A_ThisFunc)
}





; =====================================
; =====================================
; ======= 4/ Switches And Menus =======
; =====================================
; =====================================

LLM_Menu_AiEnabled() {
	return false
}

/**
 * The agent settings as config.toml holds them (the manifest default when it
 * holds none): the runtime reads its published menu state, absent here.
 * @param {String} Key An agent setting.
 * @returns {Any}
 */
LLM_Agent_Setting(Key) {
	global Features, LLM_AGENT_SETTING_KEYS
	Known := false
	for Candidate in LLM_AGENT_SETTING_KEYS
		Known := Known || Candidate == Key
	if !Known
		throw ValueError("LLM_Agent_Setting: unknown agent setting " . String(Key) . ".")
	Llm := Features["llm"]
	return Llm.Has(Key) ? Llm[Key] : ManifestDefaultFor("llm." . Key)
}

LLM_Menu_TrayTitle() {
	return t("menu.llm.title")
}

LLM_Menu_BuildSavedOpts(Cache := unset, FeaturesSource := unset) {
	return Map()
}

_LLM_Menu_LoadAppProfileOverridesFromCache(SavedOpts, Cache) {
}

; The menus come from the snapshot and are complete once staged.
LLM_Menu_RequestBuild(Reason := "unspecified") {
	return false
}

/**
 * Stages the IA submenu from the snapshot.
 * @param {Map} saved_opts Unused: the AI state is not restored here.
 * @param {Boolean} ActivateRuntime False while rendering before input registration.
 */
LLM_Menu_Init(saved_opts := Map(), ActivateRuntime := true) {
	global _LLM_Menu_Handle, _LLM_Menu_InTray
	if !_LLM_Menu_InTray {
		_LLM_Menu_Handle := AiOffVariant_RenderMenu(_AiGraphOff_Snapshot()["llm"], _AiGraphOff_IaLive)
		_LLM_Menu_InTray := true
	}
	TrayMenuStage_Add(LLM_Menu_TrayTitle(), _LLM_Menu_Handle)
	if ActivateRuntime
		LLM_Menu_ActivateRuntime()
}

/**
 * The snapshot this start shows, read once. Without one for this start only
 * the switch is shown, and the refresh reloads into the full graph.
 * @returns {Map} As AiOffVariant_ReadSnapshot returns it.
 */
_AiGraphOff_Snapshot() {
	global _LLM_Menu, _AiGraphOffSnapshot
	if _AiGraphOffSnapshot is Map
		return _AiGraphOffSnapshot
	Snapshot := AiOffVariant_ReadSnapshot()
	if !(Snapshot is Map) {
		LoggerWarn("AiOffVariant", "No AI-off menu snapshot serves this start; the IA submenu shows its switch only.")
		Snapshot := Map("n_predictions", 1, "prompt", [], "vision", [],
			"llm", [{ depth: 0, state: 0, label: t("menu.llm.enable") }], "agent", [])
	}
	_LLM_Menu["n_predictions"] := Snapshot["n_predictions"]
	_AiGraphOffSnapshot := Snapshot
	return Snapshot
}

; Only the switch, the IA submenu's first row, is live, and only where the full
; menu left it live: paused or unable to save, it is greyed there too.
_AiGraphOff_IaLive(Path) {
	global AI_OFF_MF_GRAYED
	Toggle := _AiGraphOff_Snapshot()["llm"][1]
	if Path.Length == 1 && Path[1] == Toggle.label && !(Toggle.state & AI_OFF_MF_GRAYED)
		return AiOffVariant_CommitAndReload.Bind("enabled", TOML_Bool(true))
	return 0
}

LLM_Agent_MenuBuild() {
	return AiOffVariant_RenderMenu(_AiGraphOff_Snapshot()["agent"], _AiGraphOff_AgentLive)
}

; The agent mode choices are live: "off" is the current one.
_AiGraphOff_AgentLive(Path) {
	global LLM_AGENT_MODES
	if Path.Length != 2
		return 0
	for Mode in LLM_AGENT_MODES {
		if Path[2] != t("menu.agent.mode_" . Mode)
			continue
		return Mode == "off" ? _AiGraphOff_Nothing : AiOffVariant_CommitAndReload.Bind(ConfigLeaf.AGENT_MODE, Mode)
	}
	return 0
}

_AiGraphOff_Nothing(*) {
}

; Nothing of the AI starts: the shortcut slots bound to an AI action follow the
; switch, then the startup commands are released.
LLM_Menu_ActivateRuntime(ActivateHotkeysFn := 0, ScheduleBackendFn := 0, HealthTimerFn := 0,
		Attempt := 1) {
	global _LLM_Menu_RuntimeActivated
	if _LLM_Menu_RuntimeActivated
		return false
	KeyboardShortcutsFollowAiSwitch()
	_LLM_Menu_RuntimeActivated := true
	LoggerInfo("LLM", "AI-off variant: the AI runtime is not loaded.")
	return true
}

LLM_Menu_PromptChoices() {
	return _AiGraphOff_Snapshot()["prompt"]
}

LLM_Menu_PromptChoicesText() {
	return _AiGraphOff_ChoicesText(LLM_Menu_PromptChoices())
}

LLM_Vision_BackendChoices() {
	return _AiGraphOff_Snapshot()["vision"]
}

LLM_Vision_BackendChoicesText() {
	return _AiGraphOff_ChoicesText(LLM_Vision_BackendChoices())
}

_AiGraphOff_ChoicesText(Choices) {
	Text := ""
	for Choice in Choices
		Text .= (Text == "" ? "" : "`n") . Choice["value"] . " — " . Choice["label"]
	return Text
}

; The hotkeys of the files this graph leaves out.
TabAcceptHotkeys() {
}
AiMenuHotkeys() {
}
