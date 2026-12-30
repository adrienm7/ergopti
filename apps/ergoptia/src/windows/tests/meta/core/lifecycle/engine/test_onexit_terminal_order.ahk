; tests/meta/core/lifecycle/engine/test_onexit_terminal_order.ahk

; ==============================================================================
; MODULE: Refusal-safe OnExit ordering
; DESCRIPTION:
; Structural guard that a refused shutdown releases OS button state without
; destroying live gesture hooks, while an accepted shutdown unhooks only after
; the last refusal gate and leaves the logger as the final callback.
; ==============================================================================

#Requires AutoHotkey v2.0

_OTO_Read(RelPath) {
	SplitPath(A_ScriptDir, , &Root)
	return FileRead(Root . "\" . StrReplace(RelPath, "/", "\"), "UTF-8")
}

_OTO_RefusalKeepsGestureHookLive() {
	GestureInit := _OTO_Read("gestures/engine/init.ahk")
	ShutdownBody := _DriverFuncBody("Ergopti_OnShutdown")
	Assert(ShutdownBody != "", "Ergopti_OnShutdown must remain source-visible")
	Assert(InStr(GestureInit, "OnExit(_GestureUnhook") == 0,
		"a sibling OnExit callback must not unhook before the main refusal gates")
	ClaimPos := InStr(ShutdownBody, "ReloadTerminalHandoffClaim(reason)", true)
	TapHoldPos := InStr(ShutdownBody, "TapHoldShutdownReleaseGate()", true)
	FullSavePos := InStr(ShutdownBody, "_ConfigFullSaveSettleTerminal(", true)
	BeginPos := InStr(ShutdownBody, "KL_BeginShutdown()", true)
	FlushReadyPos := InStr(ShutdownBody, "KL_FlushShutdownReady(", true)
	DrainPos := InStr(ShutdownBody,
		"HotstringPrefixWatcherPrepareShutdown()", true)
	LeftPos := InStr(ShutdownBody, "GestureReleaseLeftClick()", true)
	RightPos := InStr(ShutdownBody, "GestureReleaseRightClick()", true)
	Assert(LeftPos > 0 && RightPos > LeftPos && ClaimPos > RightPos,
		"both held buttons must release before even terminal ownership can refuse")
	Assert(TapHoldPos > ClaimPos && FullSavePos > TapHoldPos
		&& BeginPos > FullSavePos && FlushReadyPos > BeginPos
		&& DrainPos > FlushReadyPos,
		"accepted saves must settle before the reversible terminal fire drain")
	FlushFailurePos := InStr(ShutdownBody, "if !KeystatsFlushReady", true)
	FlushFailureTail := SubStr(ShutdownBody, FlushFailurePos,
		DrainPos - FlushFailurePos)
	Assert(FlushFailurePos > FlushReadyPos
		&& InStr(FlushFailureTail, "KL_CancelShutdown()", true) > 0
		&& InStr(FlushFailureTail, _SHUTDOWN_REFUSAL_MARKER, true) > 0,
		"an active detached flush must refuse OnExit and withdraw the reversible lease")
	CommitPos := InStr(ShutdownBody, "ReloadTerminalHandoffCommit(", true)
	LoggerReadyPos := InStr(ShutdownBody, "LoggerPrepareShutdown(", true)
	FinalExitPos := InStr(ShutdownBody, "_Updater_SignalFinalExitForIntent()", true)
	TransferPos := InStr(ShutdownBody,
		"_Updater_TransferExitIntentAfterShutdownGates()", true)
	RecoveryPos := InStr(ShutdownBody,
		"_Updater_CompleteRecoveryHandoffOnExit()", true)
	Assert(LoggerReadyPos > DrainPos && CommitPos > LoggerReadyPos
		&& FinalExitPos > CommitPos
		&& TransferPos > FinalExitPos && RecoveryPos > TransferPos,
		"durability and authority gates must run while producers remain live")
	FirstIrreversiblePos := 0
	for CallName in ['GestureScreenshotCancelAll("shutdown")',
		"HotstringPrefixWatcherStop()", "HotstringPrefixWatcherOnShutdown()",
		"StopActivitySimulation(false)", "KL_Stop()", 'UIASW_Stop("canceled")', "HookDispatcher.Stop()",
		"KLWV_CloseAll()", "OllamaWV_Close()",
		"_Updater_AbortStagingOnExit()"] {
		CallPos := InStr(ShutdownBody, CallName, true)
		Assert(CallPos > RecoveryPos,
			CallName . " must follow every refusal-capable terminal gate")
		if !FirstIrreversiblePos or CallPos < FirstIrreversiblePos
			FirstIrreversiblePos := CallPos
	}
	; The keys go back once nothing can refuse, and before anything that takes time
	; (exit-key-release).
	HeldPos := InStr(ShutdownBody, "GameKeys_ReleaseAll()", true)
	KeysPos := InStr(ShutdownBody, "ExitKeyRelease()", true)
	Assert(HeldPos > RecoveryPos && KeysPos > HeldPos && KeysPos < FirstIrreversiblePos
			&& KeysPos < InStr(ShutdownBody, "UninstallCommit(", true),
		"an accepted exit must release its keys before any teardown, those held for a game first")
	OutPos := InStr(ShutdownBody, "ExitKeysLetThrough()", true, KeysPos)
	JoinPos := InStr(ShutdownBody, "LLM_NavEventOwner_Stop(", true)
	Assert(OutPos > KeysPos && OutPos < JoinPos,
		"no hook may ask this thread about a key while it joins the native hook's thread")
	LetThroughPos := InStr(ShutdownBody, "ExitKeysLetThrough()", true)
	DeferPos := InStr(ShutdownBody, "_LifecycleReloadMayInterruptKey(reason)", true)
	Assert(DeferPos > 0 && DeferPos < LetThroughPos,
		"a reload that may interrupt a key is asked again before the hooks go, so the keys stay in order")
	Assert(DeferPos < InStr(ShutdownBody, "if _LifecycleReloadExitRetrying", true),
		"the retry, a plain exit until it is named, must not be put off again")
	Assert(LetThroughPos > 0 && LetThroughPos < InStr(ShutdownBody, "_LifecycleLogExitRequest(", true)
			&& LetThroughPos < LeftPos,
		"no hook may take a key once the exit has begun (exit-key-release)")
	Assert(InStr(ShutdownBody, "ExitKeysLetThrough()", true, -1) > InStr(ShutdownBody, "MenuDispatcher_Shutdown()", true),
		"the hooks the teardown installed again must go before AutoHotkey ends them")
	WindowsPos := InStr(ShutdownBody, "Gui_DestroyAll()", true)
	Assert(WindowsPos > InStr(ShutdownBody, "MenuDispatcher_Shutdown()", true)
			&& WindowsPos > InStr(ShutdownBody, "WebView_StopBrowserWarmup()", true),
		"the windows left go once each owner has closed its own (exit-window-left)")
	WaitPos := InStr(ShutdownBody, "ExitKeysMustServeFirst()", true)
	Assert(WaitPos > ClaimPos && WaitPos < FullSavePos, "a key already taken is looked for before any durable gate")
	IrreversibleTail := SubStr(ShutdownBody, FirstIrreversiblePos)
	Assert(!RegExMatch(IrreversibleTail, _SHUTDOWN_REFUSAL_PATTERN),
		"no refusal may strand the driver after the first irreversible teardown")
	ReversibleSegment := SubStr(ShutdownBody, BeginPos,
		FirstIrreversiblePos - BeginPos)
	RefusalCount := 0
	CancelCount := 0
	RegExReplace(ReversibleSegment, _SHUTDOWN_REFUSAL_PATTERN, "", &RefusalCount)
	RegExReplace(ReversibleSegment, "KL_CancelShutdown\(\)", "", &CancelCount)
	Assert(RefusalCount == CancelCount && RefusalCount > 0,
		"every refusal after the reversible keystats lease must withdraw it")
	FinishPos := InStr(ShutdownBody, "ReloadTerminalHandoffFinish(", true)
	Assert(FinishPos > FirstIrreversiblePos
		&& InStr(ShutdownBody, "TerminalHandoff, _GestureUnhook", true,
			FinishPos) > FinishPos,
		"Finish must report success only after irreversible teardown")
	Finish := _DriverFuncBody("_ReloadTerminalHandoffFinishNonCritical")
	Assert(Finish != "",
		"the non-Critical Finish implementation must remain source-visible")
	ValidatePos := InStr(Finish, 'Record["state"] != "committed"', true)
	TeardownPos := InStr(Finish, "BeforeSuccessFn.Call()", true)
	SuccessPos := InStr(Finish, "SuccessFn.Call()", true)
	Assert(ValidatePos > 0 && TeardownPos > ValidatePos
		&& SuccessPos > TeardownPos,
		"Finish must validate first, then tear down, then report UI success")
}
Test("OnExit: refusal keeps gesture hooks live until terminal acceptance "
	. "(onexit-refusal-safe-order)", _OTO_RefusalKeepsGestureHookLive)

_OTO_MainRunsBeforeFinalLoggerFlush() {
	Main := _OTO_Read("Ergoptia.ahk")
	Logger := _OTO_Read("core/logger/engine/logger.ahk")
	Assert(InStr(Main, "OnExit(Ergopti_OnShutdown, -1)", true) > 0,
		"the refusal-capable lifecycle callback must be prepended")
	Assert(InStr(Logger, "OnExit(_LoggerOnExitFlush)", true) > 0,
		"the logger must remain a later callback that flushes terminal logs")
	; AutoHotkey calls them in the order they were added: the process ends with the last one.
	; A prepared driver starts its logger as it takes over, so both wait for that turn.
	InitPos := InStr(Main, "`nReloadTakeOver_Own(LoggerInit)", true)
	EndPos := InStr(Main, "`nReloadTakeOver_Own(() => OnExit(Driver_EndProcess))", true)
	Assert(InitPos > 0 && EndPos > InitPos, "the process must end after the logger's last flush (exit-process-end)")
}
Test("OnExit: lifecycle precedes the final logger flush "
	. "(onexit-logger-last)", _OTO_MainRunsBeforeFinalLoggerFlush)

; A counted native refusal is legitimate only while it delegates unchanged
; context to the existing stricter admission, with no alternate success path.
_OTO_AssertNativeRefusalWrapper(Source) {
	Assert(Source != "", "The actual native-retirement wrapper must remain source-visible.")
	Code := _DriverMaskNonCode(&Source)
	Assert(RegExMatch(Code,
		"im)^[ \t]*_LifecycleRefuseNativeRetirement\([ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*\)[ \t]*\{", &Definition),
		"The native refusal wrapper must retain one explicit context parameter.")
	Parameter := Definition[1]
	Expected := "_LifecycleRefuseNativeRetirement(" . Parameter . "){return_LifecycleRefuseShutdown(" . Parameter . ",true)}"
	Compact := RegExReplace(Code, "\s", "")
	AssertEqual(StrLower(Expected), StrLower(Compact),
		"The wrapper must forward its exact context with true, without any alternate effects or return.")
}

_OTO_NativeRefusalHasExactDelegation() {
	Source := _DriverFuncBody("_LifecycleRefuseNativeRetirement")
	_OTO_AssertNativeRefusalWrapper(Source)
	Valid := "_LifecycleRefuseNativeRetirement(Context) {`n`treturn _LifecycleRefuseShutdown(Context, true)`n}"
	_OTO_AssertNativeRefusalWrapper(Valid)
	for Variant in [StrReplace(Valid, ", true", ", false"),
		StrReplace(Valid, "Shutdown(Context,", "Shutdown(OtherContext,"),
		StrReplace(Valid, "return _LifecycleRefuseShutdown(Context, true)", "return 0"),
		StrReplace(Valid, "return _LifecycleRefuseShutdown(Context, true)", 'Text := "return _LifecycleRefuseShutdown(Context, true)"')] {
		AssertThrows(_OTO_AssertNativeRefusalWrapper.Bind(Variant),
			"Only the actual strict context-preserving wrapper is authorized for refusal counting.")
	}
}
Test("OnExit: native retirement refusal delegates exact context and true", _OTO_NativeRefusalHasExactDelegation)

_OTO_RefusalPatternCountsOnlyTwoWrappers() {
	global _SHUTDOWN_REFUSAL_PATTERN
	Corpus := "return _LifecycleRefuseShutdown(Context)`n"
		. "return _LifecycleRefuseNativeRetirement(Context)`n"
		. "return _UnrelatedShutdown(Context)`n"
		. "return _LifecycleRefuseShutdownOther(Context)`n"
		. "return _LifecycleRefuseNativeRetirementOther(Context)`n"
		. '; return _LifecycleRefuseNativeRetirement(Context)' . "`n"
		. 'Text := "return _LifecycleRefuseShutdown(Context)"' . "`n"
	Code := _DriverMaskNonCode(&Corpus)
	Count := 0
	RegExReplace(Code, _SHUTDOWN_REFUSAL_PATTERN, "", &Count)
	AssertEqual(2, Count, "Exactly the two independently declared lifecycle wrappers count.")
	for Name in ["_LifecycleRefuseShutdown", "_LifecycleRefuseNativeRetirement"]
		Assert(RegExMatch("return " . Name . "(Context)", _SHUTDOWN_REFUSAL_PATTERN),
			"Each authorized wrapper independently contributes one refusal.")
	for Name in ["_UnrelatedShutdown", "_LifecycleRefuseShutdownOther", "_LifecycleRefuseNativeRetirementOther"]
		AssertFalse(RegExMatch("return " . Name . "(Context)", _SHUTDOWN_REFUSAL_PATTERN),
			"An unrelated or lookalike wrapper never enters the legitimate refusal count.")
}
Test("OnExit: canonical refusal count admits exactly two wrappers", _OTO_RefusalPatternCountsOnlyTwoWrappers)

; A completed native boot reproduced heap corruption after the main exit callback:
; current-tray deletion retained detached registered Menu/callback cycles.
_OTO_RegisteredMenusRetireAfterLastVeto() {
	Body := _StripFullLineComments(_DriverFuncBody("Ergopti_OnShutdown"))
	Assert(Body != "", "the actual lifecycle owner must remain source-visible")
	Terminal := InStr(Body, "ShutdownTerminal := true", true)
	Population := InStr(Body, "MenuPopulation_Shutdown()", true)
	Startup := InStr(Body, "MenuStartupCommands_Shutdown()", true)
	Menus := InStr(Body, "MenuDispatcher_Shutdown()", true)
	Assert(Terminal > 0 && Population > Terminal && Startup > Population && Menus > Startup,
		"accepted shutdown must retire registered detached menus after stopping their producers")
	AssertFalse(RegExMatch(SubStr(Body, Menus), _SHUTDOWN_REFUSAL_PATTERN),
		"menu retirement must never run before a later shutdown veto")
}
Test("menu-terminal-shutdown: registered menus retire only after terminal acceptance",
	_OTO_RegisteredMenusRetireAfterLastVeto)
