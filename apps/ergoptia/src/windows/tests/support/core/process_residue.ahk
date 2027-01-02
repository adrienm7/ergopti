; tests/support/core/process_residue.ahk

; ==============================================================================
; MODULE: Process Residue
; DESCRIPTION:
; Names what the driver holds for the whole process and a later test refuses to
; share or reads as its own: the configuration write leases and barriers, the error
; window, the pending timers, the child processes, the AI requests, the loaded AI
; menu, the password field observer, the interface language, the marks of an awaited
; prediction and what only the boot assigns. The suite compares them before and after each test (test_framework.ahk), so
; the test that leaves one behind is red itself, in every order.
;
; What nobody owns is simply put back before each test: the files the driver refuses to
; write until it restarts, the navigation layer, the submenus waiting for their rows,
; the rows of menus that are gone, the registered hotstrings, an expansion the next
; Backspace would undo, the text typed before the caret, the keyboard asked for a held
; modifier, the time of the last key, the runs of keys the ergonomics count, the
; translations, the application in front, the one the metrics time and the counts they
; have not written, the keys and clicks no journal took, the log's level and the lines
; it holds back, the prediction on screen, the pollers of finished child processes, a
; warm-up to ask again, the open latency frames, the hotstring categories a menu build
; added, the owners of the keyboard output, the menu redraws an update asked for and the
; clipboard a paste borrowed and the layout being emulated.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\timers_due.ahk
#Include %A_LineFile%\..\..\updater\scripted_request.ahk

; @returns {Map} label -> true for each owner held now.
ProcessResidueHeld() {
	global _ED_Busy, _ED_PendingRecord, _TIMER_ADAPTER_REGISTRY, _I18nLocale, _I18nCache, _I18nCacheLoaded
	global _LLM_Remote_Async, KeyboardShortcutAssignments, ScriptShortcutAssignments, ScriptShortcutChordsOn
	global SCRIPT_SHORTCUT_SLOTS, KEYBOARD_SHORTCUT_DEFAULTS, _ConfigTransitionRetainedBarrier
	global _SR_TreeOwnedTasks, _LLM_Menu_Loaded
	static MIN_CATALOGUE := 1000
	; The end of a command line names its script, which tells whose child it is.
	static COMMAND_TAIL := 160
	Held := Map()
	for Key, _ in _ConfigWriteLeaseState().owners
		Held["configuration writer of " . Key] := true
	if _ConfigWriteTerminalIsActive()
		Held["terminal configuration barrier"] := true
	if _ConfigTransitionRetainedBarrier is Object
		Held["retained configuration barrier"] := true
	if FileReadActivityBusy()
		Held["file read"] := true
	if _ED_Busy
		Held["error window"] := true
	if _ED_PendingRecord is Map
		Held["pending error window"] := true
	for Id, Handle in _TIMER_ADAPTER_REGISTRY
		Held["timer " . Id . ", " . Handle["Kind"] . " " . Abs(Handle["Interval"]) . " ms"] := true
	for Id, State in _SR_TreeOwnedTasks
		Held["child process " . Id . ", " . State.Get("PhaseProgram", "") . " "
			. SubStr(State.Get("Command", ""), -COMMAND_TAIL)] := true
	if _LLM_Remote_Async.Count
		Held["AI request in flight"] := true
	; Asked once more first: a debt that settles now is nobody's.
	if !LLM_AuxRetryCleanupDebt()
		Held["AI helper request owing its cleanup"] := true
	if SFD_FIELD_CACHE.Get("focus_tracking_active", false) || SFD_FIELD_CACHE.Get("focus_hook", 0)
		Held["password field observer"] := true
	; Every full save then writes that menu too, and one of a few settings was refused.
	if IsSet(_LLM_Menu_Loaded) && _LLM_Menu_Loaded
		Held["loaded AI menu"] := true
	Held["interface language " . _I18nLocale] := true
	; What a prediction paints for a row it still awaits.
	Held["awaited row marks <" . UI_LLM_SLOT_PLACEHOLDER . "> and <" . LLM_TOOLTIP_PLACEHOLDER . ">"] := true
	; The boot assigns these, and the driver takes that as the sign that it has run.
	for Name in ["KeyboardShortcutAssignments", "ScriptShortcutAssignments", "ScriptShortcutChordsOn",
		"SCRIPT_SHORTCUT_SLOTS", "KEYBOARD_SHORTCUT_DEFAULTS"]
		if IsSetRef(&%Name%)
			Held["boot value " . Name] := true
	; A test's own few entries: every other text would be read as its raw key.
	if _I18nCacheLoaded && _I18nCache.Count < MIN_CATALOGUE
		Held["partial translations"] := true
	return Held
}

; Gives a test the state the first one had, whatever ran before it.
ProcessStatePutBack() {
	global HSE_Undoable, _PrefixIdleForgotten, _PrefixLastKeyTick
	global _TomlReadFailures, _TomlUnreadableFiles, _ConfigBootReadFailed, LayerEnabled, _TH_OwnedModifiers
	global _MenuDeferredChildren, _MenuDispatchCallbacks
	global LOGGER_MIN_LEVEL, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, _SR_TreePollRunning, _SR_PollRunning
	global _LLM_Ollama_WarmupRetryFn
	global _Stub_LlmTooltipVisible, _Stub_LlmTooltipLoading, _Stub_LlmTooltipText, _Stub_LlmPresentedRecord
	global _PrefixModifierIsDown, _PrefixBuffer, _PrefixWatcherSuppressed, HSE_Buffer, HSE_Suppressed
	global HOTKEY_REGISTRAR_BINDINGS, HOTKEY_REGISTRAR_SPECS
	static Bindings := HOTKEY_REGISTRAR_BINDINGS, Specs := HOTKEY_REGISTRAR_SPECS
	static MinLevel := LOGGER_MIN_LEVEL, ModifierIsDown := _PrefixModifierIsDown
	; A test that looked for hidden windows left every later one finding them, and the timers
	; it starts: one answered a window another test was still building.
	DetectHiddenWindows(false)
	; A file whose read once failed refuses every write until a restart. Each test
	; stands for one: a refusal left on the suite's own config.toml failed forty
	; tests of configuration writes in some orders, the first one far away.
	_TOML_WriteRefusals().Clear(), _TomlReadFailures.Clear(), _TomlUnreadableFiles.Clear()
	_ConfigBootReadFailed := false
	; A layer left on, or a modifier a tap-hold holds, makes the next shortcut theirs.
	LayerEnabled := false, _TH_OwnedModifiers.Clear()
	; The registrar's tests reserve chords in tables of their own, and the next test could
	; not bind the same ones. The driver's know the hotkeys this process has made.
	HOTKEY_REGISTRAR_BINDINGS := Bindings, HOTKEY_REGISTRAR_SPECS := Specs
	; Submenus still waiting for their rows: a menu search builds every one of them.
	_MenuDeferredChildren.Clear()
	; Rows of menus that are gone: the first menu another test gives back sweeps them too,
	; and that test counted fewer rows after its own menus than before them.
	if _MenuDispatchCallbacks.Count
		MenuDispatcher_PruneMenu(A_TrayMenu)
	; An expansion may run through the rules another test registered.
	HSE_RegistryClear()
	HSE_Undoable := ""
	_PrefixIdleForgotten := 0
	; A Backspace shortens the text an earlier test typed, and draws its suggestion later.
	_PrefixBuffer := "", HSE_Buffer := ""
	_PrefixWatcherSuppressed := 0, HSE_Suppressed := 0
	; A test answers in place of the keyboard, and the next one read its keys as held.
	_PrefixModifierIsDown := ModifierIsDown
	; The key of an earlier test would read as a pause, which starts a new word.
	_PrefixLastKeyTick := ""
	; The logger withholds a line equal to a recent one: a test that expects its line
	; lost it to an earlier test, or received the summary of what that one repeated.
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	Actions := _LoggerLifecycles()
	Actions.Open := Map(), Actions.Closed := []
	_LoggerRepeatForget()
	if LOGGER_MIN_LEVEL != MinLevel {
		LOGGER_MIN_LEVEL := MinLevel
		_LoggerRefreshFastFlags()
	}
	_Stub_ResetOutputHost()
	; A prediction still on screen keeps Tab, which then completed no hotstring.
	_Stub_LlmTooltipVisible := false, _Stub_LlmTooltipLoading := false
	_Stub_LlmTooltipText := "", _Stub_LlmPresentedRecord := 0
	KLHook.prev_app := "", KLHook.prev_title := ""
	KLHook.app_entered_at := 0, KLHook.title_entered_at := 0
	; Four keys of one finger are a run, whichever tests pressed them: its event was a
	; row too many for the last one.
	KLErgo.pinky_run := 0, KLErgo.pinky_vk := 0
	KLErgo.bs_run := 0, KLErgo.bs_burst_app := ""
	; Loaded by the first text asked for, whose log lines a test read as its own.
	_I18nEnsureLoaded()
	; Counts no ledger has taken yet: the next reader wrote them into its own database.
	KLW_ResetBatch()
	KLW.ctx := Map()
	; Keys and clicks no journal has taken yet: a stop with nothing to save was refused.
	Keystats.buffer_events := [], Keystats.buffer_text := "", Keystats.rich_chunks := []
	Keystats.session_clicks := 0, Keystats.session_scrolls := 0, Keystats.mouse_distance := 0
	Keystats._pending_entries := [], Keystats._retry_snapshots := []
	; A warm-up asked again seconds later sends its request from another test, whose
	; own children it then joins.
	if IsSet(_LLM_Ollama_WarmupRetryFn) && _LLM_Ollama_WarmupRetryFn
		LLM_OllamaCancelWarmupRetry(true)
	; The AI switch asks for the menus to be recorded 1.5 s later: that ran in another
	; test, whose log then held « The tray has no IA submenu ».
	SetTimer(_AiOffVariant_RefreshTimer, 0)
	; A poller with nobody left to watch stops itself at its next tick: that tick fell
	; in a later test, which read the stop as one of its own timers.
	if _SR_TreePollRunning
		_SR_TreePoll()
	if _SR_PollRunning
		_SR_Poll()
	; A test loads a small layout, then puts the public tables back by hand: the loader
	; still answered for the small one, and refused every later start of the keyboard owner.
	KeylayoutEmulation_Unload()
	; A frame a test left open holds back the slow line of every later segment.
	_HotPathResetForTest()
	_ProcessResidueCategoriesPutBack()
	_ProcessResidueOutputOwnersPutBack()
	_ProcessResidueRedrawsPutBack()
	_ProcessResiduePastesPutBack()
}

; An update that ends redraws the tray menu a moment later. The redraw a test left
; behind ran for real inside the next one, which read its log lines as its own: it is
; served here instead, on no menu. Only a test that asked for one costs the wait.
_ProcessResidueRedrawsPutBack() {
	static MARGIN_MS := 10, LONGEST_MS := 50
	static Asked := _ProcessResidueWatch([_Updater_ScheduleMenuRebuildForRequest,
		_Updater_ScheduleMenuRebuildForGeneration, _Updater_ScheduleCheckIntervalMenu, _Updater_RebuildMenuSoon])
	if !Asked.Any
		return
	Asked.Any := false
	Delay := Max(LONGEST_MS, TimingsGet("adapters", "updater_callback_defer_ms")) + MARGIN_MS
	UpdaterDoubles_With([[RebuildTrayMenu, (*) => true]], () => TestTimersDue(Delay))
}

; A paste gives the clipboard back a moment later. A test that only looked at the paste
; left that to the next one, which read its log line as its own.
_ProcessResiduePastesPutBack() {
	global TEXT_CLIPBOARD_RESTORE_DELAY_MS
	static MARGIN_MS := 10
	static Asked := _ProcessResidueWatch([_TextSendClipboard])
	if !Asked.Any
		return
	Asked.Any := false
	TestTimersDue(TEXT_CLIPBOARD_RESTORE_DELAY_MS + MARGIN_MS)
}

; Notes each call of functions that leave something for later; they go on as before.
; @param {Array} Targets The functions.
; @returns {Object} Any: whether one was called.
_ProcessResidueWatch(Targets) {
	Asked := {Any: false}
	Watch(Target, Args*) {
		Asked.Any := true
		return (Func.Prototype.GetOwnPropDesc("Call").Call)(Target, Args*)
	}
	for Target in Targets
		Target.DefineProp("Call", {Call: Watch})
	return Asked
}

; A keyboard owner left "started" on a test's port refuses the hide of every later
; tooltip, and an expansion left pending takes the keys of the next test. A Tab joins
; a prediction being accepted: left so, it types nothing.
_ProcessResidueOutputOwnersPutBack() {
	global
	static NAMES := ["_LLM_NavEventOwnerStarted", "_LLM_NavEventOwnerQuarantined", "_LLM_NavEventOwnerStarting",
		"_LLM_NavEventOwnerStartRollbackPending", "_LLM_NavEventOwnerStopping", "_LLM_NavEventOwnerStopPending",
		"_LLM_NavEventOwnerPendingStopRecovery", "_LLM_NavEventOwnerLifecycleQuiesced", "_LLM_NavEventOwnerPort",
		"_HSE_TerminalOwner", "_HSE_TerminalReplayPending", "_HSE_TerminalReplaying", "_PrefixWatcherSuppressed",
		"_LLM_AcceptInProgress"]
	static AtStart := Map()
	local Name
	_ProcessResidueNativeOwnerStop()
	for Name in NAMES {
		if AtStart.Has(Name)
			%Name% := AtStart[Name]
		else
			AtStart[Name] := %Name%
	}
}

; A test may start the driver's own keyboard owner, for the keys an expansion takes: it
; does not stop before these are given back, and then a moment later. The next test asked
; it to, heard « pending » and could not start its own.
_ProcessResidueNativeOwnerStop() {
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerPort
	static Taken := _ProcessResidueWatchCaptures()
	; An owner that was stopped since has none of them; the stop below tells the others.
	for Token in Taken.Clone()
		try _LLM_NavEventOwnerNativeAbortTerminalCapture(Token)
	Taken.Clear()
	if !_LLM_NavEventOwnerModule
		return
	_LLM_NavEventOwnerPort := 0
	Started := A_TickCount
	while !LLM_NavEventOwner_Stop(false, true) {
		Assert(!TickExpired(Started, TEST_NATIVE_SETTLE_TIMEOUT_MS), "the native keyboard owner of an earlier test does not stop")
		Sleep(1)
	}
}

; Notes the captures the driver's own owner holds, which go on as before.
; @returns {Map} Their tokens, as its keys.
_ProcessResidueWatchCaptures() {
	Taken := Map()
	Watch(Holds, Target, Token) {
		Answer := (Func.Prototype.GetOwnPropDesc("Call").Call)(Target, Token)
		if Holds && Answer
			Taken[Token] := true
		else if Taken.Has(Token)
			Taken.Delete(Token)
		return Answer
	}
	_LLM_NavEventOwnerNativeBeginTerminalCapture.DefineProp("Call", {Call: Watch.Bind(true)})
	for Target in [_LLM_NavEventOwnerNativeCommitTerminalCapture, _LLM_NavEventOwnerNativeAbortTerminalCapture]
		Target.DefineProp("Call", {Call: Watch.Bind(false)})
	return Taken
}

; The menu build adds the categories of the languages to these tables, in place.
_ProcessResidueCategoriesPutBack() {
	global _FLAT_HOTSTRING_V1_CATS, _V1CatToV2CatMap, _LegacyTopCategoryMap
	static Flat := _FLAT_HOTSTRING_V1_CATS.Clone(), Groups := _V1CatToV2CatMap.Clone()
	static Paths := _LegacyTopCategoryMap.Clone()
	if _FLAT_HOTSTRING_V1_CATS.Length != Flat.Length
		_FLAT_HOTSTRING_V1_CATS := Flat.Clone()
	if _V1CatToV2CatMap.Count != Groups.Count
		_V1CatToV2CatMap := Groups.Clone()
	if _LegacyTopCategoryMap.Count != Paths.Count
		_LegacyTopCategoryMap := Paths.Clone()
}
