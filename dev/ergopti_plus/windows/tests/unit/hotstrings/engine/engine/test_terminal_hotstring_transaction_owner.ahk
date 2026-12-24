; tests/unit/hotstrings/engine/engine/test_terminal_hotstring_transaction_owner.ahk

; ==============================================================================
; MODULE: Terminal Hotstring Transaction Owner Tests
; DESCRIPTION:
; The native capture owns schedule, paced output, canonical commit and replay.
; Every failure path balances synthetic/suppression ownership before replay.
; ==============================================================================

#Requires AutoHotkey v2.0

global _THTO_Runner := 0
global _THTO_Payloads := []
global _THTO_SendLevels := []
global _THTO_SendVerdict := true
global _THTO_Identity := Map("Hwnd", 701, "Pid", 7001)
global _THTO_NativeState := 0

; Runs a case, then ends the render and the fire log an edited word asks for.
_THTO_Case(Body) {
	try Body()
	finally _PrefixInvalidateDeferredEffects()
}

_THTO_IdentityProbe() {
	global _THTO_Identity
	return _THTO_Identity.Clone()
}

_THTO_MetadataProbe(Hwnd, Pid) {
	return Map("Exe", "WindowsTerminal.exe", "Class", "fixture", "Title", "Terminal")
}

_THTO_Schedule(Runner, DelayMs) {
	global _THTO_Runner
	_THTO_Runner := Runner
	return true
}

_THTO_RejectSchedule(Runner, DelayMs) {
	return false
}

_THTO_ThrowSchedule(Runner, DelayMs) {
	throw Error("injected scheduler failure")
}

_THTO_InlineSchedule(Runner, DelayMs) {
	global _HSE_TerminalOwner, _THTO_NativeState
	_THTO_NativeState["InlineSawOwner"] := _HSE_TerminalOwner is Map
	Runner.Call()
	return true
}

_THTO_InlineThenFalseSchedule(Runner, DelayMs) {
	Runner.Call()
	return false
}

_THTO_InlineThenThrowSchedule(Runner, DelayMs) {
	Runner.Call()
	throw Error("injected post-run scheduler failure")
}

_THTO_InlineTwiceSchedule(Runner, DelayMs) {
	Runner.Call()
	Runner.Call()
	return true
}

_THTO_Emit(Payload) {
	global _THTO_Payloads, _THTO_SendLevels, _THTO_SendVerdict
	_THTO_Payloads.Push(Payload)
	_THTO_SendLevels.Push(A_SendLevel)
	return _THTO_SendVerdict
}

_THTO_NoOp(*) {
	return true
}

_THTO_NewNativeState() {
	State := Map(
		"BeginMode", "accept", "CommitModes", [], "AbortModes", [],
		"BeginCalls", [], "CommitCalls", [], "AbortCalls", [],
		"Capturing", false, "InlineSawOwner", false, "OnRelease", 0,
		"ReleaseSnapshots", [])
	State["Port"] := Map(
		"begin_terminal", _THTO_PortBegin.Bind(State),
		"commit_terminal", _THTO_PortRelease.Bind(State, true),
		"abort_terminal", _THTO_PortRelease.Bind(State, false),
		"get_terminal", _THTO_PortGet.Bind(State))
	return State
}

_THTO_PortBegin(State, Token) {
	global _HSE_TerminalOwner
	State["BeginCalls"].Push(Token)
	if State["BeginMode"] == "throw"
		throw Error("injected capture admission failure")
	if State["BeginMode"] != "accept"
		return 0
	State["Capturing"] := true
	State["BeginSawOwner"] := _HSE_TerminalOwner is Map
	return 1
}

_THTO_PortRelease(State, Committed, Token) {
	global HSE_Buffer, _HSE_TerminalOwner, _PrefixWatcherSuppressed
	Calls := Committed ? State["CommitCalls"] : State["AbortCalls"]
	Calls.Push(Token)
	Modes := Committed ? State["CommitModes"] : State["AbortModes"]
	Mode := Modes.Length ? Modes.RemoveAt(1) : "accept"
	State["ReleaseSnapshots"].Push(Map(
		"committed", Committed, "buffer", HSE_Buffer,
		"owner_cleared", !(_HSE_TerminalOwner is Map),
		"prefix_depth", _PrefixWatcherSuppressed,
		"synthetic_depth", Keystats.synth_active))
	OnRelease := State["OnRelease"]
	if HasMethod(OnRelease, "Call")
		OnRelease.Call()
	if Mode == "throw"
		throw Error("injected replay failure")
	if Mode != "accept"
		return 0
	State["Capturing"] := false
	return 1
}

_THTO_PortGet(State, Token) {
	return Map("token", Token, "phase", State["Capturing"] ? 1 : 0,
		"queued", 0, "replayed", 0, "last_os_error", 0,
		"release_kind", 0)
}

_THTO_MakeOwner(CommitFn := 0) {
	global HSE_Buffer, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global _PrefixInputContextGeneration, _PrefixDeferredGeneration
	global _THTO_Identity, _THTO_NativeState
	Owner := Map(
		"Id", 1, "Pending", true, "Backspaces", 7, "EraseUnits", 7,
		"PlainInsertedText", "XGBoost", "SendPayload", "{Text}XGBoost",
		"EndCharPart", "", "OnlyText", true, "DelayMs", 20,
		"EmitFn", _THTO_Emit, "DelayFn", _THTO_NoOp,
		"BufferSnapshot", HSE_Buffer,
		"Hwnd", _THTO_Identity["Hwnd"], "Pid", _THTO_Identity["Pid"],
		"RegistryGeneration", HSE_RegistryGeneration,
		"DecisionGeneration", HSE_RuntimeDecisionGeneration,
		"InputGeneration", _PrefixInputContextGeneration,
		"LifecycleGeneration", _PrefixDeferredGeneration,
		"Trigger", "xgboost", "ReplacementForLog", "XGBoost",
		"HType", "star", "Category", "fixture", "Section", "fixture",
		"IsPrivate", false,
		"SyntheticOwner", KL_MarkSynthetic("hotstring"),
		"Port", _THTO_NativeState["Port"])
	if HasMethod(CommitFn, "Call")
		Owner["CommitFn"] := CommitFn
	return Owner
}

_THTO_Reset() {
	global HSE_Buffer, _PrefixBuffer, _HSE_TerminalOwner
	global _HSE_TerminalReplayPending, _HSE_TerminalReplaying
	global _THTO_Runner, _THTO_Payloads, _THTO_SendLevels
	global _THTO_SendVerdict, _THTO_Identity
	global _THTO_NativeState, _HSE_FireLogQueue, _HSE_FireLogScheduled
	global _PrefixWatcherSuppressed, _LLM_NavEventOwnerStarted
	global _LLM_NavEventOwnerQuarantined, _LLM_NavEventOwnerStarting
	global _LLM_NavEventOwnerStartRollbackPending, _LLM_NavEventOwnerStopping
	global _LLM_NavEventOwnerStopPending, _LLM_NavEventOwnerPendingStopRecovery
	global _LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerPort
	; A committed expansion asks for a redraw, whose low-priority timer never runs
	; while a test does: it would stay for the next one.
	_PrefixInvalidateDeferredEffects()
	HSE_Buffer := "xgboost"
	_PrefixBuffer := "xgboost"
	_HSE_TerminalOwner := 0
	_HSE_TerminalReplayPending := 0
	_HSE_TerminalReplaying := false
	_THTO_Runner := 0
	_THTO_Payloads := []
	_THTO_SendLevels := []
	_THTO_SendVerdict := true
	_THTO_Identity := Map("Hwnd", 701, "Pid", 7001)
	_THTO_NativeState := _THTO_NewNativeState()
	_HSE_FireLogQueue := []
	_HSE_FireLogScheduled := true
	_PrefixWatcherSuppressed := 1
	Keystats.synth_active := 0
	Keystats.synth_type := "none"
	Keystats.synth_owners := []
	Keystats.synth_private := false
	_LLM_NavEventOwnerStarted := true
	_LLM_NavEventOwnerQuarantined := false
	_LLM_NavEventOwnerStarting := false
	_LLM_NavEventOwnerStartRollbackPending := false
	_LLM_NavEventOwnerStopping := false
	_LLM_NavEventOwnerStopPending := false
	_LLM_NavEventOwnerPendingStopRecovery := false
	_LLM_NavEventOwnerLifecycleQuiesced := false
	_LLM_NavEventOwnerPort := _THTO_NativeState["Port"]
	OutputHostResolverConfigure(_THTO_IdentityProbe, _THTO_MetadataProbe)
}

_THTO_CommitThrows(Owner, TrailingText) {
	throw Error("injected canonical commit failure")
}

_THTO_AppendPostedChar(Owner, Char) {
	global HSE_Buffer, _PrefixBuffer
	HSE_Buffer .= Char
	_PrefixBuffer .= Char
	Owner["TrailingText"] .= Char
	Owner["TrailingChars"].Push(Char)
}

_THTO_ReplayVisibleChar(State, Char) {
	global HSE_Buffer, _PrefixBuffer
	State["VisibleReplayCalls"] := State.Get("VisibleReplayCalls", 0) + 1
	State["VisibleReplayOrder"] := State.Get("VisibleReplayOrder", "") . Char
	if !State.Has("CanonicalBeforeVisibleReplay")
		State["CanonicalBeforeVisibleReplay"] := HSE_Buffer
	HSE_Buffer .= Char
	_PrefixBuffer .= Char
	if Char == "q"
		State["SecondMatches"] := State.Get("SecondMatches", 0) + 1
	return true
}

_THTO_ScheduleEmitCommitReleaseOrder() {
	global HSE_Buffer, _PrefixBuffer, _THTO_Runner, _THTO_Payloads
	global _THTO_NativeState, _THTO_SendLevels, _HSE_FireLogQueue
	_THTO_Reset()
	Owner := _THTO_MakeOwner()
	Owner["ReplayVisibleFn"] := _THTO_ReplayVisibleChar.Bind(
		_THTO_NativeState)
	Result := _HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule)
	AssertTrue(Result is Map)
	AssertTrue(_THTO_NativeState["BeginSawOwner"])
	; The native hook event for q may already have passed immediately before
	; Begin acquired capture, while its deferred OnChar callback is still queued
	; behind the completing trigger callback. Model that exact boundary: q is
	; visible and canonical before the delayed runner, while every later physical
	; edge belongs to native capture.
	_THTO_AppendPostedChar(Owner, "q")
	PreviousSendLevel := A_SendLevel
	try {
		SendLevel(7)
		AssertTrue(_THTO_Runner.Call())
		AssertEqual(7, A_SendLevel,
			"the terminal transaction must restore its caller's send level")
	} finally SendLevel(PreviousSendLevel)
	AssertEqual("{BackSpace}{BackSpace}{BackSpace}{BackSpace}{BackSpace}{BackSpace}{BackSpace}{BackSpace}{Text}XGBoostq",
		_THTO_Payloads[1])
	AssertEqual(0, _THTO_SendLevels[1],
		"terminal output must cross native capture below the prefix InputHook level")
	AssertEqual("XGBoostq", HSE_Buffer)
	AssertEqual("XGBoost", _THTO_NativeState["CanonicalBeforeVisibleReplay"])
	AssertEqual("q", _THTO_NativeState["VisibleReplayOrder"])
	AssertEqual(1, _THTO_NativeState["SecondMatches"])
	AssertEqual(1, _HSE_FireLogQueue.Length)
	Snapshot := _THTO_NativeState["ReleaseSnapshots"][1]
	AssertTrue(Snapshot["committed"])
	AssertEqual("XGBoost", Snapshot["buffer"])
	AssertTrue(Snapshot["owner_cleared"])
	AssertEqual(0, Snapshot["prefix_depth"])
	AssertEqual(0, Snapshot["synthetic_depth"])
}
Test("terminal transaction: schedule emit commit and replay are one owner (ahk-001)",
	_THTO_Case.Bind(_THTO_ScheduleEmitCommitReleaseOrder))

_THTO_FailuresAbortWithoutLeakingOwnership() {
	global HSE_Buffer, _THTO_Runner, _THTO_SendVerdict
	global _THTO_NativeState, _HSE_TerminalOwner, _PrefixWatcherSuppressed
	_THTO_Reset()
	Owner := _THTO_MakeOwner()
	AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
	_THTO_SendVerdict := false
	AssertFalse(_THTO_Runner.Call())
	AssertEqual("xgboost", HSE_Buffer)
	AssertEqual(1, _THTO_NativeState["AbortCalls"].Length)
	AssertFalse(_HSE_TerminalOwner is Map)
	AssertEqual(0, _THTO_NativeState["ReleaseSnapshots"][1]["prefix_depth"])
	for Scheduler in [_THTO_RejectSchedule, _THTO_ThrowSchedule] {
		_THTO_Reset()
		Owner := _THTO_MakeOwner()
		Result := true
		try Result := _HSE_BeginOwnedTerminalTransaction(Owner, Scheduler)
		catch
			Result := false
		AssertFalse(Result)
		AssertEqual(1, _THTO_NativeState["AbortCalls"].Length)
		AssertFalse(_HSE_TerminalOwner is Map)
		AssertEqual(0, _PrefixWatcherSuppressed)
		AssertEqual(0, Keystats.synth_active)
	}
}
Test("terminal transaction: sender and scheduler failures abort exactly once (ahk2-01)",
	_THTO_Case.Bind(_THTO_FailuresAbortWithoutLeakingOwnership))

_THTO_CommitFailureCannotWedgeOwner() {
	global _THTO_Runner, _THTO_NativeState, _HSE_TerminalOwner
	global _PrefixWatcherSuppressed
	_THTO_Reset()
	Owner := _THTO_MakeOwner(_THTO_CommitThrows)
	AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
	AssertFalse(_THTO_Runner.Call())
	AssertFalse(_HSE_TerminalOwner is Map)
	AssertEqual(0, _PrefixWatcherSuppressed)
	AssertEqual(0, Keystats.synth_active)
	AssertEqual(1, _THTO_NativeState["AbortCalls"].Length)
}
Test("terminal transaction: fallible canonical commit cannot wedge owner (ahk2-02)",
	_THTO_Case.Bind(_THTO_CommitFailureCannotWedgeOwner))

_THTO_ReplayFailureRetainsExactRetry() {
	global HSE_Buffer, _THTO_Runner, _THTO_NativeState
	global _HSE_TerminalReplayPending
	_THTO_Reset()
	_THTO_NativeState["CommitModes"] := ["refuse", "accept"]
	Owner := _THTO_MakeOwner()
	Owner["ReplayVisibleFn"] := _THTO_ReplayVisibleChar.Bind(
		_THTO_NativeState)
	AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
	_THTO_AppendPostedChar(Owner, "q")
	AssertTrue(_THTO_Runner.Call())
	AssertTrue(_HSE_TerminalReplayPending is Map)
	AssertEqual(1, _THTO_NativeState["CommitCalls"].Length)
	AssertEqual("XGBoost", HSE_Buffer,
		"visible suffix replay must wait for the native release receipt")
	AssertFalse(_THTO_NativeState.Has("VisibleReplayCalls"))
	; A partially accepted SendInput prefix has reached the terminal, but its
	; deferred OnChar callback must remain behind the older pre-admission suffix.
	AssertTrue(_HSE_RetainTerminalReplayChar("r"))
	AssertEqual("XGBoost", HSE_Buffer)
	AssertTrue(_HSE_RetryTerminalReplay())
	AssertFalse(_HSE_TerminalReplayPending is Map)
	AssertEqual(2, _THTO_NativeState["CommitCalls"].Length)
	AssertEqual(2, _THTO_NativeState["VisibleReplayCalls"])
	AssertEqual("qr", _THTO_NativeState["VisibleReplayOrder"])
	AssertEqual("XGBoostqr", HSE_Buffer)
}
Test("terminal transaction: partial native replay retains one exact retry (ahk-001)",
	_THTO_Case.Bind(_THTO_ReplayFailureRetainsExactRetry))

_THTO_InlineSchedulerSeesPublishedOwner() {
	global _THTO_NativeState
	_THTO_Reset()
	Owner := _THTO_MakeOwner()
	Result := _HSE_BeginOwnedTerminalTransaction(Owner, _THTO_InlineSchedule)
	AssertTrue(Result is Map)
	AssertTrue(Result["FinalSucceeded"])
	AssertTrue(_THTO_NativeState["InlineSawOwner"])
}
Test("terminal transaction: inline scheduler sees owner before callback (ahk2-01)",
	_THTO_Case.Bind(_THTO_InlineSchedulerSeesPublishedOwner))

_THTO_InlineSchedulerTerminalVerdictIsIdempotent() {
	global _THTO_NativeState
	for Scheduler in [
		_THTO_InlineThenFalseSchedule,
		_THTO_InlineThenThrowSchedule,
		_THTO_InlineTwiceSchedule
	] {
		_THTO_Reset()
		Owner := _THTO_MakeOwner()
		Result := _HSE_BeginOwnedTerminalTransaction(Owner, Scheduler)
		AssertTrue(Result is Map)
		AssertTrue(Result["FinalSucceeded"])
		AssertEqual(1, _THTO_NativeState["CommitCalls"].Length,
			"an inline runner can commit its native capture only once")
		AssertEqual(0, _THTO_NativeState["AbortCalls"].Length,
			"a scheduler verdict after inline completion cannot abort the commit")
		AssertEqual(0, _PrefixWatcherSuppressed)
		AssertEqual(0, Keystats.synth_active)
	}
}
Test("terminal transaction: inline false throw and duplicate callbacks stay terminal (ahk2-02)",
	_THTO_Case.Bind(_THTO_InlineSchedulerTerminalVerdictIsIdempotent))

_THTO_EachOwnershipGenerationAbortsBeforeOutput() {
	global HSE_RegistryGeneration, _PrefixDeferredGeneration
	global _PrefixInputContextGeneration, _THTO_Runner, _THTO_Payloads
	global _THTO_Identity
	Mutations := [
		(*) => (_THTO_Identity := Map("Hwnd", 702, "Pid", 7002)),
		(*) => (_PrefixDeferredGeneration += 1),
		(*) => (HSE_RegistryGeneration += 1),
		(*) => (_PrefixInputContextGeneration += 1)
	]
	for Mutate in Mutations {
		_THTO_Reset()
		Owner := _THTO_MakeOwner()
		AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
		Mutate.Call()
		AssertFalse(_THTO_Runner.Call())
		AssertEqual(0, _THTO_Payloads.Length)
		AssertFalse(_HSE_TerminalOwner is Map,
			"a stale generation must retire the exact AHK owner")
		AssertEqual(1, _THTO_NativeState["AbortCalls"].Length,
			"a stale generation must abort native capture exactly once")
		AssertEqual(0, _PrefixWatcherSuppressed,
			"a stale generation must balance prefix suppression before replay")
		AssertEqual(0, Keystats.synth_active,
			"a stale generation must balance synthetic ownership before replay")
	}
}
Test("terminal transaction: every ownership generation is revalidated",
	_THTO_Case.Bind(_THTO_EachOwnershipGenerationAbortsBeforeOutput))

_THTO_ReplayedSecondMatchRunsExactlyOnce() {
	global HSE_Buffer, _THTO_Runner, _THTO_NativeState
	_THTO_Reset()
	Owner := _THTO_MakeOwner()
	Owner["ReplayVisibleFn"] := _THTO_ReplayVisibleChar.Bind(
		_THTO_NativeState)
	AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
	_THTO_AppendPostedChar(Owner, "q")
	_THTO_AppendPostedChar(Owner, "z")
	AssertTrue(_THTO_Runner.Call())
	AssertEqual("qz", _THTO_NativeState["VisibleReplayOrder"])
	AssertEqual(2, _THTO_NativeState["VisibleReplayCalls"])
	AssertEqual(1, _THTO_NativeState["SecondMatches"])
	AssertEqual("XGBoostqz", HSE_Buffer)
}
Test("terminal transaction: posted suffix re-enters matching in order exactly once (ahk-001)",
	_THTO_Case.Bind(_THTO_ReplayedSecondMatchRunsExactlyOnce))

/** Compare paced native erasure with the canonical UTF-16 transaction. */
_THTO_UnicodeErase(Raw := false) {
	global HSE_Buffer, _PrefixBuffer, _THTO_NativeState, _THTO_Runner, _THTO_Payloads
	_THTO_Reset()
	Emoji := Chr(0x1F600)
	HSE_Buffer := "A" . Emoji . "x"
	_PrefixBuffer := HSE_Buffer
	Window := Gui()
	EditControl := Window.AddEdit(, HSE_Buffer . Emoji)
	Window.Show("Hide")
	SendMessage(0x00B1, StrLen(EditControl.Value), StrLen(EditControl.Value), EditControl)
	try {
		if Raw {
			Callback := (EndChar, PrepareOnly := false) =>
				{Prepared: PrepareOnly, Ok: true, Bs: 2, Ins: "R"}
			Spec := {RawCallback: true, Callback: Callback, Trigger: Emoji . "x",
				Category: "fixture", Section: "fixture", IsPrivate: false}
			Host := Map("Valid", true, "Hwnd", 701, "Pid", 7001,
				"Exe", "WindowsTerminal.exe", "Title", "Terminal")
			Owner := _HSE_DispatchTerminalRawCallback(Spec, "", Host, _THTO_Schedule, _THTO_Emit)
			AssertTrue(Owner is Map, "the raw constructor must admit the transaction")
			AssertEqual(2, Owner["Backspaces"])
			AssertEqual(3, Owner["EraseUnits"])
		} else {
			Owner := _THTO_MakeOwner()
			Owner["Backspaces"] := 2
			Owner["EraseUnits"] := 3
			Owner["BufferSnapshot"] := HSE_Buffer
			Owner["PlainInsertedText"] := "R"
			Owner["SendPayload"] := "{Text}R"
			AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
		}
		Owner["ReplayVisibleFn"] := _THTO_ReplayVisibleChar.Bind(_THTO_NativeState)
		_THTO_AppendPostedChar(Owner, Emoji)
		AssertTrue(_THTO_Runner.Call())
		AssertEqual("AR", _THTO_NativeState["CanonicalBeforeVisibleReplay"],
			"five UTF-16 units must be removed before suffix replay")
		AssertEqual("AR" . Emoji, HSE_Buffer)
		AssertEqual("AR" . Emoji, _PrefixBuffer)
		AssertEqual(1, _THTO_NativeState["VisibleReplayCalls"])
		AssertEqual("{BackSpace}{BackSpace}{BackSpace}{Text}R" . Emoji,
			_THTO_Payloads[1])
		ControlSend(_THTO_Payloads[1], EditControl)
		Sleep(30)
		AssertEqual(HSE_Buffer, EditControl.Value, "paced keys must produce the same native text")
	} finally {
		Window.Destroy()
		_THTO_Reset()
	}
}
Test("terminal Unicode erasure replays the exact visible suffix (unicode-erase)",
	_THTO_Case.Bind(_THTO_UnicodeErase))
Test("terminal raw Unicode erasure derives its UTF-16 span (unicode-erase)",
	_THTO_UnicodeErase.Bind(true))

/** Prepared raw insertion is literal text, including its posted suffix. */
_THTO_RawLiteralTail() {
	global HSE_Buffer, _PrefixBuffer, _THTO_NativeState, _THTO_Runner, _THTO_Payloads
	_THTO_Reset()
	HSE_Buffer := "Abx"
	_PrefixBuffer := HSE_Buffer
	Window := Gui()
	EditControl := Window.AddEdit(, "Abxq")
	Window.Show("Hide")
	SendMessage(0x00B1, 4, 4, EditControl)
	try {
		Callback := (EndChar, PrepareOnly := false) =>
			{Prepared: PrepareOnly, Ok: true, Bs: 2, Ins: "R"}
		Spec := {RawCallback: true, Callback: Callback, Trigger: "bx",
			Category: "fixture", Section: "fixture", IsPrivate: false}
		Host := Map("Valid", true, "Hwnd", 701, "Pid", 7001,
			"Exe", "WindowsTerminal.exe", "Title", "Terminal")
		Owner := _HSE_DispatchTerminalRawCallback(Spec, "", Host, _THTO_Schedule, _THTO_Emit)
		AssertTrue(Owner is Map)
		Owner["ReplayVisibleFn"] := _THTO_ReplayVisibleChar.Bind(_THTO_NativeState)
		_THTO_AppendPostedChar(Owner, "q")
		AssertTrue(_THTO_Runner.Call())
		ControlSend(_THTO_Payloads[1], EditControl)
		Sleep(30)
		AssertEqual("ARq", EditControl.Value, "the Send mode marker must not become literal output")
		AssertEqual(EditControl.Value, HSE_Buffer)
	} finally {
		Window.Destroy()
		_THTO_Reset()
	}
}
Test("terminal raw callback preserves a literal posted suffix (raw-literal-tail)",
	_THTO_Case.Bind(_THTO_RawLiteralTail))

_THTO_PostedCallbackChunksKeepExactBoundaries() {
	global _THTO_Runner, _THTO_NativeState
	_THTO_Reset()
	Owner := _THTO_MakeOwner()
	Owner["ReplayVisibleFn"] := _THTO_ReplayVisibleChar.Bind(
		_THTO_NativeState)
	AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
	_THTO_AppendPostedChar(Owner, "e" . Chr(0x301))
	AssertTrue(_THTO_Runner.Call())
	AssertEqual(1, _THTO_NativeState["VisibleReplayCalls"],
		"one InputHook callback containing two code points must stay one callback")
	AssertEqual("e" . Chr(0x301), _THTO_NativeState["VisibleReplayOrder"])
}
Test("terminal transaction: posted callback boundaries survive canonical replay (ahk-001)",
	_THTO_Case.Bind(_THTO_PostedCallbackChunksKeepExactBoundaries))

_THTO_RawCallbackPreparesWithoutDirectSend() {
	global HSE_Buffer, _PrefixBuffer, _THTO_Runner, _THTO_Payloads
	global _THTO_NativeState
	_THTO_Reset()
	HSE_Buffer := "a..."
	_PrefixBuffer := "a..."
	DirectCalls := 0
	Raw := (EndChar, PrepareOnly := false) => PrepareOnly
		? { Prepared: true, Ok: true, Bs: 3, Ins: "…" }
		: (++DirectCalls)
	Spec := { RawCallback: true, Callback: Raw, Trigger: "...",
		Category: "fixture", Section: "fixture", IsPrivate: false }
	Host := Map("Valid", true, "Hwnd", 701, "Pid", 7001,
		"Exe", "WindowsTerminal.exe", "Title", "Terminal")
	Result := _HSE_DispatchTerminalRawCallback(
		Spec, "", Host, _THTO_Schedule, _THTO_Emit)
	AssertTrue(Result is Map)
	Result["ReplayVisibleFn"] := _THTO_ReplayVisibleChar.Bind(
		_THTO_NativeState)
	AssertEqual(0, DirectCalls)
	; Same queued-before-admission seam as the normal replacement path.
	_THTO_AppendPostedChar(Result, "q")
	AssertTrue(_THTO_Runner.Call())
	AssertEqual("{BackSpace}{BackSpace}{BackSpace}{BackSpace}{Text}…q", _THTO_Payloads[1])
	AssertEqual("a…q", HSE_Buffer)
}
Test("terminal raw callbacks use the same paced owner (ahk2-07)",
	_THTO_Case.Bind(_THTO_RawCallbackPreparesWithoutDirectSend))

/** Refused capture admission cannot withdraw a successor transaction. */
_THTO_BeginRefusalKeepsSuccessor(Mode) {
	global _HSE_TerminalOwner, _THTO_Runner
	_THTO_Reset()
	Owner := _THTO_MakeOwner()
	Successor := Map("Id", Owner["Id"] + 1, "Pending", true)
	Calls := 0
	Begin(Token) {
		global _HSE_TerminalOwner
		Calls += 1
		AssertEqual(Owner["Id"], Token)
		AssertTrue(_HSE_TerminalOwner == Owner,
			"the original transaction must own capture admission before reentry")
		_HSE_TerminalOwner := Successor
		if Mode == "throw"
			throw Error("injected capture refusal after successor publication")
		return 0
	}
	Owner["Port"]["begin_terminal"] := Begin
	try {
		AssertFalse(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule))
		AssertEqual(1, Calls, "the refusal must come from the actual Begin callout")
		AssertTrue(_HSE_TerminalOwner == Successor,
			"a refused predecessor must preserve the exact published successor")
		AssertTrue(Successor["Pending"])
		AssertFalse(Owner["Pending"])
		AssertFalse(Owner["CaptureAdmitted"])
		AssertEqual(0, _THTO_Runner, "a refused predecessor must not schedule output")
	} finally _THTO_Reset()
}
Test("terminal capture: refused Begin preserves successor (terminal-capture-begin-owner)",
	_THTO_BeginRefusalKeepsSuccessor.Bind("refuse"))
Test("terminal capture: throwing Begin preserves successor (terminal-capture-begin-owner)",
	_THTO_BeginRefusalKeepsSuccessor.Bind("throw"))

; A terminal expansion keeps its undo record once committed, and the immediate
; Backspace's restoration goes out through the same paced capture.
_THTO_UndoRestoresThroughTheCapture() {
	global HSE_Buffer, HSE_Undoable, _THTO_Runner, _THTO_NativeState
	global _PrefixFocusedControlToken, _PrefixWatcherSuppressed, _SendHook, _HSE_FireLogQueue
	SavedFocus := _PrefixFocusedControlToken
	SavedHook := _SendHook
	try {
		_THTO_Reset()
		_PrefixFocusedControlToken := 1
		Owner := _THTO_MakeOwner()
		Owner["UndoTriggerUnits"] := 7
		AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map)
		_THTO_Runner.Call()
		AssertEqual("XGBoost", HSE_Buffer, "control: the expansion committed")
		Undo := HSE_Undoable
		AssertTrue(IsObject(Undo), "a committed terminal expansion keeps its undo record")
		AssertEqual("terminal", Undo.Route, "through the terminal capture")
		AssertEqual("xgboost", Undo.Trigger, "the trigger is the text the fire erased")
		AssertEqual("XGBoost", Undo.Typed, "the typed text is the replacement")
		HSE_Undoable := ""
		Payloads := []
		_SendHook := (Name, Payload, *) => (Payloads.Push(Name . "|" . Payload), true)
		_THTO_Runner := 0
		AssertTrue(HSE_UndoExpansion(Undo, 1, , _THTO_Schedule), "the immediate Backspace owns its effect")
		AssertEqual("", HSE_Buffer, "the line is unknown until the restoration commits")
		AssertEqual(0, Payloads.Length, "nothing is typed before the capture's own turn")
		AssertTrue(HasMethod(_THTO_Runner, "Call"), "the restoration is scheduled on the terminal owner")
		_THTO_Runner.Call()
		Expected := "SendTerminalResult|"
		loop 6
			Expected .= "{BackSpace}"
		AssertEqual(1, Payloads.Length, "one paced burst")
		AssertEqual(Expected . "{Text}xgboost", Payloads[1],
			"the last letter is already gone: six paced Backspaces, then the trigger")
		AssertEqual(2, _THTO_NativeState["CommitCalls"].Length, "the expansion's and the undo's captures commit")
		AssertEqual(0, _PrefixWatcherSuppressed, "the owner released the suppression")
		AssertEqual("xgboost", HSE_Buffer, "the committed restoration gives the buffer the trigger back")
		AssertEqual(1, _HSE_FireLogQueue.Length, "the undo is no second fire")
		AssertEqual("", HSE_Undoable, "and keeps no undo of its own")
	} finally {
		_SendHook := SavedHook
		_PrefixFocusedControlToken := SavedFocus
		_THTO_Reset()
	}
}
Test("terminal undo: an immediate Backspace restores the trigger through the paced capture (backspace-undo)",
	_THTO_Case.Bind(_THTO_UndoRestoresThroughTheCapture))
