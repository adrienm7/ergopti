; tests/unit/suite/test_process_residue.ahk

; ==============================================================================
; MODULE: Process Residue Check
; DESCRIPTION:
; A test that keeps a process-wide owner must be red itself, and alone. Without
; that, the tests after it were, and which ones depended on the order: a failure
; that kept the configuration barrier turned twenty others red.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPR_Names(Label, Take, Release) {
	Before := ProcessResidueHeld()
	Owner := Take.Call()
	try Left := _TestResidueLeft(Before, ProcessResidueHeld())
	finally Release.Call(Owner)
	AssertContains(Left, Label, "the check names what is held")
	AssertEqual("", _TestResidueLeft(Before, ProcessResidueHeld()), "and nothing once it is given back: " . Label)
}

_TPR_EveryOwnerIsSeen() {
	Path := A_Temp . "\ergopti_residue_" . A_ScriptHwnd . ".toml"
	_TPR_Names("configuration writer of", () => _ConfigWriteLeaseTryAcquire(Path), _ConfigWriteLeaseRelease)
	_TPR_Names("terminal configuration barrier", () => _ConfigWriteTerminalTryAcquire([Path]), _ConfigWriteTerminalRelease)
	_TPR_Names("after 60000 ms", () => TimerAfter(60, () => 0), TimerCancel)
	_TPR_Names("error window", () => _TPR_ErrorWindow(true), (*) => _TPR_ErrorWindow(false))
	_TPR_Names("retained configuration barrier", () => _TPR_Barrier({}), (*) => _TPR_Barrier(false))
	_TPR_Names("boot value KeyboardShortcutAssignments", () => _TPR_BootValue(Map()), (*) => _TPR_BootValue())
	_TPR_Names("AI helper request owing", () => _TPR_AuxDebt(true), (*) => _TPR_AuxDebt(false))
	_TPR_Names("loaded AI menu", () => _TPR_AiMenu(true), _TPR_AiMenu)
	_TPR_Names("child process residue, fixture.exe", () => _TPR_Child(true), (*) => _TPR_Child(false))
}
Test("process residue: every owner the driver keeps for the process is seen (process-residue)", _TPR_EveryOwnerIsSeen)

_TPR_Barrier(Value) {
	global _ConfigTransitionRetainedBarrier
	_ConfigTransitionRetainedBarrier := Value
}

_TPR_BootValue(Value := unset) {
	global KeyboardShortcutAssignments
	KeyboardShortcutAssignments := IsSet(Value) ? Value : unset
}

_TPR_AuxDebt(Owed) {
	global _LLM_AuxCleanupDebt
	if Owed
		_LLM_AuxCleanupDebt["residue"] := Map("resources", Map("cancel", (*) => false), "cancel_work", true, "running", false)
	else
		_LLM_AuxCleanupDebt.Delete("residue")
}

; @returns {Integer} What the flag said, which gives it back.
_TPR_AiMenu(Loaded) {
	global _LLM_Menu_Loaded
	Was := _LLM_Menu_Loaded, _LLM_Menu_Loaded := Loaded
	return Was
}

_TPR_Child(Runs) {
	global _SR_TreeOwnedTasks
	if Runs
		_SR_TreeOwnedTasks["residue"] := Map("PhaseProgram", "fixture.exe")
	else
		_SR_TreeOwnedTasks.Delete("residue")
}

_TPR_HiddenWindowsArePutBack() {
	DetectHiddenWindows(true)
	ProcessStatePutBack()
	AssertFalse(A_DetectHiddenWindows, "the next test and its timers see the windows a person sees")
}
Test("process residue: no test looks for hidden windows because an earlier one did (process-residue)", _TPR_HiddenWindowsArePutBack)

; What a test leaves in these fails another one far away, which names nothing.
_TPR_UnownedStateIsPutBack() {
	global LayerEnabled, _ConfigBootReadFailed, _FLAT_HOTSTRING_V1_CATS, _V1CatToV2CatMap, _LegacyTopCategoryMap
	global _SR_TreePollRunning, _SR_PollRunning
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerPort, _HSE_TerminalOwner, _LLM_Ollama_WarmupRetryFn
	global _LLM_AcceptInProgress, _Stub_LlmTooltipText, _PrefixModifierIsDown
	global _PrefixBuffer, _PrefixWatcherSuppressed, HSE_Buffer, HSE_Suppressed, _I18nCacheLoaded
	global _MenuDispatchCallbacks
	static DEAD_ROW := 0xFFFFFF
	Path := A_Temp . "\ergopti_residue_" . A_ScriptHwnd . ".toml"
	TOML_RefuseWrites(Path, "residue fixture")
	_TomlReadFailures[Path] := true, _TomlUnreadableFiles[Path] := true, _ConfigBootReadFailed := true
	LayerEnabled := true, _TH_OwnedModifiers["caps_lock"] := "LCtrl"
	_MenuDeferredChildren[0] := "a submenu waiting for its rows"
	KLW.ctx["ResidueApp"] := Map(), KLW.batch["app_day"]["residue"] := Map()
	Categories := _FLAT_HOTSTRING_V1_CATS.Length
	_FLAT_HOTSTRING_V1_CATS.Push("Residue")
	_V1CatToV2CatMap["Residue"] := "residue", _LegacyTopCategoryMap["Residue"] := "hotstrings.residue"
	Port := _LLM_NavEventOwnerPort
	_LLM_NavEventOwnerStarted := true, _LLM_NavEventOwnerPort := Map(), _HSE_TerminalOwner := Map()
	_LLM_AcceptInProgress := true, _Stub_LlmTooltipText := "a prediction on screen"
	HotPath_Now()
	_SR_TreeEnsurePoller(), _SR_EnsurePoller()
	_LLM_Ollama_WarmupRetryFn := () => 0
	Asked := _PrefixModifierIsDown, _PrefixModifierIsDown := (*) => true
	_PrefixBuffer := "residue", HSE_Buffer := "residue", _PrefixWatcherSuppressed := 1, HSE_Suppressed := 1
	KLErgo.pinky_run := 3, KLErgo.pinky_vk := 0x41, KLErgo.bs_run := 2, KLErgo.bs_burst_app := "residue"
	_I18nCacheLoaded := false
	Keystats.buffer_events := [["x", 0, Map()]], Keystats.buffer_text := "x", Keystats.rich_chunks := ["x"]
	Keystats.session_clicks := 1, Keystats.session_scrolls := 1, Keystats.mouse_distance := 1
	Keystats._pending_entries := ["x"], Keystats._retry_snapshots := ["x"]
	Kept := Menu(), RegisterMenuItem(Kept, "kept", (*) => 0), Rows := _MenuDispatchCallbacks.Count
	_MenuDispatchCallbacks[DEAD_ROW] := (*) => 0
	ProcessStatePutBack()
	AssertFalse(_MenuDispatchCallbacks.Has(DEAD_ROW), "the row of a menu that is gone")
	AssertTrue(_MenuDispatchCallbacks.Count > 0 && _MenuDispatchCallbacks.Count <= Rows, "a menu still held keeps its own")
	Kept.Delete()
	AssertEqual(0, Keystats.buffer_events.Length + Keystats.rich_chunks.Length + Keystats._pending_entries.Length
		+ Keystats._retry_snapshots.Length + StrLen(Keystats.buffer_text), "no key waits to be saved")
	AssertEqual(0, Keystats.session_clicks + Keystats.session_scrolls + Keystats.mouse_distance, "and no click")
	AssertEqual("", _PrefixBuffer . HSE_Buffer, "no text of an earlier test is before the caret")
	AssertEqual(0, _PrefixWatcherSuppressed + HSE_Suppressed, "and the next keys are heard")
	AssertEqual(0, KLErgo.pinky_run + KLErgo.pinky_vk + KLErgo.bs_run, "no run of keys goes on")
	AssertEqual("", KLErgo.bs_burst_app)
	AssertTrue(_I18nCacheLoaded, "the translations are loaded before a test listens to the log")
	Assert(_PrefixModifierIsDown == Asked, "the keyboard is asked for a held modifier again")
	AssertEqual(Categories, _FLAT_HOTSTRING_V1_CATS.Length, "the categories a menu build added are gone")
	AssertFalse(_V1CatToV2CatMap.Has("Residue") || _LegacyTopCategoryMap.Has("Residue"), "from the three tables")
	AssertFalse(_LLM_NavEventOwnerStarted, "no keyboard owner is left started")
	Assert(_LLM_NavEventOwnerPort == Port, "nor with a test's port")
	AssertFalse(_LLM_AcceptInProgress, "no Tab joins the acceptance of an earlier test")
	AssertEqual("", LLM_Tooltip_GetText(), "no prediction keeps Tab from the hotstrings")
	AssertEqual(0, _HSE_TerminalOwner, "no expansion waits to be written")
	AssertEqual(0, _HotPathNestingOwner().Tracker.Depth, "no latency frame stays open")
	AssertFalse(IsSet(_LLM_Ollama_WarmupRetryFn), "no warm-up is asked again in a later test")
	; A capture folder still held by a child that just ended keeps its poller busy.
	Owed := _SR_TreeOwnedTasks.Count + _SR_TreeNativeDebts.Count + _SR_TreeCaptureDebts.Count
		+ _SR_ActiveTasks.Count + _SR_LegacyReleaseOwners.Count + _SR_PendingCallbacks.Count
	AssertTrue(Owed > 0 || !(_SR_TreePollRunning || _SR_PollRunning), "no idle poller waits to stop in a later test")
	AssertEqual("", TOML_WriteRefusal(Path), "a refused file can be written again, as after a restart")
	AssertEqual(0, _TomlReadFailures.Count + _TomlUnreadableFiles.Count)
	AssertFalse(_ConfigBootReadFailed)
	AssertFalse(LayerEnabled, "the navigation layer is off")
	AssertEqual(0, _TH_OwnedModifiers.Count, "no tap-hold holds a modifier")
	AssertEqual(0, _MenuDeferredChildren.Count, "no submenu waits for its rows")
	AssertEqual(0, KLW.ctx.Count + KLW.batch["app_day"].Count, "no count waits for a ledger")
}
Test("process residue: the state no test owns is put back before each one (process-residue)", _TPR_UnownedStateIsPutBack)

; Another program's password field in front refused every expansion of a test, seen
; as « po★ repeats the o ».
_TPR_NoFieldOfTheDesktopIsRead() {
	ProcessStatePutBack()
	_HUI_With([[SFD_WithholdsExpansion, (*) => true]],
		() => AssertFalse(HSE_ExpansionWithheld(), "the field in front of the desktop is no test's"))
}
Test("process residue: no password field of the desktop holds a test's text back (process-residue)",
	_TPR_NoFieldOfTheDesktopIsRead)

; A chord a test reserved in tables of its own was refused to a later test.
_TPR_HotkeyTablesArePutBack() {
	global HOTKEY_REGISTRAR_BINDINGS, HOTKEY_REGISTRAR_SPECS
	Bindings := HOTKEY_REGISTRAR_BINDINGS, Specs := HOTKEY_REGISTRAR_SPECS
	try {
		HOTKEY_REGISTRAR_BINDINGS := Map(), HOTKEY_REGISTRAR_SPECS := Map("^j", Map())
		ProcessStatePutBack()
		; The very tables: they know which hotkeys this process has already made
		AssertTrue(HOTKEY_REGISTRAR_BINDINGS == Bindings && HOTKEY_REGISTRAR_SPECS == Specs)
	} finally HOTKEY_REGISTRAR_BINDINGS := Bindings, HOTKEY_REGISTRAR_SPECS := Specs
}
Test("process residue: no chord of an earlier test is taken (process-residue)", _TPR_HotkeyTablesArePutBack)

; The loader of the emulated layout knows which one it loaded: tables put back by hand
; are not its own, and no keyboard owner starts on them.
_TPR_EmulatedLayoutIsPutBack() {
	global KLE_Model, KLE_Id, KLE_KeyCodes, KLE_LevelIndex, KLE_State, KLE_Compositions
	Saved := [KLE_Model, KLE_Id, KLE_KeyCodes, KLE_LevelIndex, KLE_State, KLE_Compositions]
	_LNTR_LoadFixture("a")
	KLE_Model := Saved[1], KLE_Id := Saved[2], KLE_KeyCodes := Saved[3]
	KLE_LevelIndex := Saved[4], KLE_State := Saved[5], KLE_Compositions := Saved[6]
	AssertThrows(KeylayoutEmulation_CaptureCanonicalSource, "setup: the loader refuses tables it did not load")
	ProcessStatePutBack()
	AssertFalse(KeylayoutEmulation_CaptureCanonicalSource()["active"], "no layout is emulated, and the loader agrees")
}
Test("process residue: no layout of an earlier test is being emulated (process-residue)", _TPR_EmulatedLayoutIsPutBack)

; What a test asked for « in a moment » is over before the next one starts.
_TPR_LaterWorkIsOver() {
	static TOKEN := 901
	Restored := 0
	AssertTrue(LLM_NavEventOwner_BeginTerminalCapture(TOKEN), "setup: the driver's own keyboard owner takes the keys of an expansion")
	ProcessStatePutBack()
	AssertTrue(LLM_NavEventOwner_Stop(false, true), "it has given them back and stopped before the next test")
	UpdaterDoubles_With([[_TextSendRestoreClipboard, (*) => Restored += 1], [_TextSenderSendBatch, (*) => true]], Paste)
	Paste() {
		_TextSendClipboard("residue", ClipboardAll())
		AssertEqual(0, Restored, "setup: the paste keeps the clipboard for a while")
		ProcessStatePutBack()
		AssertEqual(1, Restored, "a borrowed clipboard is given back before the next test")
	}
}
Test("process residue: what a test asked for a moment later is over before the next one (process-residue)", _TPR_LaterWorkIsOver)

_TPR_ErrorWindow(Shown) {
	global _ED_Busy
	return _ED_Busy := Shown
}

_TPR_OnlyTheLeaverIsRed() {
	Results := A_Temp . "\ergopti_residue_" . A_ScriptHwnd . "_" . A_TickCount . ".tap"
	Saved := EnvGet("ERGOPTI_AHK_RESULTS_FILE")
	EnvSet("ERGOPTI_AHK_RESULTS_FILE", Results)
	try {
		RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\framework_residue_fixture.ahk"', , "Hide")
		Tap := FileRead(Results, "UTF-8")
	} finally {
		EnvSet("ERGOPTI_AHK_RESULTS_FILE", Saved)
		try FileDelete(Results)
	}
	AssertContains(Tap, "`nok 1 - residue fixture gives back")
	AssertContains(Tap, "`nnot ok 2 - residue fixture keeps — Test LEFT process state behind (second owner)")
	AssertContains(Tap, "`nnot ok 3 - residue fixture fails holding — intentional residue fixture failure | said on a second line")
	AssertContains(Tap, "Test LEFT process state behind (third owner)", "a failed test answers for what it kept too")
	AssertContains(Tap, "`nok 4 - residue fixture innocent", "the test after it is not blamed")
}
Test("process residue: the test that keeps an owner is red, and the next is not (process-residue)", _TPR_OnlyTheLeaverIsRed)

; The AI switch asks for its menus to be recorded 1.5 s later, in another test by then.
_TPR_MenuRecordIsNotLeft() {
	Ran := 0
	UpdaterDoubles_With([[_AiOffVariant_RefreshTimer, (*) => Ran += 1]], Body)
	Body() {
		SetTimer(_AiOffVariant_RefreshTimer, -20)
		ProcessStatePutBack()
		TestTimersDue(40)
	}
	AssertEqual(0, Ran)
}
Test("process residue: no menu of an earlier test is recorded in the next one (process-residue)", _TPR_MenuRecordIsNotLeft)

; A slow step lets a timer of another module come due in its middle: its line is not
; the answer of the step, which waits for no timer.
_TPR_LogOfOneCall() {
	static STEP_MS := 60
	Foreign := (*) => LoggerWarn("Foreign", "A line of another module.")
	Slow() {
		Started := A_TickCount
		while A_TickCount - Started < STEP_MS
			continue
		LoggerWarn("Updater", "The step's own line.")
	}
	SetTimer(Foreign, -1)
	AssertEqual("[WARNING] [Updater] The step's own line.`n", UpdaterLog_Of(Slow))
	TestTimersDue(20)
}
Test("process residue: the log of one call holds no line of another module's timer (process-residue)", _TPR_LogOfOneCall)
