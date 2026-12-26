; tests/unit/ai/ui_mutation/test_agentinit_init_runtime.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: AI hotkeys and runtime
; DESCRIPTION:
; The first-restore, deferred and switch-on hotkey activations and the runtime
; activation of ai/ui/menu/init.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The flags as init.ahk declares them, read before any test can change them.
global _AIH_BootFlags := [_LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_RuntimeActivated,
	_LLM_Menu_HotkeysAwaitEnable]

_AIH_BootFlagsStartClear() {
	for Flag in _AIH_BootFlags
		AssertEqual(0, Flag, "nothing is deferred, activated or awaited before the boot")
}
Test("agentinit: the activation latches start clear", _AIH_BootFlagsStartClear)

; Runs Body with the hotkey owners' flags and menu state saved and restored.
_AIH_Run(Enabled, Body) {
	global _LLM_Menu, _LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_HotkeysAwaitEnable
	global _LLM_Menu_NavLastRefusal
	SavedMenu := _LLM_Menu, SavedDeferred := _LLM_Menu_FirstRestoreHotkeysDeferred
	SavedAwait := _LLM_Menu_HotkeysAwaitEnable, SavedRefusal := _LLM_Menu_NavLastRefusal
	try {
		_LLM_Menu := Map("enabled", Enabled)
		_LLM_Menu_FirstRestoreHotkeysDeferred := false
		_LLM_Menu_HotkeysAwaitEnable := false
		_LLM_Menu_NavLastRefusal := 0
		_AIA_CaptureLog(Body)
	} finally {
		_LLM_Menu := SavedMenu, _LLM_Menu_FirstRestoreHotkeysDeferred := SavedDeferred
		_LLM_Menu_HotkeysAwaitEnable := SavedAwait, _LLM_Menu_NavLastRefusal := SavedRefusal
	}
}

_AIH_Ready() {
	global _LLM_PROFILE_HOTKEY_STATUS_READY
	return _LLM_PROFILE_HOTKEY_STATUS_READY
}

_AIH_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	return ""
}





; ========================================
; ========================================
; ======= 2/ First-restore hotkeys =======
; ========================================
; ========================================

_AIH_FirstRestorePorts() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_PROFILE_HOTKEY_STATUS_DEGRADED
		Calls := {Profile: 0, Nav: 0}
		Profile := (Answer) => (Calls.Profile += 1, Answer)
		Nav := (Answer) => (Calls.Nav += 1, Answer)
		AssertEqual(1, _LLM_Menu_ActivateFirstRestoreHotkeys(false, Profile.Bind(1), Nav.Bind(1)) ? 1 : 0)
		AssertEqual(0, Calls.Profile + Calls.Nav, "only the first restore binds")
		AssertEqual(1, _LLM_Menu_ActivateFirstRestoreHotkeys(true, Profile.Bind(_AIH_Ready()), Nav.Bind(1)) ? 1 : 0)
		AssertEqual(1, _LLM_Menu_ActivateFirstRestoreHotkeys(true,
			Profile.Bind(_LLM_PROFILE_HOTKEY_STATUS_DEGRADED), Nav.Bind(1)) ? 1 : 0)
		AssertEqual(2, Calls.Nav)
		for Bad in [0, 2, "1"]
			AssertEqual(0, _LLM_Menu_ActivateFirstRestoreHotkeys(true, Profile.Bind(Bad), Nav.Bind(1)) ? 1 : 0,
				"profile status " . Bad)
		AssertEqual(2, Calls.Nav, "a refused profile surface stops before navigation")
		for Bad in [0, 2, "1"]
			AssertEqual(0, _LLM_Menu_ActivateFirstRestoreHotkeys(true, Profile.Bind(_AIH_Ready()), Nav.Bind(Bad)) ? 1 : 0,
				"navigation receipt " . Bad)
	}
}
Test("agentinit: the first restore binds profile then navigation hotkeys on strict receipts", _AIH_FirstRestorePorts)

_AIH_FirstRestoreDefaultPorts() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		Order := []
		Profile := _APDL_SetPort(LLM_Menu_BindProfileHotkeys, (This, Args*) => (Order.Push("profile"), _AIH_Ready()))
		Nav := _APDL_SetPort(LLM_Menu_BindNavHotkeys, (This, Args*) => (Order.Push("nav"), 1))
		try AssertEqual(1, _LLM_Menu_ActivateFirstRestoreHotkeys(true) ? 1 : 0)
		finally {
			_APDL_RestorePort(Nav)
			_APDL_RestorePort(Profile)
		}
		AssertEqual(2, Order.Length)
		AssertEqual("profile", Order[1])
		AssertEqual("nav", Order[2])
	}
}
Test("agentinit: the first restore uses the production binders by default", _AIH_FirstRestoreDefaultPorts)

_AIH_RequirePause() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_NavLastRefusal
		Calls := {N: 0}
		Port := () => (Calls.N += 1, 1)
		Previous := A_IsSuspended
		try {
			Suspend(true)
			AssertEqual(1, _LLM_Menu_RequireFirstRestoreHotkeys(true, Port, Port) ? 1 : 0)
		} finally Suspend(Previous)
		AssertEqual(0, Calls.N, "A_IsSuspended defers by default")
		AssertEqual(1, _LLM_Menu_FirstRestoreHotkeysDeferred ? 1 : 0)
		AssertEqual(1, _AIA_CountLines(Log, "AI hotkeys deferred to the resume: the driver is paused."))
		_LLM_Menu_FirstRestoreHotkeysDeferred := false
		_LLM_Menu_NavLastRefusal := Map("kind", "external", "detail", "old")
		AssertEqual(1, _LLM_Menu_RequireFirstRestoreHotkeys(false, Port, Port, false) ? 1 : 0)
		AssertEqual(0, _LLM_Menu_NavLastRefusal, "a previous refusal is forgotten")
		AssertEqual(0, Calls.N)
		AssertEqual(0, _LLM_Menu_FirstRestoreHotkeysDeferred ? 1 : 0)
	}
}
Test("agentinit: a paused first build defers and a later one binds nothing", _AIH_RequirePause)

_AIH_RequireDefaultNav() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		Seen := []
		Nav := _APDL_SetPort(LLM_Menu_BindNavHotkeys, (This, Args*) => (Seen.Push(Args), 1))
		try AssertEqual(1, _LLM_Menu_RequireFirstRestoreHotkeys(true, _AIH_Ready, 0, false) ? 1 : 0)
		finally _APDL_RestorePort(Nav)
		AssertEqual(1, Seen.Length)
		AssertEqual(4, Seen[1].Length, "state and native ports default, only the log port is silenced")
		AssertEqual(0, Seen[1][1])
		AssertEqual(0, Seen[1][2])
		AssertEqual(0, Seen[1][3])
		AssertTrue(HasMethod(Seen[1][4], "Call"))
	}
}
Test("agentinit: the default navigation binder collects its refusal without logging it", _AIH_RequireDefaultNav)

_AIH_RequireFailures() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_Menu_ProfileHotkeyOwner, _LLM_Menu_ProfileHotkeyFailureCount
		SavedOwner := _LLM_Menu_ProfileHotkeyOwner, SavedCount := _LLM_Menu_ProfileHotkeyFailureCount
		try {
			_LLM_Menu_ProfileHotkeyOwner := 0
			_LLM_Menu_ProfileHotkeyFailureCount := 1
			Thrown := 0
			try _LLM_Menu_RequireFirstRestoreHotkeys(true, () => 0, () => 1, false)
			catch as Err
				Thrown := Err
			AssertTrue(Thrown is TrayRootRetryPendingError)
			AssertEqual("initial LLM profile hotkeys are pending a bounded retry", Thrown.Message)
			_LLM_Menu_ProfileHotkeyFailureCount := 0
			AssertEqual("initial LLM hotkey surface is incomplete: the activation reported no cause",
				_AIH_Message(() => _LLM_Menu_RequireFirstRestoreHotkeys(true, _AIH_Ready, () => 0, false)))
			AssertEqual(1, _AIA_CountLines(Log,
				"Initial AI hotkey activation built an invalid plan: the activation reported no cause"))
		} finally {
			_LLM_Menu_ProfileHotkeyOwner := SavedOwner
			_LLM_Menu_ProfileHotkeyFailureCount := SavedCount
		}
	}
}
Test("agentinit: a pending profile retry and an unexplained refusal stay distinct", _AIH_RequireFailures)

_AIH_Degrade() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_Menu_HotkeysAwaitEnable
		Notices := []
		AssertEqual(1, _LLM_Menu_DegradeFirstRestoreHotkeys("why-x",
			(Title, Body) => Notices.Push([Title, Body])) ? 1 : 0)
		AssertEqual(1, Notices.Length)
		AssertEqual(t("llm.deps.tray_title"), Notices[1][1])
		AssertEqual(t("llm.hotkeys_unavailable"), Notices[1][2])
		AssertEqual(1, _LLM_Menu_HotkeysAwaitEnable ? 1 : 0)
		AssertEqual(1, _AIA_CountLines(Log,
			"AI hotkeys are unavailable because the system refused them: why-x The AI keeps running without them"))
		Sent := []
		Scope := _APDL_SetPort(NotifierSend, (This, Message, Opts, More*) => Sent.Push([Message, Opts]))
		try _LLM_Menu_DegradeFirstRestoreHotkeys("why-y")
		finally _APDL_RestorePort(Scope)
		AssertEqual(1, Sent.Length)
		AssertEqual(t("llm.hotkeys_unavailable"), Sent[1][1])
		AssertEqual(t("llm.deps.tray_title"), Sent[1][2]["title"])
		AssertEqual("warning", Sent[1][2]["level"])
		AssertEqual(1, Sent[1][2]["sound"] ? 1 : 0)
		AssertEqual(1, _LLM_Menu_DegradeFirstRestoreHotkeys("why-z", (*) => _MSC_Throw()) ? 1 : 0,
			"a failing notification does not abort the boot")
		AssertEqual(1, _AIA_CountLines(Log, "The AI hotkeys notification could not be shown: "))
	}
}
Test("agentinit: a system refusal is logged, notified once and left to the switch-on", _AIH_Degrade)





; ======================================
; ======================================
; ======= 3/ Deferred activation =======
; ======================================
; ======================================

_AIH_DeferredGiveUp() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_HotkeysAwaitEnable
		Scheduled := []
		Schedule := (Callback, Delay) => Scheduled.Push([Callback, Delay])
		_LLM_Menu_FirstRestoreHotkeysDeferred := true
		AssertEqual(0, LLM_Menu_ActivateDeferredHotkeys(() => "1", 2, Schedule, false) ? 1 : 0,
			"a string receipt is a refusal")
		AssertEqual(1, Scheduled.Length, "the second attempt still retries")
		AssertEqual(500, Scheduled[1][2])
		AssertEqual(1, _LLM_Menu_FirstRestoreHotkeysDeferred ? 1 : 0)
		AssertEqual(0, _LLM_Menu_HotkeysAwaitEnable ? 1 : 0)
		Scheduled[1][1].Call()
		AssertEqual(1, Scheduled.Length, "the third attempt is the last")
		AssertEqual(0, _LLM_Menu_FirstRestoreHotkeysDeferred ? 1 : 0)
		AssertEqual(1, _LLM_Menu_HotkeysAwaitEnable ? 1 : 0)
		AssertEqual(1, _AIA_CountLines(Log,
			"AI hotkeys deferred by the pause could not be activated after 3 attempts."))
	}
}
Test("agentinit: a refused deferred activation gives up at the third attempt", _AIH_DeferredGiveUp)

_AIH_DeferredSwitchedOff() {
	_AIH_Run(false, _Body)
	_Body(Log) {
		global _LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_HotkeysAwaitEnable
		Calls := {N: 0}
		_LLM_Menu_FirstRestoreHotkeysDeferred := true
		AssertEqual(0, LLM_Menu_ActivateDeferredHotkeys(() => (Calls.N += 1, 1), 1, 0, false) ? 1 : 0)
		AssertEqual(0, Calls.N, "a switched-off AI binds nothing")
		AssertEqual(0, _LLM_Menu_FirstRestoreHotkeysDeferred ? 1 : 0, "the deferred activation is released")
		AssertEqual(1, _LLM_Menu_HotkeysAwaitEnable ? 1 : 0, "the next switch-on owns it")
	}
}
Test("agentinit: a switch-off hands the deferred activation to the next switch-on", _AIH_DeferredSwitchedOff)

_AIH_DeferredDefaults() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_Menu_FirstRestoreHotkeysDeferred
		Previous := A_IsSuspended
		Calls := {N: 0}
		_LLM_Menu_FirstRestoreHotkeysDeferred := true
		try {
			Suspend(true)
			AssertEqual(0, LLM_Menu_ActivateDeferredHotkeys(() => (Calls.N += 1, 1)) ? 1 : 0)
		} finally Suspend(Previous)
		AssertEqual(0, Calls.N, "a paused driver binds nothing")
		Timers := []
		Profile := _APDL_SetPort(LLM_Menu_BindProfileHotkeys, (This, Args*) => (Calls.N += 1, 0))
		Timer := _APDL_SetPort(SetTimer, (This, Callback, Delay) => Timers.Push([Callback, Delay]))
		try AssertEqual(0, LLM_Menu_ActivateDeferredHotkeys(, , , false) ? 1 : 0)
		finally {
			_APDL_RestorePort(Timer)
			_APDL_RestorePort(Profile)
		}
		AssertEqual(1, Calls.N, "the production activation binds by default")
		AssertEqual(1, Timers.Length)
		AssertEqual(-500, Timers[1][2], "the retry is a one-shot timer")
		AssertTrue(HasMethod(Timers[1][1], "Call"))
		Profile := _APDL_SetPort(LLM_Menu_BindProfileHotkeys, (This, Args*) => 0)
		Timer := _APDL_SetPort(SetTimer, (This, Callback, Delay) => Timers.Push([Callback, Delay]))
		try Timers[1][1].Call()
		finally {
			_APDL_RestorePort(Timer)
			_APDL_RestorePort(Profile)
		}
		AssertEqual(2, Timers.Length, "a default call starts at the first of three attempts")
		_LLM_Menu_FirstRestoreHotkeysDeferred := true
		AssertEqual(1, LLM_Menu_ActivateDeferredHotkeys(() => 1, 1, 0, false) ? 1 : 0)
		AssertEqual(1, _AIA_CountLines(Log, "AI hotkeys deferred by the pause are active."))
	}
}
Test("agentinit: the deferred activation reads the pause and arms its own retry", _AIH_DeferredDefaults)

_AIH_ScheduleOnEnable() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_Menu_HotkeysAwaitEnable, _LLM_Menu_FirstRestoreHotkeysDeferred
		Timers := []
		AssertEqual(0, LLM_Menu_ScheduleHotkeysAwaitingEnable() ? 1 : 0, "nothing awaits")
		_LLM_Menu_HotkeysAwaitEnable := true
		Timer := _APDL_SetPort(SetTimer, (This, Callback, Delay) => Timers.Push([Callback, Delay]))
		try AssertEqual(1, LLM_Menu_ScheduleHotkeysAwaitingEnable() ? 1 : 0)
		finally _APDL_RestorePort(Timer)
		AssertEqual(1, Timers.Length)
		AssertEqual(-1, Timers[1][2])
		AssertEqual(0, _LLM_Menu_HotkeysAwaitEnable ? 1 : 0)
		AssertEqual(1, _LLM_Menu_FirstRestoreHotkeysDeferred ? 1 : 0)
		AssertEqual(1, _AIA_CountLines(Log,
			"AI switched on: activating the AI hotkeys left inactive at startup."))
	}
}
Test("agentinit: the switch-on arms one immediate hotkey activation", _AIH_ScheduleOnEnable)





; =====================================
; =====================================
; ======= 4/ Runtime activation =======
; =====================================
; =====================================

; Replaces every runtime effect of the activation by a recorder, then restores.
_AIH_Runtime(Enabled, Body) {
	global _LLM_Menu_Loaded, _LLM_Menu_RuntimeActivated, LLM_HEALTH_PROBE_INTERVAL_MS
	global _MenuStartupCommands, _DriverReady
	SavedLoaded := _LLM_Menu_Loaded, SavedRuntime := _LLM_Menu_RuntimeActivated
	HadInterval := IsSet(LLM_HEALTH_PROBE_INTERVAL_MS), HadCommands := IsSet(_MenuStartupCommands)
	HadReady := IsSet(_DriverReady)
	SavedInterval := HadInterval ? LLM_HEALTH_PROBE_INTERVAL_MS : 0
	SavedCommands := HadCommands ? _MenuStartupCommands : 0
	SavedReady := HadReady ? _DriverReady : 0
	Fx := {Events: [], Timers: [], Ready: 0}
	Commands := MenuStartupCommands(() => true, (*) => 0)
	Commands.DefineProp("NotifyReady", {Call: (This) => Fx.Ready += 1})
	Scopes := []
	try {
		LLM_HEALTH_PROBE_INTERVAL_MS := 10000
		_LLM_Menu_Loaded := true
		_LLM_Menu_RuntimeActivated := false
		_MenuStartupCommands := Commands
		_DriverReady := true
		Scopes.Push(_APDL_SetPort(KeyboardShortcutsFollowAiSwitch, (This, Args*) => Fx.Events.Push("shortcuts")))
		Scopes.Push(_APDL_SetPort(LLM_Menu_LocalServersInit, (This, Args*) => Fx.Events.Push("servers")))
		Scopes.Push(_APDL_SetPort(_LLM_Menu_FireHealthProbe,
			(This, Args*) => Fx.Events.Push("health:" . (Args.Length ? Args[1] : "tick"))))
		Scopes.Push(_APDL_SetPort(_LLM_Menu_FireInstalledTagsProbe, (This, Args*) => Fx.Events.Push("tags")))
		Scopes.Push(_APDL_SetPort(SetTimer, (This, Callback, Period) => Fx.Timers.Push([Callback, Period])))
		_AIH_Run(Enabled, Body.Bind(Fx))
	} finally {
		for Scope in Scopes
			_APDL_RestorePort(Scope)
		_LLM_Menu_Loaded := SavedLoaded
		_LLM_Menu_RuntimeActivated := SavedRuntime
		LLM_HEALTH_PROBE_INTERVAL_MS := HadInterval ? SavedInterval : unset
		_MenuStartupCommands := HadCommands ? SavedCommands : unset
		_DriverReady := HadReady ? SavedReady : unset
	}
}

_AIH_Joined(Events) {
	Text := ""
	for Event in Events
		Text .= Event . ";"
	return Text
}

_AIH_RuntimeRefusals() {
	_AIH_Runtime(true, _Body)
	_Body(Fx, Log) {
		global _LLM_Menu_Loaded, _LLM_Menu_RuntimeActivated
		_LLM_Menu_Loaded := false
		AssertEqual("AI runtime activation requires restored menu state",
			_AIH_Message(() => LLM_Menu_ActivateRuntime()))
		_LLM_Menu_Loaded := true
		_LLM_Menu_RuntimeActivated := true
		AssertEqual(0, LLM_Menu_ActivateRuntime() ? 1 : 0)
		AssertEqual(0, Fx.Events.Length)
		AssertEqual(0, Fx.Timers.Length)
	}
}
Test("agentinit: the runtime activates only a restored, not yet activated menu", _AIH_RuntimeRefusals)

_AIH_RuntimeDefaults() {
	_AIH_Runtime(true, _Body)
	_Body(Fx, Log) {
		global _LLM_Menu_RuntimeActivated
		Require := _APDL_SetPort(_LLM_Menu_RequireFirstRestoreHotkeys,
			(This, First, More*) => Fx.Events.Push("hotkeys:" . First))
		Backend := _APDL_SetPort(LLM_Menu_ScheduleBackendLifecycle,
			(This, Visible, More*) => Fx.Events.Push("backend:" . Visible))
		try AssertEqual(1, LLM_Menu_ActivateRuntime() ? 1 : 0)
		finally {
			_APDL_RestorePort(Backend)
			_APDL_RestorePort(Require)
		}
		AssertEqual("shortcuts;hotkeys:1;backend:0;servers;health:1;tags;", _AIH_Joined(Fx.Events))
		AssertEqual(1, Fx.Timers.Length)
		AssertTrue(Fx.Timers[1][1] == _LLM_Menu_FireHealthProbe)
		AssertEqual(10000, Fx.Timers[1][2])
		AssertEqual(1, _LLM_Menu_RuntimeActivated ? 1 : 0)
		AssertEqual(0, Fx.Ready, "a first attempt leaves startup commands to the boot")
		AssertEqual(1, _AIA_CountLines(Log, "Restored AI menu state activated after input registration."))
	}
}
Test("agentinit: an enabled activation binds, schedules and probes in order", _AIH_RuntimeDefaults)

_AIH_RuntimeDisabled() {
	_AIH_Runtime(false, _Body)
	_Body(Fx, Log) {
		global _LLM_Menu_HotkeysAwaitEnable
		AssertEqual(1, LLM_Menu_ActivateRuntime() ? 1 : 0)
		AssertEqual("shortcuts;servers;", _AIH_Joined(Fx.Events), "no probe while the AI is off")
		AssertEqual(0, Fx.Timers.Length)
		AssertEqual(1, _LLM_Menu_HotkeysAwaitEnable ? 1 : 0)
		AssertEqual(1, _AIA_CountLines(Log,
			"Restored AI menu state activated with the AI off: its hotkeys and probes wait for the switch-on."))
		AssertEqual(0, _AIA_CountLines(Log, "activated after input registration."))
	}
}
Test("agentinit: a disabled activation starts nothing but the local server owner", _AIH_RuntimeDisabled)

_AIH_RuntimeInjectedTimerSkipsProbes() {
	_AIH_Runtime(true, _Body)
	_Body(Fx, Log) {
		Armed := []
		LLM_Menu_ActivateRuntime((*) => 1, (*) => 0, (Fn, Period) => Armed.Push(Period))
		AssertEqual(1, Armed.Length)
		AssertEqual("shortcuts;servers;", _AIH_Joined(Fx.Events), "an injected timer owns the probes")
	}
}
Test("agentinit: an injected health timer suppresses the immediate probes", _AIH_RuntimeInjectedTimerSkipsProbes)

_AIH_RetryThrow(Calls, *) {
	Calls.N += 1
	throw TrayRootRetryPendingError("pending-x")
}

_AIH_RuntimeRetry() {
	_AIH_Runtime(true, _Body)
	_Body(Fx, Log) {
		global _LLM_Menu_RuntimeActivated
		Calls := {N: 0}
		Activate := _AIH_RetryThrow.Bind(Calls)
		Backend := (Visible) => Fx.Events.Push("backend")
		Health := (Fn, Period) => Fx.Events.Push("timer")
		AssertEqual(0, LLM_Menu_ActivateRuntime(Activate, Backend, Health, 2) ? 1 : 0)
		AssertEqual(0, _LLM_Menu_RuntimeActivated ? 1 : 0)
		AssertEqual("shortcuts;", _AIH_Joined(Fx.Events), "nothing else starts before the retry")
		AssertEqual(1, Fx.Timers.Length)
		AssertEqual(-500, Fx.Timers[1][2])
		AssertEqual(1, _AIA_CountLines(Log, "AI runtime activation retained for bounded retry 3: pending-x."))
		AssertEqual("AI runtime activation exhausted its bounded retries: pending-x",
			_AIH_Message(Fx.Timers[1][1]))
		AssertEqual(2, Calls.N, "the retry reuses the same ports")
		AssertEqual(1, Fx.Timers.Length)
	}
}
Test("agentinit: a pending profile surface is retried up to the third attempt", _AIH_RuntimeRetry)

_AIH_RuntimeLateReady(Attempt, Ready, Expected) {
	_AIH_Runtime(true, _Body)
	_Body(Fx, Log) {
		global _DriverReady
		_DriverReady := Ready
		LLM_Menu_ActivateRuntime((*) => 1, (*) => 0, (*) => 0, Attempt)
		AssertEqual(Expected, Fx.Ready)
	}
}
Test("agentinit: a late activation releases the startup commands once ready",
	_AIH_RuntimeLateReady.Bind(2, true, 1))
Test("agentinit: a late activation waits for driver readiness", _AIH_RuntimeLateReady.Bind(2, false, 0))
Test("agentinit: a first activation never releases the startup commands", _AIH_RuntimeLateReady.Bind(1, true, 0))
