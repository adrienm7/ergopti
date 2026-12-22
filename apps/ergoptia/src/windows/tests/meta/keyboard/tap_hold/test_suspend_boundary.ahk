; tests/meta/keyboard/tap_hold/test_suspend_boundary.ahk

; ==============================================================================
; MODULE: Tap-Hold Suspend Boundary Meta Tests
; DESCRIPTION:
; Prevents an in-flight KeyWait from activating a synthetic modifier or the
; navigation layer after native Suspend. Suspend unregisters future hotkeys but
; does not cancel the pseudo-thread already waiting on a physical key.
; ==============================================================================

#Requires AutoHotkey v2.0

; One press through the real owner: the release wait runs SuspendInWait, which
; models a pause arriving while the pseudo-thread sits in KeyWait.
_THSB_OwnPress(SuspendAtEntry, SuspendInWait) {
	World := {Suspended: SuspendAtEntry, Tick: 1000, Downs: 0, Ups: 0, Waits: 0}
	Wait(Name, Seconds) {
		World.Waits += 1
		World.Tick += 200
		World.Suspended := World.Suspended || SuspendInWait
		return true
	}
	Result := TapHoldOwnImmediateModifier("thsb_key", "SC999", "LCtrl", 0.5, Wait,
		(Name) => false, () => World.Tick, (Mod) => (World.Downs += 1, true), (Mod) => (World.Ups += 1, true),
		(*) => "", false, () => World.Suspended)
	World.Result := Result
	return World
}

_THSB_HoldModifierGateChecksSuspendBeforeInjection() {
	Control := _THSB_OwnPress(false, false)
	AssertTrue(Control.Result["tap"], "without a pause the same press is a tap, or this test proves nothing")
	Paused := _THSB_OwnPress(false, true)
	AssertFalse(Paused.Result["tap"], "a Suspend during the release wait must veto the tap")
	AssertEqual(1, Paused.Downs, "the modifier was acquired before the pause")
	AssertEqual(1, Paused.Ups, "the acquired modifier is still released")
	AlreadyPaused := _THSB_OwnPress(true, false)
	AssertEqual(0, AlreadyPaused.Waits, "a press admitted under pause must not wait for its release")
	AssertFalse(AlreadyPaused.Result["tap"], "a press admitted under pause is no tap")
	AssertEqual(1, AlreadyPaused.Ups, "the modifier it pressed is released at once")
}
Test("tap-holds: immediate hold-modifier owners suppress their tap after Suspend (tap-hold-suspend-boundary)",
	_THSB_HoldModifierGateChecksSuspendBeforeInjection)

_THSB_HoldLayerGateChecksSuspendBeforeMutation() {
	global LayerEnabled
	Saved := LayerEnabled
	LayerEnabled := false
	try {
		Suspend(true)
		AssertFalse(ActivateLayer(), "a stale hold candidate is refused under Suspend")
		AssertFalse(LayerEnabled, "the refused activation must not touch the layer")
		Suspend(false)
		AssertTrue(ActivateLayer(), "the same activation succeeds once resumed")
		AssertTrue(LayerEnabled, "the admitted activation publishes the layer")
	} finally {
		Suspend(false)
		LayerEnabled := Saved
	}
}
Test("tap-holds: in-flight hold-layer candidates cannot activate after Suspend (tap-hold-suspend-boundary)",
	_THSB_HoldLayerGateChecksSuspendBeforeMutation)

_THSB_PreArmedSyntheticKeysAreSuspendOwned() {
	Src := _DriverDirsConcat("tap_hold/engine", "keyboard/engine")
	Whole := _DriverSourceNoComments()
	Lifecycle := _DriverFuncBody("Ergopti_OnSuspendEnter")
	Assert(InStr(Lifecycle, "TapHoldReleaseSyntheticKeys()") > 0,
		"Ergopti_OnSuspendEnter must immediately release synthetic tap-hold keys that were armed before an in-flight KeyWait")

	; A direct sustained TextPressKey in a tap-hold module cannot retain a failed
	; Down or Up. The ownership helper is deliberately the sole producer of that
	; raw output; its implementation lives in constants.ahk and is excluded from
	; this sibling scan.
	SplitPath(A_ScriptDir, , &Root)
	Q := Chr(34)
	; Floored, because it was not. This loop scanned the directory by a hardcoded
	; path and asserted per file; when tap_hold/engine was extracted the pattern
	; matched nothing, the body never ran, and every per-file assertion below
	; disappeared without a single failure. A scan that finds no file is a broken
	; scan, never a clean one — the sibling _DriverDirConcat throws for exactly
	; this reason, and this loop predated it.
	; The key modules are the ones the tap-hold aggregate includes, wherever a
	; structure step puts them.
	Aggregate := Root . "\keyboard\adapters\remap.ahk"
	SplitPath(Aggregate, , &AggregateDir)
	Scanned := 0
	Loop Parse, FileRead(Aggregate, "UTF-8"), "`n", "`r" {
		if !RegExMatch(A_LoopField, "^#Include\s+(\S+\.ahk)$", &Included)
			continue
		SplitPath(Included[1], &FileName)
		if (FileName = "constants.ahk")
			continue
		Scanned++
		FileSrc := FileRead(AggregateDir . "\" . StrReplace(Included[1], "/", "\"))
		Assert(!RegExMatch(FileSrc, "TextPressKey\([^`r`n]+,\s*" . Q . "(?:Down|Up)" . Q . "\)"),
			FileName . " must route every sustained key transition through the synthetic owner so failed sends remain retryable")
	}
	Assert(Scanned >= 15,
		"expected the tap-hold key modules to be scanned (got " . Scanned . ") — a moved or renamed "
			. "directory must fail here, not quietly assert nothing")
	; Guard the lifetime class across the entire production driver as well. A
	; future sustained transition may move out of tap_hold/engine; only the two
	; owner-internal sends and the separately modelled pass-through physical Up
	; are allowed to bypass the public ownership pair.
	RawTransitionCount := 0
	Pos := 1
	while Found := RegExMatch(Whole,
		'TextPressKey\([^`r`n]+,\s*"(?:Down|Up)"', &Match, Pos) {
		RawTransitionCount++
		Pos := Found + Match.Len
	}
	; Seven owner-internal transitions: transactional Down, retrying Up, physical
	; Up, lift, restoration Down, unless-owned Up and the Up of the stray LCtrl a
	; synthetic AltGr leaves that no ledger owns (issue #109). Restoration
	; compensation reuses the retrying Up and cannot bypass the pending ledger.
	AssertEqual(7, RawTransitionCount,
		"the complete driver may contain only the owner-internal sustained transitions; every other sustained transition must route through an explicit owner")
	PhysicalRelease := _DriverFuncBody("TapHoldReleasePhysicalKey")
	Assert(InStr(PhysicalRelease, 'Ok := TextPressKey(Key, "Up", false)') > 0,
		"the sole untracked sustained transition must remain the status-bearing physical-key release helper")
	for Owner, Transition in Map(
			"TapHoldLiftKey", 'TextPressKey(Name, "Up", false)',
			"TapHoldRestoreLiftedKey", 'Ok := TextPressKey([Name], "Down", false, Transition)',
			"TapHoldReleaseUnlessOwned", 'Ok := TextPressKey(Name, "Up", false)',
			"_TH_ReleaseStrayAltGrLCtrl", 'Released := TextPressKey("LCtrl", "Up", false)') {
		Body := _DriverFuncBody(Owner)
		Assert(Body != "" and InStr(Body, Transition) > 0,
			Owner . " must own its sustained transition and report its verdict")
	}
	Assert(InStr(Src, "TapHoldSyntheticKeyDown") > 0 and InStr(Src, "TapHoldSyntheticKeyUp") > 0,
		"tap-hold modules must use the synthetic-key ownership pair around every cross-KeyWait modifier")
}
Test("tap-holds AHK-03: every pre-armed synthetic key is released by the suspend owner (tap-hold-suspend-boundary)",
	_THSB_PreArmedSyntheticKeysAreSuspendOwned)

; AHK-03: every process-lifecycle boundary must drain the same synthetic-key
; owner before slower teardown can delay it. Suspend had this cleanup; OnExit
; did not, so quitting during KeyWait left the OS modifier down permanently.
_THSB_SuspendAndShutdownShareEarlySyntheticCleanup() {
	for Fn in ["Ergopti_OnSuspendEnter", "Ergopti_OnShutdown"] {
		Body := _StripFullLineComments(_DriverFuncBody(Fn))
		Assert(Body != "", Fn . " must exist for synthetic-key lifecycle parity")
		ReleasePos := Fn == "Ergopti_OnShutdown"
			? InStr(Body, "try SyntheticReleased := TapHoldShutdownReleaseGate()")
			: InStr(Body, "TapHoldReleaseSyntheticKeys()")
		Assert(ReleasePos > 0,
			Fn . " must call the bounded synthetic-key owner drain")
		if (Fn == "Ergopti_OnShutdown") {
			RefusalPos := InStr(Body, "if !SyntheticReleased")
			AbortPos := InStr(Body, _SHUTDOWN_REFUSAL_MARKER, , RefusalPos)
			RetryPos := InStr(Body, "SetTimer(TapHoldReleaseSyntheticKeys, -1)", , RefusalPos)
			Assert(RefusalPos > ReleasePos and RetryPos > RefusalPos
				and AbortPos > RetryPos,
				"shutdown must retry and abort exit rather than destroy a failed release owner")
		}
		Compared := 0
		for _, Cleanup in ["LoggerStart", "GestureScreenshotCancelAll", "GetSelectionCancel", ".Stop()",
			"TooltipHide", "LLM_Engine_StopGeneration", "KLPF_CancelBuild", "UIASW_Stop",
			"KL_Stop", "HotstringPrefixWatcherStop", "HookDispatcher.Stop",
			"KLWV_CloseAll", "OllamaWV_Close", "_Updater_AbortStagingOnExit"] {
			CleanupPos := InStr(Body, Cleanup)
			if (CleanupPos = 0)
				continue
			Compared++
			Assert(CleanupPos > ReleasePos,
				Fn . " must release OS-level modifiers before slower subsystem teardown: " . Cleanup)
		}
		Assert(Compared >= 6,
			Fn . " lifecycle-order test must compare the synthetic release against the teardown class, not one hand-picked sibling")
	}
}
Test("tap-holds AHK-03: Suspend and Shutdown share the early bounded synthetic-key cleanup",
	_THSB_SuspendAndShutdownShareEarlySyntheticCleanup)

; The ledger is shared by hotkey finalizers and lifecycle callbacks. Critical
; must cover only the snapshot/send/commit transaction, always restore the
; caller's setting, and never grow around a wait or file/registry operation.
_THSB_SyntheticLedgerTransactionsUseShortCriticalSpans() {
	for Fn in ["TapHoldReleasePhysicalKey", "TapHoldSyntheticKeyDown",
		"TapHoldSyntheticKeyUp", "TapHoldReleaseSyntheticKeys"] {
		Body := _DriverFuncBody(Fn)
		Assert(Body != "", Fn . " must exist for the synthetic-ledger atomicity guard")
		EnterPos := InStr(Body, 'Critical("On")')
		RestorePos := InStr(Body, "Critical(PreviousCritical)")
		Assert(EnterPos > 0 and RestorePos > EnterPos,
			Fn . " must restore its short Critical span after the ledger/send commit")
		CriticalBody := SubStr(Body, EnterPos, RestorePos - EnterPos)
		Assert(!RegExMatch(CriticalBody, "\bLogger(?:Start|Success|Debug|Info|Warn|Error|Fatal)\s*\("),
			Fn . " must defer synchronous file logging until after Critical is restored")
		Assert(!RegExMatch(Body, "i)\b(KeyWait|Sleep|FileRead|FileOpen|RegRead|DllCall)\s*\("),
			Fn . " must not hold Critical across waits, file/registry I/O, or raw OS calls")
	}
	DownBody := _DriverFuncBody("TapHoldSyntheticKeyDown")
	RetryBody := _DriverFuncBody("_TH_RetrySyntheticKeyRelease")
	Assert(RetryBody != "", "the release retry helper must exist for the Critical I/O guard")
	Assert(InStr(DownBody, 'TextPressKey(KeysToPress, "Down", false, Transition)') > 0,
		"all 0->1 keys must enter one sender-owned Array transaction with an explicit rollback outcome")
	Assert(InStr(DownBody, "Transition.RollbackFailedKeys") > 0
		and InStr(DownBody, "_TH_MarkSyntheticKeyReleasePending(Name)") > 0,
		"failed compensating Ups must move into the release-pending ledger before Critical is restored")
	Assert(InStr(RetryBody, 'TextPressKey(Key, "Up", false)') > 0,
		"synthetic Up failures must defer synchronous ERROR flushing until Critical is restored")
	PhysicalBody := _DriverFuncBody("TapHoldReleasePhysicalKey")
	Assert(InStr(PhysicalBody, 'TextPressKey(Key, "Up", false)') > 0,
		"physical early release must also defer synchronous ERROR flushing until Critical is restored")
}
Test("tap-holds AHK-03: synthetic ownership uses short transactional Critical spans",
	_THSB_SyntheticLedgerTransactionsUseShortCriticalSpans)

; The owner verdict is part of the public contract. A caller that continues
; into KeyWait after a false Down recreates an untracked final Up and can clear
; a physical modifier. Derive every production call so a new sibling joins the
; guard automatically instead of extending a hand-maintained filename list.
_THSB_EverySyntheticDownCallerConsumesTheVerdict() {
	Src := _DriverSourceNoComments()
	Needle := "m)^[^`r`n]*TapHoldSyntheticKeyDown\([^`r`n]*"
	Pos := 1
	CallCount := 0
	while Found := RegExMatch(Src, Needle, &Match, Pos) {
		Line := Match[0]
		Pos := Found + Match.Len
		if RegExMatch(Line, "^\s*TapHoldSyntheticKeyDown\([^{}]*\)\s*\{")
			continue
		if RegExMatch(Line, "^\s*KeyDownFn\s*:=\s*\(Key\)\s*=>\s*TapHoldSyntheticKeyDown\(Key, Owner\)")
			continue ; The unchanged verdict is consumed by the common owner below.
		if RegExMatch(Line, "^\s*global _TapDancePressKeys\s*:=\s*\(Keys, Owner\)\s*=>\s*TapHoldSyntheticKeyDown\(Keys, Owner\)")
			continue ; The unchanged verdict is consumed by the tap dance's hold below.
		CallCount++
		Assert(RegExMatch(Line, "i)^\s*if\b[^`r`n]*!\s*TapHoldSyntheticKeyDown\("),
			"every synthetic Down caller must stop when ownership is not proven: " . Line)
	}
	OwnerBody := _DriverFuncBody("TapHoldOwnImmediateModifier")
	Assert(InStr(OwnerBody, "if !KeyDownFn.Call(ModKey)") > 0,
		"the common immediate owner must stop before waiting/tapping when modifier Down is unproved")
	DanceBody := _DriverFuncBody("_TapDancePressHold")
	Assert(RegExMatch(DanceBody, 'if\b[^\r\n]*_TapDancePressKeys\.Call\([^\r\n]*\)\s*Held\["mods"\] := '),
		"a tap dance's hold must own its modifier only when its Down is proven")
	; Four direct callers remain (Tab, RCtrl, two LAlt paths) since the CapsLock
	; Ctrl wrapper was retired (synthetic-user-held-2026-09-25).
	Assert(CallCount >= 4,
		"the remaining direct synthetic-Down caller class plus the shared owner must stay enumerated")
}
Test("tap-holds AHK-03: every synthetic Down caller consumes the ownership verdict",
	_THSB_EverySyntheticDownCallerConsumesTheVerdict)

; The pass-through LAlt/RCtrl tap paths have a real physical key-up as their
; fallback, so they use a separate helper instead of fabricating a synthetic
; owner. They still must suppress the tap action when the early Up fails.
_THSB_EveryPhysicalReleaseCallerConsumesTheVerdict() {
	Src := _DriverSourceNoComments()
	Needle := "m)^[^`r`n]*TapHoldReleasePhysicalKey\([^`r`n]*"
	Pos := 1
	CallCount := 0
	while Found := RegExMatch(Src, Needle, &Match, Pos) {
		Line := Match[0]
		Pos := Found + Match.Len
		if InStr(Line, "TapHoldReleasePhysicalKey(Key) {")
			continue
		CallCount++
		Assert(RegExMatch(Line, "i)^\s*if\b[^`r`n]*!\s*TapHoldReleasePhysicalKey\("),
			"every pass-through physical release caller must suppress its tap action on failure: " . Line)
	}
	Assert(CallCount >= 2,
		"the verdict guard must enumerate both LAlt and RCtrl pass-through release paths")
}
Test("tap-holds AHK-03: every physical early-release caller consumes its verdict",
	_THSB_EveryPhysicalReleaseCallerConsumesTheVerdict)

; F45 (audit 2026-07-20): every nav-layer mapping routes through the send-based
; ActionLayer except SC031, which called WinMaximize("A") directly with no try —
; WinMaximize throws TargetError when no window is active (tray-only desktop, or the
; foreground window closing mid-press), and layer handlers must not throw.
_THSB_WindowVerbsAreGuarded() {
	SplitPath(A_ScriptDir, , &WindowsDir)
	Src := ""
	try Src := FileRead(WindowsDir . "\keyboard\engine\layers\nav_layer.ahk")
	Assert(Src != "", "keyboard/engine/layers/nav_layer.ahk must be readable")
	Code := _StripFullLineComments(Src)
	for Verb in ["WinMaximize(", "WinMinimize(", "WinRestore("] {
		Pos := InStr(Code, Verb)
		while (Pos > 0) {
			; The statement must be guarded: a `try ` immediately precedes the call.
			Before := SubStr(Code, Max(1, Pos - 6), Min(6, Pos - 1))
			Assert(InStr(Before, "try ") > 0,
				"every window-management call in the nav layer must be wrapped in try — " . Verb . " throws when no window is active")
			Pos := InStr(Code, Verb, , Pos + 1)
		}
	}
}
Test("tap-holds: nav-layer window verbs are guarded against a missing active window",
	_THSB_WindowVerbsAreGuarded)
