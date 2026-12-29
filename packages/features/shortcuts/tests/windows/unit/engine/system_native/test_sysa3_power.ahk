; tests/unit/shortcuts/engine/system_native/test_sysa3_power.ahk

; ==============================================================================
; MODULE: Power Actions, refusals and reports (Windows)
; DESCRIPTION:
; What the user gets from sleep, log out, restart and shut down when Windows
; refuses them, when the script was paused meanwhile, and when an action runs
; from its registration with no adapter passed in. Also holds the helpers the
; other system_native tests share. Every native method is replaced before an
; action can reach it: nothing sleeps, logs out or shuts down.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared Helpers =======
; =================================
; =================================

; Runs Body with the named SystemControl methods replaced by recorders, so an
; action that builds its own adapter stays harmless.
; @param {Map} Stubs Method name -> Func(Args*) giving what the method returns.
_SysA3_WithNative(Stubs, Body) {
	Proto := SystemControl.Prototype
	Saved := Map()
	for Name, Stub in Stubs {
		Saved[Name] := Proto.GetOwnPropDesc(Name)
		Proto.DefineProp(Name, { Call: _SysA3_Forward.Bind(Stub) })
	}
	try return Body.Call()
	finally {
		for Name, Descriptor in Saved
			Proto.DefineProp(Name, Descriptor)
	}
}

_SysA3_Forward(Stub, Adapter, Args*) => Stub.Call(Args*)

; The lines Body logged, with the script neither paused nor muted at INFO.
; A marker line first keeps the logger from folding a line a previous test wrote.
_SysA3_Logged(Body) {
	global _LOGGER_INFO_ENABLED
	static Marker := 0
	PriorInfo := _LOGGER_INFO_ENABLED
	Lines := []
	_LOGGER_INFO_ENABLED := true
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		LoggerWarn("sysa3", "Capture {1}.", ++Marker)
		Body.Call()
	} finally {
		LoggerClearTestSink()
		_LOGGER_INFO_ENABLED := PriorInfo
	}
	Lines.RemoveAt(1)
	return Lines
}

; How many lines carry both the level tag and the text.
_SysA3_Count(Lines, Level, Text) {
	Found := 0
	for Line in Lines {
		if InStr(Line, "[" . Level . "]") && InStr(Line, Text, true)
			Found += 1
	}
	return Found
}

; Runs Body unpaused, then puts the pause state back.
_SysA3_Unpaused(Body) {
	Prior := A_IsSuspended
	try {
		Suspend(false)
		return Body.Call()
	} finally Suspend(Prior)
}

; Runs Body after the lifecycle moved on, as a reload or a resume does.
_SysA3_Retired(Body) {
	global _LifecycleLatestTransition
	Prior := _LifecycleLatestTransition
	try {
		_LifecycleLatestTransition := { Sysa3: "newer transition" }
		return Body.Call()
	} finally _LifecycleLatestTransition := Prior
}

; Runs Body while the script is paused.
_SysA3_Paused(Body) {
	Prior := A_IsSuspended
	try {
		Suspend(true)
		return Body.Call()
	} finally Suspend(Prior)
}





; ===============================
; ===============================
; ======= 2/ Power Double =======
; ===============================
; ===============================

class _SysA3Power {
	Standby := true
	ModernStandby := false
	Sleeps := true
	Spawns := true
	Failure := ""
	Calls := []
	Deferred := []
	Observers := []
	Stubs() => Map(
		"Defer", (Fn, DelayMs := 1) => this.Deferred.Push(Fn),
		"SleepCapabilities", () => this.Capabilities(),
		"Suspend", () => (this.Calls.Push("suspend"), this.Sleeps),
		"PostBroadcast", (Msg, WParam, LParam) => (this.Calls.Push("displays off"), true),
		"SpawnObserved", (Executable, Args, OnDone) => this.Spawn(Executable, Args, OnDone))
	Capabilities() {
		if (this.Failure != "")
			throw Error(this.Failure)
		return { Standby: this.Standby, ModernStandby: this.ModernStandby }
	}
	Spawn(Executable, Args, OnDone) {
		if (this.Failure != "")
			throw Error(this.Failure)
		Line := ""
		for Argument in Args
			Line .= Argument . ";"
		this.Calls.Push(Line)
		this.Observers.Push(OnDone)
		return this.Spawns
	}
}

; Fires sleep_computer with no adapter passed in, then its delayed step under
; Around. Returns { Answer, Lines, Power }.
_SysA3_Sleep(Power, Around := 0) {
	Result := { Answer: "", Power: Power }
	Body() {
		GestureSysSleepComputer()
		Step := () => Result.Answer := Power.Deferred[1].Call()
		Result.Lines := _SysA3_Logged(IsObject(Around) ? () => Around.Call(Step) : Step)
	}
	_SysA3_Unpaused(() => _SysA3_WithNative(Power.Stubs(), Body))
	return Result
}





; ========================
; ========================
; ======= 3/ Sleep =======
; ========================
; ========================

_SysA3_SleepRuns() {
	Result := _SysA3_Sleep(_SysA3Power())
	AssertEqual(1, Result.Power.Calls.Length)
	AssertEqual("suspend", Result.Power.Calls[1])
	AssertEqual(true, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "INFO", "Putting the computer to sleep."))
}
Test("power actions: sleeping is announced and succeeds (sysa3-power)", _SysA3_SleepRuns)

_SysA3_SleepCancelled(Around) {
	Result := _SysA3_Sleep(_SysA3Power(), Around)
	AssertEqual(0, Result.Power.Calls.Length, "the computer stays awake")
	AssertEqual(false, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "INFO", "sleep_computer was cancel"))
}
Test("power actions: a paused script does not put the computer to sleep (sysa3-power)",
	_SysA3_SleepCancelled.Bind(_SysA3_Paused))
Test("power actions: a sleep asked before a reload is dropped (sysa3-power)",
	_SysA3_SleepCancelled.Bind(_SysA3_Retired))

_SysA3_StandbyKinds() {
	for Row in [
		{ Standby: true, Modern: true, Expected: "suspend" },
		{ Standby: false, Modern: false, Expected: "suspend" },
		{ Standby: false, Modern: true, Expected: "displays off" }] {
		Power := _SysA3Power()
		Power.Standby := Row.Standby, Power.ModernStandby := Row.Modern
		Result := _SysA3_Sleep(Power)
		AssertEqual(1, Power.Calls.Length)
		AssertEqual(Row.Expected, Power.Calls[1], "only a computer without standby sleeps through its displays")
		AssertEqual(Row.Expected = "displays off" ? 1 : 0,
			_SysA3_Count(Result.Lines, "INFO", "This computer has modern standby"))
	}
}
Test("power actions: only a modern standby computer switches its displays off instead (sysa3-power)",
	_SysA3_StandbyKinds)

_SysA3_SleepRefused() {
	Power := _SysA3Power()
	Power.Sleeps := false
	Result := _SysA3_Sleep(Power)
	AssertEqual(false, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", "sleep_computer was refused by Windows"))
}
Test("power actions: a sleep Windows refuses is reported (sysa3-power)", _SysA3_SleepRefused)

_SysA3_SleepThrows() {
	Power := _SysA3Power()
	Power.Failure := "no power service"
	Result := _SysA3_Sleep(Power)
	AssertEqual(false, Result.Answer)
	AssertEqual(0, Power.Calls.Length)
	AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", "could not be put to sleep: no power service"))
}
Test("power actions: a failed power query is reported, never thrown (sysa3-power)", _SysA3_SleepThrows)





; ==================================
; ==================================
; ======= 4/ End Of Session ========
; ==================================
; ==================================

; Ends the session with no adapter passed in. Returns { Answer, Lines }.
_SysA3_EndSession(Power) {
	Result := { Answer: "" }
	Body() {
		Result.Lines := _SysA3_Logged(() => Result.Answer := GestureSysEndSession("log_out"))
	}
	_SysA3_WithNative(Power.Stubs(), Body)
	return Result
}

_SysA3_EndSessionOutcomes() {
	Power := _SysA3Power()
	Result := _SysA3_EndSession(Power)
	AssertEqual(true, Result.Answer)
	AssertEqual("/l;", Power.Calls[1])
	AssertEqual(1, _SysA3_Count(Result.Lines, "INFO", "log_out was requested."))

	Power := _SysA3Power()
	Power.Spawns := false
	Result := _SysA3_EndSession(Power)
	AssertEqual(false, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", "log_out: shutdown.exe did not start."))
	AssertEqual(0, _SysA3_Count(Result.Lines, "INFO", "was requested"))

	Power := _SysA3Power()
	Power.Failure := "blocked by policy"
	Result := _SysA3_EndSession(Power)
	AssertEqual(false, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", "log_out could not start: blocked by policy"))
}
Test("power actions: a session end that cannot start is reported (sysa3-power)", _SysA3_EndSessionOutcomes)

_SysA3_EndSessionExit() {
	Power := _SysA3Power()
	_SysA3_EndSession(Power)
	OnDone := Power.Observers[1]
	AssertEqual(0, _SysA3_Count(_SysA3_Logged(() => OnDone.Call(0, "")), "ERROR", "refused"))
	Lines := _SysA3_Logged(() => OnDone.Call(1, " `tAccess is denied.`r`n"))
	AssertEqual(1, _SysA3_Count(Lines, "ERROR", "log_out was refused by Windows (1): Access is denied."))
	AssertFalse(InStr(Lines[1], "denied.`r") > 0, "the output is trimmed")
	Silent := _SysA3_Logged(() => OnDone.Call(5))
	AssertEqual(1, Silent.Length)
	AssertContains(Silent[1], "log_out was refused by Windows (5): ")
	AssertFalse(InStr(Silent[1], "mutated") > 0)
	AssertTrue(RegExMatch(Silent[1], "\(5\): \s*$") > 0, "no output adds nothing: " . Silent[1])
}
Test("power actions: a refusal from shutdown.exe reaches the log (sysa3-power)", _SysA3_EndSessionExit)





; =================================
; =================================
; ======= 5/ Registrations ========
; =================================
; =================================

; Fires a registered action and runs everything it deferred.
_SysA3_RunRegistered(Action, Power) {
	Drain() {
		global GESTURE_ACTIONS
		GESTURE_ACTIONS[Action].Fn.Call()
		while Power.Deferred.Length
			Power.Deferred.RemoveAt(1).Call()
	}
	_SysA3_Unpaused(() => _SysA3_WithNative(Power.Stubs(), Drain))
}

; Fires a registered action and pauses the script before its deferred step.
_SysA3_PausedRegistered(Action, Power) {
	Late() {
		global GESTURE_ACTIONS
		GESTURE_ACTIONS[Action].Fn.Call()
		Lines := _SysA3_Logged(() => _SysA3_Paused(Power.Deferred[1]))
		AssertEqual(1, _SysA3_Count(Lines, "INFO", "'" . Action . "' was canceled"), Action)
	}
	_SysA3_WithNative(Power.Stubs(), Late)
	AssertEqual(0, Power.Calls.Length, Action . " does nothing while paused")
}

_SysA3_RegisteredPower() {
	for Action, Expected in Map("sleep_computer", "suspend", "log_out", "/l;",
		"restart_computer", "/r;/t;0;", "shut_down", "/s;/t;0;") {
		Power := _SysA3Power()
		_SysA3_RunRegistered(Action, Power)
		AssertEqual(1, Power.Calls.Length, Action . " does one thing")
		AssertEqual(Expected, Power.Calls[1], Action)
		_SysA3_PausedRegistered(Action, _SysA3Power())
	}
}
Test("power actions: each registered action runs its own command (sysa3-power)", _SysA3_RegisteredPower)
