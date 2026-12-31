; tests/unit/tray/test_tray_startup_answers.ahk

; ==============================================================================
; MODULE: Tray Startup Answers
; DESCRIPTION:
; What tray/adapters/startup_click.ahk and startup_commands.ahk answer and say:
; the callbacks they register, the request times they keep, the boot-profile
; lines a reader of the log relies on, the generations a stale callback can never
; revive, and the messages of their refusals.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; A gate whose readiness, opening, timers, popup and close are recorded.
_TSN_Gate(Ready := false, EarlyNative := 0) {
	State := { Ready: Ready, Shown: 0, Timers: [], Popups: 0, Closed: 0, Asked: 0, Registered: [] }
	IsReady() {
		State.Asked += 1
		return State.Ready
	}
	State.Gate := TrayStartupClick(IsReady, () => State.Shown += 1, (Fn, Delay) => State.Timers.Push(Fn),
		(Message, Callback, Threads) => State.Registered.Push([Message, Callback]), () => State.Popups += 1,
		() => State.Closed += 1, 0, EarlyNative)
	return State
}

; Runs Body while the stall watchdog's modal state is a disposable one.
_TSN_WithModalState(Body) {
	global _KeyboardHookGuardModal
	Saved := _KeyboardHookGuardModal
	_KeyboardHookGuardModal := { open_ms: 0, ms: 0.0 }
	try Body()
	finally _KeyboardHookGuardModal := Saved
}





; =================================
; =================================
; ======= 2/ The click gate =======
; =================================
; =================================

_TSN_IdleFirstNotifyCloses() {
	State := _TSN_Gate(true)
	AssertFalse(State.Gate.NotifyReady(), "nothing waited")
	AssertEqual(1, State.Closed, "the very first readiness closes the early surface")
	AssertEqual(0, State.Timers.Length)
}
Test("tray startup answers: the first readiness with nothing pending closes the early surface",
	_TSN_IdleFirstNotifyCloses)

_TSN_RegisteredCallbacksAnswer() {
	_TSN_WithModalState(_Body)
	_Body() {
		State := _TSN_Gate(true)
		AssertEqual(3, State.Registered.Length)
		AssertEqual(0, State.Registered[1][2].Call(0, 0x202, 0x404, 0), "the registered icon callback answers")
		AssertEqual(1, State.Shown, "and opens the ready menu")
		State.Registered[2][2].Call(0, 0, 0x211, 0)
		AssertTrue(State.Gate.MenuLoopOpen, "the registered menu loop callback sees the loop open")
		State.Registered[3][2].Call(0, 0, 0x212, 0)
		AssertFalse(State.Gate.MenuLoopOpen, "and closed")
	}
}
Test("tray startup answers: the registered callbacks are the gate's own handlers", _TSN_RegisteredCallbacksAnswer)

_TSN_RequestTimesAreKept() {
	Before := A_TickCount, WallBefore := BootClockWallMs()
	State := _TSN_Gate(false, () => true)
	State.Gate.OnTrayMessage(0, 0x202, 0x404, 0)
	State.Gate.OnTrayMessage(0, 0x202, 0x404, 0)
	AssertTrue(State.Gate.RequestedAt >= Before, "the first retained repeat starts the wait")
	Queued := _TSN_Gate()
	Queued.Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	AssertTrue(Queued.Gate.RequestedAt >= Before, "the first queued click starts the wait")
	Queued.Gate.RequestedAt := 77
	Queued.Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	AssertEqual(77, Queued.Gate.RequestedAt, "a later queued click keeps the first time")
	AssertTrue(Queued.Gate.PopupElapsedMs >= 0 && Queued.Gate.PopupElapsedMs < WallBefore,
		"the popup time is a duration, not a date of the boot clock")
}
Test("tray startup answers: the wait is timed from the first retained request", _TSN_RequestTimesAreKept)

_TSN_RefusedReleaseSaysWhy() {
	State := _TSN_Gate(false)
	Err := _MWT_Thrown(() => State.Gate.NotifyReady())
	AssertTrue(Err is Error)
	AssertEqual("Tray startup requests cannot be released before root publication", Err.Message)
}
Test("tray startup answers: a release before publication says why", _TSN_RefusedReleaseSaysWhy)





; ================================
; ================================
; ======= 3/ Generations =========
; ================================
; ================================

; A canceled callback stays dead after a later request is retained.
_TSN_RetainedRequestRevivesNoCancelledCallback() {
	State := _TSN_Gate()
	State.Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	State.Ready := true
	AssertTrue(State.Gate.NotifyReady())
	Stale := State.Timers[1]
	State.Gate.CancelPending()
	State.Ready := false
	State.Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	State.Ready := true
	AssertTrue(State.Gate.NotifyReady())
	State.Ready := false
	AssertFalse(State.Timers[2].Call(), "a callback that meets no readiness opens nothing")
	State.Ready := true
	AssertFalse(Stale.Call(), "the canceled callback stays canceled")
	AssertEqual(0, State.Shown)
}
Test("tray startup answers: a retained request revives no canceled callback",
	_TSN_RetainedRequestRevivesNoCancelledCallback)

; A retained callback stays dead after a cancellation.
_TSN_CancellationRevivesNoRetainedCallback() {
	State := _TSN_Gate()
	State.Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	State.Ready := true
	AssertTrue(State.Gate.NotifyReady())
	Callback := State.Timers[1]
	State.Ready := false
	AssertFalse(Callback.Call())
	AssertTrue(State.Gate.Pending, "control: the request is retained")
	State.Gate.CancelPending()
	State.Ready := true
	AssertFalse(Callback.Call(), "the retained callback stays retired after the cancellation")
	AssertEqual(0, State.Shown)
}
Test("tray startup answers: a cancellation revives no retained callback", _TSN_CancellationRevivesNoRetainedCallback)

_TSN_StaleCallbackAsksNothing() {
	State := _TSN_Gate(true)
	Stale := State.Gate.Generation
	AssertTrue(State.Gate._RetainPending(Stale), "a live generation is retained")
	Asked := State.Asked
	AssertFalse(State.Gate.ShowPending(Stale))
	AssertEqual(Asked, State.Asked, "a stale callback does not even ask for readiness")
	State.Ready := false
	AssertFalse(State.Gate.ShowPending(State.Gate.Generation), "an unready opening answers false")
}
Test("tray startup answers: a stale or unready opening answers false", _TSN_StaleCallbackAsksNothing)





; =================================
; =================================
; ======= 4/ Boot profile =========
; =================================
; =================================

_TSN_EarlyNativeClicksAreSaid() {
	State := _TSN_Gate(false, () => true)
	Lines := _MWT_Logged(() => State.Gate.OnTrayMessage(0, 0x202, 0x404, 0))
	AssertEqual(1, _MWT_Count(Lines, "[INFO] [BootProfile]", "Early click admitted to the native tray: notification_lag="))
	Lines := _MWT_Logged(() => State.Gate.OnTrayMessage(0, 0x202, 0x404, 0))
	AssertEqual(1, _MWT_Count(Lines, "[INFO] [BootProfile]",
		"Repeated early tray request retained for complete publication: requests=2."))
}
Test("tray startup answers: early native clicks are told to the boot profile", _TSN_EarlyNativeClicksAreSaid)

_TSN_QueuedClickIsSaid() {
	State := _TSN_Gate()
	Lines := _MWT_Logged(() => State.Gate.OnTrayMessage(0, 0x205, 0x404, 0))
	AssertEqual(1, _MWT_Count(Lines, "[INFO] [BootProfile]", "Early tray callback completed: notification_lag=",
		" ms, callback="))
	State.Ready := true
	State.Gate.NotifyReady()
	Lines := _MWT_Logged(() => State.Timers[1].Call())
	AssertEqual(1, _MWT_Count(Lines, "[INFO] [BootProfile]", "Opening the ready tray after 1 early request(s); request wait="))
	Fresh := _TSN_Gate(true)
	Lines := _MWT_Logged(() => Fresh.Gate.ShowPending(Fresh.Gate.Generation))
	AssertEqual(1, _MWT_Count(Lines, "Opening the ready tray after 0 early request(s)"),
		"an opening without any request is told too")
}
Test("tray startup answers: a queued click and its opening are told to the boot profile", _TSN_QueuedClickIsSaid)

_TSN_MenuLoopEndIsSaid() {
	_TSN_WithModalState(_Body)
	_Body() {
		State := _TSN_Gate(true)
		Before := A_TickCount
		Lines := _MWT_Logged(() => State.Gate.OnNativeMenuLoop(0, 0, 0x211, 0))
		AssertEqual(1, _MWT_Count(Lines, "[START] [TrayMenu]",
			"Native menu navigation started; AHK timers are blocked."))
		Lines := _MWT_Logged(() => State.Gate.OnNativeMenuLoop(0, 0, 0x212, 0))
		AssertEqual(1, _MWT_Count(Lines, "[SUCCESS] [TrayMenu]", "Native menu navigation ended after",
			"AHK timers can resume."))
		Logged := 0
		for Line in Lines
			if RegExMatch(Line, "navigation ended after (\d+) ms", &Found)
				Logged := Integer(Found[1])
		Spent := A_TickCount - Before
		AssertTrue(Logged <= Spent, "the loop is timed from its own start, not from the boot")
	}
}
Test("tray startup answers: the end of a native menu loop is said", _TSN_MenuLoopEndIsSaid)





; =====================================
; =====================================
; ======= 5/ The command owner ========
; =====================================
; =====================================

_TSN_CommandRefusalsSayWhy() {
	Err := _MWT_Thrown(() => TrayStartupCommands(0, (*) => 0))
	AssertEqual("Startup commands require readiness and dispatch owners", Err.Message)
	Owner := TrayStartupCommands(() => 2, (*) => 0, (*) => 0)
	Err := _MWT_Thrown(() => Owner.InputReady())
	AssertEqual("Startup readiness requires an exact Boolean", Err.Message)
	Owner := TrayStartupCommands(() => true, (*) => 0, (*) => 0)
	Err := _MWT_Thrown(() => Owner.Request("restart"))
	AssertTrue(Err is ValueError)
	AssertEqual("Unknown startup command", Err.Message)
	AssertEqual("TrayStartupCommands.Prototype.Request", Err.What, "the refusal names the request itself")
	AssertEqual("restart", Err.Extra)
}
Test("tray startup answers: the command owner's refusals say why", _TSN_CommandRefusalsSayWhy)

_TSN_AdmittedCommandIsSaid() {
	Owner := TrayStartupCommands(() => true, (*) => 0, (*) => 0)
	Lines := _MWT_Logged(() => Owner.Request("quit"))
	AssertEqual(1, _MWT_Count(Lines, "[INFO] [BootProfile]", "Native startup command 'quit' admitted (input_ready=1)."))
}
Test("tray startup answers: an admitted command is told to the boot profile", _TSN_AdmittedCommandIsSaid)

_TSN_QuitRunsTheQuitConfirmation() {
	global _MenuStartupCommands, _TrayStartupCommands
	SavedMenu := _MenuStartupCommands
	SavedTray := IsSet(_TrayStartupCommands) ? _TrayStartupCommands : false
	Asked := []
	try {
		_MenuStartupCommands := false
		_TrayStartupCommands := false
		_MWT_Override(QuitConfirmation_FromTray, (Fn, Args*) => Asked.Push(Args.Length),
			() => TrayStartupCommand("quit"))
		AssertEqual(1, Asked.Length, "an admitted quit asks the ordinary quit confirmation")
	} finally {
		_MenuStartupCommands := SavedMenu
		_TrayStartupCommands := SavedTray
	}
}
Test("tray startup answers: an admitted quit runs the quit confirmation", _TSN_QuitRunsTheQuitConfirmation)

_TSN_OwnMenu() {
	Shown := []
	Gate := TrayStartupClick(() => true, , (*) => 0, (*) => 0)
	Original := Menu.Prototype.GetOwnPropDesc("Show")
	Menu.Prototype.DefineProp("Show", { Call: (This, *) => Shown.Push(This) })
	try AssertEqual(0, Gate.OnTrayMessage(0, 0x202, 0x404, A_ScriptHwnd))
	finally Menu.Prototype.DefineProp("Show", Original)
	AssertEqual(1, Shown.Length)
	AssertTrue(Shown[1] == A_TrayMenu, "a click on the icon opens the driver's own menu")
}
Test("tray startup answers: a primary click opens the tray menu", _TSN_OwnMenu)
