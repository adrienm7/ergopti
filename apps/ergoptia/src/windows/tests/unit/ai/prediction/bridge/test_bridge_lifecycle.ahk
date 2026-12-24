; tests/unit/ai/prediction/bridge/test_bridge_lifecycle.ahk

; ==============================================================================
; MODULE: LLM Bridge Start, Stop and Fallback Hook
; DESCRIPTION:
; The bridge publishes itself as active only once a hook feeds it, the pointer is
; watched and the automation listener is armed, and a stop retires all of it even
; when one part fails. These cases check that order, the fallback subscriptions
; used before the prefix watcher runs, and which hook events they admit.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(State, Dispatcher) with the bridge's owners replaced and the shared
; dispatcher recording its subscriptions instead of touching a hook.
_LBL_Run(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		global HookDispatcher
		_LBF_Stub(State, "LLM_Engine_Init", "LLM_Engine_SetEnabled", "LLM_OllamaCancelWarmupRetry",
			"_LLM_PointerWatch_Start", "_LLM_PointerWatch_Stop", "_LLM_Automation_StartListener", "_LLM_Automation_Listen")
		Register := HookDispatcher.GetOwnPropDesc("Register"), Unregister := HookDispatcher.GetOwnPropDesc("Unregister")
		Hook := HookDispatcher._ih
		Log := []
		try {
			HookDispatcher.DefineProp("Register", {Call: (Self, Event, Fn, Name := "") => Log.Push(["on", Event, Fn, Name])})
			HookDispatcher.DefineProp("Unregister", {Call: (Self, Event, Fn) => Log.Push(["off", Event, Fn, ""])})
			Body.Call(State, Log)
		} finally {
			HookDispatcher.DefineProp("Register", Register), HookDispatcher.DefineProp("Unregister", Unregister)
			HookDispatcher._ih := Hook
		}
	}
}

; The dispatcher's log as "on:event,off:event".
_LBL_Events(Log) {
	Text := ""
	for Entry in Log
		Text .= (Text == "" ? "" : ",") . Entry[1] . ":" . Entry[2]
	return Text
}





; ===========================
; ===========================
; ======= 1/ Starting =======
; ===========================
; ===========================

_LBL_StartOnTheFallback() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_Active
		_LLM_Bridge_Active := false
		Options := Map("min_words", 3)
		Seen := {AtWatch: -1, AtListen: -1}
		State.Answers["_LLM_PointerWatch_Start"] := (*) => Seen.AtWatch := _LLM_Bridge_Active
		State.Answers["_LLM_Automation_StartListener"] := (*) => Seen.AtListen := _LLM_Bridge_Active
		LLM_Bridge_Start(Options)
		AssertTrue(_LBF_Args(State, "LLM_Engine_Init")[1] == Options, "the engine receives the settings")
		AssertEqual("on:keyboard_char,on:keyboard_down", _LBL_Events(Log), "the shared hook feeds the bridge")
		AssertEqual("LLM", Log[1][4]), AssertEqual("LLM", Log[2][4], "under the bridge's name")
		AssertEqual("LLM_Engine_Init,_LLM_PointerWatch_Start,_LLM_Automation_StartListener,LoggerInfo", _LBF_Order(State))
		AssertEqual(0, Seen.AtWatch, "it is not active before its watchers are"), AssertEqual(1, Seen.AtListen, "but is when requests may arrive")
		AssertEqual(1, _LLM_Bridge_Active)
		State.Calls := []
		LLM_Bridge_Start(Options)
		AssertEqual("LLM_Engine_Init", _LBF_Order(State), "a second start only passes the settings")
		AssertEqual(2, Log.Length)
	}
}
Test("LLM bridge start: without the prefix watcher it borrows the shared hook", _LBL_StartOnTheFallback)

_LBL_StartFailsWhole() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_Active
		_LLM_Bridge_Active := false
		State.Answers["_LLM_PointerWatch_Start"] := (*) => _LBF_Throw("pointer hook refused")
		AssertEqual("Error: pointer hook refused", _LBF_Raised(() => LLM_Bridge_Start(Map())))
		AssertEqual("on:keyboard_char,on:keyboard_down,off:keyboard_char,off:keyboard_down", _LBL_Events(Log), "the borrowed hook is given back")
		AssertEqual(0, _LLM_Bridge_Active), AssertEqual(0, _LBF_Count(State, "_LLM_Automation_StartListener"), "and no request may arrive")
	}
}
Test("LLM bridge start: a refused pointer watch leaves nothing subscribed", _LBL_StartFailsWhole)

_LBL_StartOnThePrefixWatcher() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_Active, _PrefixInputHook
		_LLM_Bridge_Active := false, _PrefixInputHook := {}
		LLM_Bridge_Start(Map())
		AssertEqual("", _LBL_Events(Log), "a running prefix watcher feeds the bridge itself")
		AssertEqual("LLM_Engine_Init,_LLM_PointerWatch_Start,_LLM_Automation_StartListener,LoggerInfo", _LBF_Order(State))
		AssertEqual(1, _LLM_Bridge_Active)
		AssertEqual("Bridge active — keystrokes via PrefixWatcher.", _LBF_Line(State, "LoggerInfo"))
		State.Calls := []
		_LLM_Bridge_Activate("again")
		AssertEqual("", _LBF_Order(State), "an active bridge is not armed twice")
	}
}
Test("LLM bridge start: the running prefix watcher feeds it directly", _LBL_StartOnThePrefixWatcher)

_LBL_WatcherArrivesLater() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_Active
		_LLM_Bridge_Active := false
		LLM_Bridge_Start(Map())
		State.Calls := []
		LLM_Bridge_OnPrefixWatcherReady()
		AssertEqual("on:keyboard_char,on:keyboard_down,off:keyboard_char,off:keyboard_down", _LBL_Events(Log), "the borrowed hook is given back")
		AssertTrue(Log[3][3] == Log[1][3] && Log[4][3] == Log[2][3], "the very callbacks that were subscribed")
		AssertEqual("", _LBF_Order(State), "and nothing is armed twice")
		_LLM_Bridge_Active := false, Log.Length := 0
		LLM_Bridge_OnPrefixWatcherReady()
		AssertEqual("_LLM_PointerWatch_Start,_LLM_Automation_StartListener,LoggerInfo", _LBF_Order(State), "a bridge not started yet starts")
		AssertEqual("Bridge active — keystrokes via PrefixWatcher.", _LBF_Line(State, "LoggerInfo"))
		AssertEqual("off:keyboard_char,off:keyboard_down", _LBL_Events(Log)), AssertEqual(1, _LLM_Bridge_Active)
	}
}
Test("LLM bridge start: the prefix watcher takes over from the shared hook", _LBL_WatcherArrivesLater)





; ====================================
; ====================================
; ======= 2/ The borrowed hook =======
; ====================================
; ====================================

_LBL_FallbackPort() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		Trace := [], Fail := {At: 0}
		Port := Map(
			"register", (Event, Fn) => (Trace.Push(["on", Event, Fn]), Trace.Length == Fail.At ? _LBF_Throw("refused") : 0),
			"unregister", (Event, Fn) => (Trace.Push(["off", Event, Fn]), _LBF_Throw("already gone")))
		AssertEqual(1, _LLM_Bridge_RegisterDispatcherFallback(Port))
		AssertEqual("on:keyboard_char,on:keyboard_down", _LBL_Events(Trace)), AssertEqual(0, Log.Length, "a given port replaces the shared hook")
		First := Trace[1][3], Second := Trace[2][3]
		Trace.Length := 0, Fail.At := 2
		AssertEqual("Error: refused", _LBF_Raised(() => _LLM_Bridge_RegisterDispatcherFallback(Port)))
		AssertEqual("on:keyboard_char,on:keyboard_down,off:keyboard_char", _LBL_Events(Trace), "only what was subscribed is given back")
		AssertTrue(Trace[1][3] == First && Trace[2][3] == Second && Trace[3][3] == First, "with the same callbacks on every attempt")
		Trace.Length := 0, Fail.At := 1
		AssertEqual("Error: refused", _LBF_Raised(() => _LLM_Bridge_RegisterDispatcherFallback(Port)))
		AssertEqual("on:keyboard_char", _LBL_Events(Trace))
		Previous := Critical("Off")
		try {
			_LBF_Raised(() => _LLM_Bridge_RegisterDispatcherFallback(Port))
			AssertEqual(0, A_IsCritical, "a refusal gives the thread back")
		} finally Critical(Previous)
		for Name in ["register", "unregister"] {
			Broken := Port.Clone()
			Broken.Delete(Name), Trace.Length := 0
			AssertEqual("TypeError: LLM dispatcher fallback port is missing callable '" . Name . "'.",
				_LBF_Raised(() => _LLM_Bridge_RegisterDispatcherFallback(Broken)))
			AssertEqual(0, Trace.Length, "an incomplete port subscribes nothing")
		}
	}
}
Test("LLM bridge fallback: both events are subscribed, or neither", _LBL_FallbackPort)

_LBL_FallbackCallbacks() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_DispatcherCharFn, _LLM_Bridge_DispatcherKeyFn
		_LLM_Bridge_UnregisterDispatcherFallback()
		AssertEqual(0, Log.Length, "nothing borrowed, nothing to give back")
		_LLM_Bridge_RegisterDispatcherFallback()
		_LBF_Stub(State, "_LLM_Bridge_OnDispatcherChar", "_LLM_Bridge_OnDispatcherKey")
		Log[1][3].Call("hook", "a"), Log[2][3].Call("hook", 65, 30)
		AssertEqual("a", _LBF_Args(State, "_LLM_Bridge_OnDispatcherChar")[2], "characters reach the character handler")
		AssertEqual(65, _LBF_Args(State, "_LLM_Bridge_OnDispatcherKey")[2], "keys the key handler")
		AssertTrue(Log[1][3] == _LLM_Bridge_DispatcherCharFn && Log[2][3] == _LLM_Bridge_DispatcherKeyFn)
	}
}
Test("LLM bridge fallback: each event reaches its own handler", _LBL_FallbackCallbacks)

_LBL_FallbackCharacterAdmission() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _PrefixInputHook, HookDispatcher
		_LBF_Stub(State, "_PrefixPrepareScalarContext", "LLM_Bridge_OnChar", "HotPath_Now", "HotPath_LogIfSlow")
		State.Answers["_PrefixPrepareScalarContext"] := 0, State.Answers["HotPath_Now"] := 1234
		Hook := {}, HookDispatcher._ih := Hook
		_LBF_AssertInterruptible(() => _LLM_Bridge_OnDispatcherChar(Hook, "a"), "the hook's thread is given back")
		AssertEqual("a", _LBF_Args(State, "LLM_Bridge_OnChar")[1], "the shared hook's character is fed")
		AssertEqual("a", _LBF_Args(State, "_PrefixPrepareScalarContext")[1])
		Timing := _LBF_Args(State, "HotPath_LogIfSlow")
		AssertEqual("LLM.OnChar", Timing[1]), AssertEqual(1234, Timing[2]), AssertEqual("", Timing[3], "the timing names no character")
		State.Answers["_PrefixPrepareScalarContext"] := 1
		_LLM_Bridge_OnDispatcherChar(Hook, "b")
		AssertEqual(2, _LBF_Count(State, "LLM_Bridge_OnChar"))
		State.Answers["_PrefixPrepareScalarContext"] := -1
		_LLM_Bridge_OnDispatcherChar(Hook, "c")
		AssertEqual(2, _LBF_Count(State, "LLM_Bridge_OnChar"), "a context that cannot be read feeds nothing")
		State.Answers["_PrefixPrepareScalarContext"] := 0
		_LBL_Refused(State, "LLM_Bridge_OnChar", Hook, (Ih) => _LLM_Bridge_OnDispatcherChar(Ih, "d"))
	}
}
Test("LLM bridge fallback: only the live shared hook's characters are fed", _LBL_FallbackCharacterAdmission)

; Checks every hook event the fallback must ignore.
_LBL_Refused(State, Name, Hook, Send) {
	global _PrefixInputHook, HookDispatcher
	Before := _LBF_Count(State, Name)
	Check(Label, Ih) {
		Send.Call(Ih)
		AssertEqual(Before, _LBF_Count(State, Name), Label)
	}
	Check("a retired hook", {}), Check("no hook object", 0)
	HookDispatcher._ih := false
	Check("a dispatcher without a hook", Hook)
	HookDispatcher._ih := Hook, _PrefixInputHook := {}
	Check("the prefix watcher feeds already", Hook)
	_PrefixInputHook := 0, Suspend(true)
	Check("a paused driver", Hook)
	Suspend(false)
	Send.Call(Hook)
	AssertEqual(Before + 1, _LBF_Count(State, Name), "the live hook again")
}

_LBL_FallbackKeyAdmission() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global HookDispatcher
		_LBF_Stub(State, "_PrefixShortcutModifierHeld", "_PrefixRevokeIncompleteFragments", "LLM_Bridge_OnKeyActivity",
			"LLM_Bridge_FeedKeyDownIfActive")
		State.Answers["_PrefixShortcutModifierHeld"] := false
		Hook := {}, HookDispatcher._ih := Hook
		_LLM_Bridge_OnDispatcherKey(Hook, 0x41, 0x1E)
		AssertEqual("_PrefixShortcutModifierHeld,LLM_Bridge_OnKeyActivity,LLM_Bridge_FeedKeyDownIfActive", _LBF_Order(State),
			"a key first ends the pending prediction, then edits the context")
		AssertEqual(0x41, _LBF_Args(State, "LLM_Bridge_OnKeyActivity")[1])
		Fed := _LBF_Args(State, "LLM_Bridge_FeedKeyDownIfActive")
		AssertEqual(0x41, Fed[1]), AssertEqual(1, Fed.Length, "the shared hook cannot prove a physical Tab")
		for Row in [[0x25, false, 1, "an arrow"], [0x0D, false, 1, "Enter"], [0x20, false, 0, "Space"], [0x41, false, 0, "a letter"],
			[0x41, true, 1, "a shortcut"], [0x20, true, 1, "a shortcut on Space"], [0x11, true, 0, "the modifier itself"]] {
			State.Calls := [], State.Answers["_PrefixShortcutModifierHeld"] := Row[2]
			_LLM_Bridge_OnDispatcherKey(Hook, Row[1], 0)
			AssertEqual(Row[3], _LBF_Count(State, "_PrefixRevokeIncompleteFragments"), Row[4] . ": is a half character abandoned")
		}
		State.Answers["_PrefixShortcutModifierHeld"] := false
		_LBL_Refused(State, "LLM_Bridge_FeedKeyDownIfActive", Hook, (Ih) => _LLM_Bridge_OnDispatcherKey(Ih, 0x41, 0))
		_LBL_Refused(State, "LLM_Bridge_OnKeyActivity", Hook, (Ih) => _LLM_Bridge_OnDispatcherKey(Ih, 0x41, 0))
	}
}
Test("LLM bridge fallback: only the live shared hook's keys are fed", _LBL_FallbackKeyAdmission)





; ===========================
; ===========================
; ======= 3/ Stopping =======
; ===========================
; ===========================

_LBL_StopRetiresEverything() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentFeeding
		global _LLM_Bridge_PrefixObserver, _Stub_LlmTooltipCalls
		_LLM_Bridge_RegisterDispatcherFallback(), Log.Length := 0
		_LLM_Bridge_Buffer := "text", _LLM_Bridge_AgentBuffer := "text", _LLM_Bridge_AgentFeeding := true
		_LLM_Bridge_PrefixObserver := {Timer: 0}
		Seen := {Active: -1}
		State.Answers["_LLM_PointerWatch_Stop"] := (*) => Seen.Active := _LLM_Bridge_Active
		LLM_Bridge_Stop()
		AssertEqual(0, Seen.Active, "it is stopped before its watchers are"), AssertEqual(0, _LLM_Bridge_Active)
		AssertEqual("off:keyboard_char,off:keyboard_down", _LBL_Events(Log))
		AssertEqual("", _LLM_Bridge_Buffer), AssertEqual("", _LLM_Bridge_AgentBuffer), AssertEqual(0, _LLM_Bridge_AgentFeeding)
		AssertEqual(0, _LLM_Bridge_PrefixObserver)
		AssertEqual("_LLM_PointerWatch_Stop,LLM_Engine_StopGeneration,LLM_Engine_SetEnabled,LLM_OllamaCancelWarmupRetry,_LLM_Automation_Listen",
			_LBF_Order(State, "_LLM_PointerWatch_Stop", "LLM_Engine_StopGeneration", "LLM_Engine_SetEnabled", "LLM_OllamaCancelWarmupRetry", "_LLM_Automation_Listen"),
			"requests end before the engine does, the listener last")
		AssertEqual(0, _LBF_Args(State, "LLM_Engine_SetEnabled")[1]), AssertEqual(0, _LBF_Args(State, "_LLM_Automation_Listen")[1])
		AssertEqual(1, _Stub_LlmTooltipCalls.Length, "a shown prediction is hidden"), AssertTrue(_Stub_LlmTooltipCalls[1].HasOwnProp("hide"))
		AssertEqual("Bridge stopped feeding the AI agent's typing observer (the prediction bridge stopped).", _LBF_Line(State, "LoggerInfo"))
	}
}
Test("LLM bridge stop: every owner is retired, the listener last", _LBL_StopRetiresEverything)

_LBL_StopWhileInactive() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_PrefixObserver, _LLM_Bridge_AgentBuffer
		global _LLM_Bridge_AgentFeeding, _Stub_LlmTooltipCalls
		_LLM_Bridge_Active := false, _LLM_Bridge_Buffer := "text", _LLM_Bridge_PrefixObserver := {Timer: 0}
		_LLM_Bridge_AgentBuffer := "agent", _LLM_Bridge_AgentFeeding := true
		LLM_Bridge_Stop()
		AssertEqual("_LLM_PointerWatch_Stop,_LLM_Automation_Listen", _LBF_Order(State), "only what a failed start may have left")
		AssertEqual(0, _LLM_Bridge_PrefixObserver), AssertEqual("text", _LLM_Bridge_Buffer)
		AssertEqual("agent", _LLM_Bridge_AgentBuffer, "the agent's own feed goes on"), AssertEqual(1, _LLM_Bridge_AgentFeeding)
		AssertEqual(0, _Stub_LlmTooltipCalls.Length)
	}
}
Test("LLM bridge stop: an inactive bridge keeps the agent's feed", _LBL_StopWhileInactive)

_LBL_StopFailures() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global _LLM_Bridge_Active
		Stop() {
			_LLM_Bridge_Active := true, State.Calls := []
			return _LBF_Raised(LLM_Bridge_Stop)
		}
		State.Answers["LLM_Engine_StopGeneration"] := (*) => _LBF_Throw("stream down")
		State.Answers["LLM_OllamaCancelWarmupRetry"] := (*) => _LBF_Throw("warmup down")
		AssertEqual("", Stop(), "a request that cannot be cancelled does not stop the stop")
		AssertEqual(1, _LBF_Count(State, "LLM_Engine_SetEnabled"))
		State.Answers["_LLM_Automation_Listen"] := (*) => _LBF_Throw("listener down")
		AssertEqual("Error: listener down", Stop(), "a listener that stays is an error"), AssertEqual(0, _LLM_Bridge_Active)
		AssertEqual(0, _LBF_Count(State, "LoggerError"))
		State.Answers["_LLM_PointerWatch_Stop"] := (*) => _LBF_Throw("pointer down")
		AssertEqual("Error: pointer down", Stop(), "the first failure is the one raised")
		AssertEqual("Automation listener retirement also failed: listener down.", _LBF_Line(State, "LoggerError"), "the second is logged")
		AssertEqual(1, _LBF_Count(State, "_LLM_Automation_Listen"), "after the listener was tried")
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_SetEnabled")), AssertEqual(0, _LLM_Bridge_Active)
	}
}
Test("LLM bridge stop: a failure is raised after the listener was retired", _LBL_StopFailures)
