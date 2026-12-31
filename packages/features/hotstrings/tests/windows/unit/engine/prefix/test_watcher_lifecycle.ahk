; tests/unit/hotstrings/engine/prefix/test_watcher_lifecycle.ahk

; ==============================================================================
; MODULE: Watcher Start, Stop and Native Callbacks
; DESCRIPTION:
; What starting the word watcher installs, what stopping it takes away, and that
; no error or outdated key event gets through its two keyboard callbacks. The
; scene below is shared by the watcher's other test files: it gives the watcher
; a state of its own and puts everything back, whatever the scenario did.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The scene =======
; ============================
; ============================

; What the watcher and the engine keep between two keys.
global _HWX_STATE := ["_PrefixBuffer", "_PrefixContentGeneration", "_PrefixFocusedControlToken", "_PrefixInputContextGeneration",
	"_PrefixLastKeyTick", "_PrefixIdleForgotten", "_PrefixEndKeyClaim", "_PrefixEndKeyProbe", "_PrefixSendChordProbe",
	"_PrefixPrivateResidue", "_PrefixInputHook",
	"_PrefixIndexRebuildPending", "_PrefixWatcherSuppressed", "_KLLastShownSuggestion", "_PrefixVisibleFireDecisions", "_HSE_FireLogQueue",
	"_HSE_FireLogScheduled", "_HSE_FireLogScheduledGeneration", "_HSE_FireLogTimer", "_PrefixDeferredGeneration",
	"_PrefixRenderScheduledGeneration", "_PrefixRenderTimer", "_PrefixLastDrawWallMs", "_PrefixRenderQueuedWallMs", "_PrefixIndex",
	"_TriggerSet", "_TooltipGeneration", "_TooltipActiveSurface", "_TooltipRequestSerial", "HSE_Buffer", "HSE_Suppressed",
	"HSE_StartIsWordBoundary", "HSE_StartIsLineStart", "HSE_LastEndChar", "HSE_TypoNbspStripped", "HSE_LongerWin", "HSE_PrivateAncestry",
	"HSE_Undoable", "_HSE_TerminalOwner", "_UIA_SelectionCache", "HSE_RegistryGeneration", "HSE_RuntimeDecisionGeneration",
	"HSE_RegistryTransitionDepth", "HSE_RebuildInProgress", "HSE_WORD_TERMINATORS", "Features", "ScriptInformation", "_PrefixModifierIsDown",
	"TapHold", "_WS_ACTIVE_PAIRS", "_HotstringExtensionPacks", "_ALTGR_KANA_FIXUP", "_ALTGR_LAYOUT_PROBE"]

_HWX_Get(Name) {
	global
	return { Known: IsSet(%Name%), Value: IsSet(%Name%) ? %Name% : 0 }
}

_HWX_Set(Name, Value?) {
	global
	%Name% := IsSet(Value) ? Value : unset
}

; Longer than the 17 ms AutoHotkey leaves a new thread alone.
global _HWX_BUSY_MS := 60

/**
 * Runs Body on an empty watcher, then puts back the state, the functions, the
 * pause and the thread's Critical, which every callback must have given back.
 * @param {Array} Fakes Rows of _HUI_With.
 * @param {Func} Body
 * @param {Map} State Global name to its value for the scenario.
 * @returns {Any} What Body returned.
 */
_HWX_Scene(Fakes, Body, State := Map()) {
	global _HWX_STATE, _PrefixRenderTimer, _HSE_FireLogTimer
	Saved := Map(), Suspended := A_IsSuspended, Metrics := Keystats.initialized
	for Name in _HWX_STATE
		Saved[Name] := _HWX_Get(Name)
	PreviousCritical := Critical("Off")
	try {
		for Name, Value in _HWX_Empty()
			_HWX_Set(Name, Value)
		for Name, Value in State
			_HWX_Set(Name, Value)
		Answer := _HUI_With(Fakes, Body)
		AssertTrue(A_IsCritical == 0, "the caller can be interrupted again")
		return Answer
	} finally {
		if A_IsSuspended != Suspended
			Suspend(Suspended)
		TimerCancel(_PrefixRenderTimer), TimerCancel(_HSE_FireLogTimer)
		for Name in _HWX_STATE
			_HWX_Set(Name, Saved[Name].Known ? Saved[Name].Value : unset)
		Keystats.initialized := Metrics
		Critical(PreviousCritical)
	}
}

_HWX_Empty() => Map("_PrefixBuffer", "", "HSE_Buffer", "", "_PrefixFocusedControlToken", 7, "_PrefixIdleForgotten", 0, "_PrefixEndKeyClaim", 0,
	"_PrefixPrivateResidue", false, "_PrefixInputHook", 0, "_PrefixWatcherSuppressed", 0, "HSE_Suppressed", 0, "_KLLastShownSuggestion", "",
	"_PrefixVisibleFireDecisions", [], "_HSE_FireLogQueue", [], "_HSE_FireLogScheduled", false, "_HSE_FireLogScheduledGeneration", -1,
	"_HSE_FireLogTimer", 0, "_PrefixRenderScheduledGeneration", -1, "_PrefixRenderTimer", 0, "_PrefixLastDrawWallMs", 0,
	"_PrefixRenderQueuedWallMs", 0, "_PrefixLastKeyTick", "", "HSE_StartIsWordBoundary", true, "HSE_StartIsLineStart", false,
	"HSE_Undoable", "", "HSE_PrivateAncestry", "", "HSE_LongerWin", 0, "HSE_LastEndChar", "", "_UIA_SelectionCache", 0)

; A function that notes its level, module and values, never its wording.
_HWX_Log(Calls, Level) => (Module, Wording, Values*) => Calls.Push(Level . ":" . Module . (Values.Length ? "|" . _HUI_Join(Values) : ""))

; What Calls holds, then an empty list for the next step.
_HWX_Take(Calls) {
	Text := _HUI_Join(Calls, " ")
	Calls.Length := 0
	return Text
}

_HWX_Break() {
	throw Error("broken")
}

; Equal in value and case; both are named when they are not.
AssertExact(Expected, Actual, Why := "") => AssertTrue(Expected == Actual, Why . " expected « " . Expected . " », found « " . Actual . " »")





; =================================
; =================================
; ======= 2/ Starting it up =======
; =================================
; =================================

; What the driver held before any test ran.
global _HWX_Boot := Map("buffer", _PrefixBuffer, "content", _PrefixContentGeneration, "focus", _PrefixFocusedControlToken,
	"context", _PrefixInputContextGeneration, "tick", _PrefixLastKeyTick, "forgotten", _PrefixIdleForgotten, "claim", _PrefixEndKeyClaim,
	"residue", _PrefixPrivateResidue, "hook", _PrefixInputHook, "rebuild", _PrefixIndexRebuildPending, "suppressed", _PrefixWatcherSuppressed,
	"suggestion", _KLLastShownSuggestion, "decisions", _PrefixVisibleFireDecisions.Length, "queue", _HSE_FireLogQueue.Length,
	"queued", _HSE_FireLogScheduled, "queue owner", _HSE_FireLogScheduledGeneration, "queue timer", _HSE_FireLogTimer,
	"lifecycle", _PrefixDeferredGeneration, "render owner", _PrefixRenderScheduledGeneration, "render timer", _PrefixRenderTimer,
	"drawn", _PrefixLastDrawWallMs, "render asked", _PrefixRenderQueuedWallMs, "shortest", _MIN_PREFIX_LEN, "longest", _MAX_BUFFER_LEN,
	"log delay", HSE_FIRE_LOG_DEFER_MS, "render priority", PREVIEW_RENDER_TIMER_PRIORITY)

_HWX_AtBoot() {
	global _HWX_Boot
	Text := ""
	for Name, Value in _HWX_Boot
		Text .= Name . "=" . Value . " "
	AssertExact("buffer= claim=0 content=0 context=0 decisions=0 drawn=0 focus=0 forgotten=0 hook=0 lifecycle=0 log delay=90 longest=256 "
		. "queue=0 queue owner=-1 queue timer=0 queued=0 rebuild=0 render asked=0 render owner=-1 render priority=-1 render timer=0 "
		. "residue=0 shortest=2 suggestion= suppressed=0 tick= ", Text, "the driver starts with no word, no owner and no timer")
}
Test("watcher: nothing is typed, shown or waiting when the driver starts (watcher-lifecycle)", _HWX_AtBoot)

_HWX_Starts() {
	Calls := []
	Body() {
		global _PrefixInputHook, _PrefixEndKeyProbe, _PrefixSendChordProbe
		_PrefixEndKeyProbe := 0, _PrefixSendChordProbe := 0
		HotstringPrefixWatcherInit()
		AssertExact("start:PrefixWatcher hook: mouse: success:PrefixWatcher predictions:", _HWX_Take(Calls), "a first start installs everything")
		AssertTrue(_PrefixEndKeyProbe == _PrefixClaimEndKey, "Enter and Tab ask the watcher from now on")
		AssertTrue(_PrefixSendChordProbe == _PrefixClaimSendChord, "so do the shortcuts that send")
		_PrefixInputHook := {}
		HotstringPrefixWatcherInit()
		AssertExact("warn:PrefixWatcher", _HWX_Take(Calls), "a second start only says so")
	}
	_HWX_Scene([[LoggerStart, _HWX_Log(Calls, "start")], [LoggerSuccess, _HWX_Log(Calls, "success")], [LoggerWarn, _HWX_Log(Calls, "warn")],
		[_StartInputHook, _HUI_Note(Calls, "hook")], [_InstallMouseClickResetHooks, _HUI_Note(Calls, "mouse")],
		[LLM_Menu_TryStartBridge, _HUI_Note(Calls, "predictions")]], Body)
}
Test("watcher: it starts once, with its keys, its mouse and the predictions (watcher-lifecycle)", _HWX_Starts)

; A native hook that notes what it is told; Refuses makes it fail to start.
_HWX_Hook(Calls, Refuses := false) {
	Start(*) {
		Calls.Push("started")
		if Refuses
			throw Error("no hook")
	}
	Hook := { OnChar: 0, OnKeyDown: 0 }
	Hook.DefineProp("KeyOpt", { Call: (This, Keys, Options) => Calls.Push("keys:" . Keys . "|" . Options) })
	Hook.DefineProp("Start", { Call: Start })
	Hook.DefineProp("Stop", { Call: Refuses ? Start : (This) => Calls.Push("stopped") })
	return Hook
}

_HWX_NativeHook() {
	global _PrefixInputHook
	Calls := [], Hook := _HWX_Hook(Calls)
	Body() {
		global _PrefixInputHook
		_StartInputHook()
		AssertExact("incomplete: hook:V L0 I1 keys:{All}|+N started", _HWX_Take(Calls), "it sees every key and keeps none")
		AssertTrue(_PrefixInputHook == Hook)
		AssertTrue(Hook.OnChar == _OnPrefixCharGuarded && Hook.OnKeyDown == _OnPrefixKeyDownGuarded, "both callbacks are the guarded ones")
		Hook := _HWX_Hook(Calls, true)
		AssertExact("no hook", _HWX_Failure(_StartInputHook), "a hook Windows refuses is reported")
		AssertTrue(_PrefixInputHook == 0, "and is not kept")
	}
	_HWX_Scene([[InputHook, (Options) => (Calls.Push("hook:" . Options), Hook)], [_PrefixRevokeIncompleteFragments, _HUI_Note(Calls, "incomplete")]], Body)
}
Test("watcher: its keyboard hook only watches, and a refused one is not kept (watcher-lifecycle)", _HWX_NativeHook)

; The message of the error Body raises, "" when it raises none.
_HWX_Failure(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return ""
}

_HWX_Clicks() {
	Calls := [], Handlers := [], Refuses := false
	Register(Event, Handler) => (Calls.Push(Event), Handlers.Push(Handler))
	Invalidate(Args*) {
		Calls.Push("context:" . _HUI_Join(Args))
		if Refuses
			throw Error("no context")
	}
	Body() {
		_InstallMouseClickResetHooks()
		AssertExact("mouse_ldown mouse_mdown mouse_rdown", _HWX_Take(Calls), "the three buttons")
		for Handler in Handlers {
			Handler.Call("event")
			AssertExact("context:0|yes|unset|elsewhere predictions:", _HWX_Take(Calls), "a click leaves the word, as its setting says")
		}
		Refuses := true
		Handlers[1].Call()
		AssertExact("context:0|yes|unset|elsewhere error:PrefixWatcher|no context", _HWX_Take(Calls), "a failure is logged and no more")
	}
	_HWX_Scene([[HookDispatcher, "Register", Register], [_PrefixInvalidateInputContext, Invalidate], [HSE_ClickResetsWordCurrent, () => "yes"],
		[LLM_Bridge_ResetPredictions, _HUI_Note(Calls, "predictions")], [LoggerError, _HWX_Log(Calls, "error")]], Body)
}
Test("watcher: a click with any button leaves the word being typed (watcher-lifecycle)", _HWX_Clicks)





; ========================================
; ========================================
; ======= 3/ Stopping and guarding =======
; ========================================
; ========================================

_HWX_Stops() {
	Calls := []
	Body() {
		global _PrefixInputHook, _PrefixIndex, _PrefixBuffer
		for Hook in [_HWX_Hook(Calls), _HWX_Hook(Calls, true)] {
			_PrefixInputHook := Hook, _PrefixIndex := Map("ab", 1), _PrefixBuffer := "abc"
			HotstringPrefixWatcherStop()
			AssertExact("incomplete: position: predictions: timers: " . (A_Index == 1 ? "stopped" : "started") . " hide:WatcherStop dismissed:",
				_HWX_Take(Calls), "everything it owned is given up")
			AssertTrue(_PrefixInputHook == 0, "the hook is let go, even one that cannot stop")
			AssertExact(0, _PrefixIndex.Count), AssertExact("", _PrefixBuffer, "the word is forgotten")
		}
	}
	_HWX_Scene([[_PrefixRevokeIncompleteFragments, _HUI_Note(Calls, "incomplete")], [TooltipPositionWarmStop, _HUI_Note(Calls, "position")],
		[LLM_Bridge_CancelPrefixObserver, _HUI_Note(Calls, "predictions")], [_PrefixInvalidateDeferredEffects, _HUI_Note(Calls, "timers")],
		[TooltipHide, _HUI_Note(Calls, "hide")], [_NotifySuggestionDismissed, _HUI_Note(Calls, "dismissed")]], Body)
}
Test("watcher: stopping it lets go of the keyboard, the timers and the bubble (watcher-lifecycle)", _HWX_Stops)

_HWX_CurrentHook() {
	global _PrefixInputHook
	Hook := {}, Other := {}
	Answers := []
	Body() {
		global _PrefixInputHook
		for Row in [[Hook, Hook], [Hook, Other], [Hook, 0], [0, Hook], [0, 0]] {
			_PrefixInputHook := Row[2]
			Answers.Push(_PrefixHookStillCurrent(Row[1]))
		}
	}
	_HWX_Scene([], Body)
	AssertExact("1|0|0|0|0", _HUI_Join(Answers), "only the running hook's own events count")
}
Test("watcher: an event of a replaced keyboard hook is refused (watcher-lifecycle)", _HWX_CurrentHook)

_HWX_GuardedCallbacks() {
	Calls := [], Hook := {}, Refuses := false
	Work(Name) {
		Run(IH, Args*) {
			Calls.Push(Name . ":" . (IH == Hook) . "|" . _HUI_Join(Args))
			if Refuses
				throw Error("broken")
		}
		return Run
	}
	Body() {
		_OnPrefixCharGuarded(Hook, "a"), _OnPrefixKeyDownGuarded(Hook, 65, 30)
		AssertExact("char:1|a key:1|65|30", _HWX_Take(Calls))
		_OnPrefixCharGuarded({}, "a"), _OnPrefixKeyDownGuarded({}, 65, 30)
		AssertExact("", _HWX_Take(Calls), "nothing from another hook")
		Refuses := true
		_OnPrefixCharGuarded(Hook, "a"), _OnPrefixKeyDownGuarded(Hook, 65, 30)
		AssertExact("char:1|a error:PrefixWatcher|broken key:1|65|30 error:PrefixWatcher|broken", _HWX_Take(Calls), "an error stops here, or Windows would stop calling")
	}
	_HWX_Scene([[_OnPrefixCharProfiled, Work("char")], [_OnPrefixKeyDown, Work("key")], [LoggerError, _HWX_Log(Calls, "error")]], Body, Map("_PrefixInputHook", Hook))
}
Test("watcher: an error in a key's work never reaches the keyboard hook (watcher-lifecycle)", _HWX_GuardedCallbacks)

; On a busy machine the checks of a callback outlive the time AutoHotkey leaves a new
; thread alone: the next event then starts inside them.
_HWX_NextEventWaits() {
	Calls := [], Hook := {}, Next := ""
	Slow(IH) {
		if !IsObject(Next)
			return true
		SetTimer(Next, -1), Next := ""
		Started := A_TickCount
		while A_TickCount - Started < _HWX_BUSY_MS
			continue
		return true
	}
	After(First, Expected) {
		Next := () => _OnPrefixCharGuarded(Hook, "b")
		First.Call()
		Started := A_TickCount
		while Calls.Length < 2 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(5)
		AssertExact(Expected, _HWX_Take(Calls), "in the order the user typed")
	}
	Body() {
		After(() => _OnPrefixKeyDownGuarded(Hook, 0x08, 14), "key:8 char:b")
		After(() => _OnPrefixCharGuarded(Hook, "a"), "char:a char:b")
	}
	_HWX_Scene([[_PrefixHookStillCurrent, Slow], [_OnPrefixCharProfiled, (IH, Char) => Calls.Push("char:" . Char)],
		[_OnPrefixKeyDown, (IH, VK, SC) => Calls.Push("key:" . VK)]], Body)
}
Test("watcher: a key waits for the one before it on a busy machine (watcher-lifecycle)", _HWX_NextEventWaits)

_HWX_TimedChar() {
	Calls := [], Hook := {}
	Body() {
		_OnPrefixCharProfiled(Hook, "a")
		AssertExact("char:<Object>|a slow:OnChar|41", _HWX_Take(Calls), "the whole key is timed, without its character")
	}
	_HWX_Scene([[_OnPrefixChar, _HUI_Note(Calls, "char")], [HotPath_Now, () => 41], [HotPath_LogIfSlow, _HUI_Note(Calls, "slow")]], Body)
}
Test("watcher: a slow character is named by its time alone (watcher-lifecycle)", _HWX_TimedChar)
