; tests/unit/gestures/engine/test_touchpad_restart_launch.ahk

; ==============================================================================
; MODULE: Touchpad Restart and Automatic Setup
; DESCRIPTION:
; The registry setup and the elevated restart of the touchpad: one restart at a
; time, nothing left behind when it cannot start, elevation only when a restart
; is really asked, and the deferred setup after onboarding reporting its end.
; No device, registry value or process of the computer is touched.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

_GTR_IdleJob() => Map("epoch", 7, "pid", 0, "script", "", "result", "", "done", 0, "starting", false)

; Runs Body over a private restart job; every effect of a launch is recorded.
; Ports answers: written, launches, pid, launchFails, alive.
_GTR_With(Body, Ports := 0) {
	global _GestureRestartJob
	Saved := _GestureRestartJob
	State := { Ports: (Ports is Map) ? Ports : Map(), Deleted: [], Written: [], Runs: [], Timers: [],
		Polls: [], Log: "" }
	Get(Name, Default) => State.Ports.Get(Name, Default)
	Write(Path, Text) {
		State.Written.Push([Path, Text])
		return Get("written", true)
	}
	Elevate(Function, Path, &Pid) {
		State.Runs.Push(Path)
		if Get("launchFails", false)
			throw Error("The elevation was refused.")
		if Get("steals", false)
			_GestureRestartAbortReservation(_GestureRestartJob["epoch"])
		Pid := 4242
	}
	Doubles := [
		[TouchpadRegistrySkipsDeviceRestart, (*) => Get("isolated", false)],
		[FSWrite, Write],
		[FSDelete, (Path) => State.Deleted.Push(Path)],
		[SetTimer, (Action, Period := "") => State.Timers.Push([Action, Period])],
		[FileExist, (Path) => Get("resultExists", "")],
		[ProcessExist, (Pid) => Get("alive", 0)],
		[_GestureRestartPoll, (Epoch) => (State.Polls.Push(Epoch), Get("settles", false) && (_GestureRestartJob["pid"] := 0))]]
	try {
		_GestureRestartJob := _GTR_IdleJob()
		; The worker's PID comes back through a reference, which the doubles
		; helper cannot forward: this one is installed by hand.
		GestureRestartRunElevated.DefineProp("Call", { Call: Elevate })
		State.Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles, Body.Bind(State)))
	} finally {
		GestureRestartRunElevated.DeleteProp("Call")
		_GestureRestartJob := Saved
	}
	return State
}





; ===========================
; ===========================
; ======= 2/ Launch =========
; ===========================
; ===========================

_GTR_Launch() {
	State := _GTR_With(_GTR_LaunchBody)
	AssertContains(State.Log, "[START]")
	AssertContains(State.Log, "[SUCCESS]")
	AssertContains(State.Log, "4242")
}
_GTR_LaunchBody(State) {
	global _GestureRestartJob, DriverPid
	Done := (*) => 0
	AssertTrue(GestureRestartTouchpadDevice(Done))
	Stem := A_Temp . "\ergopti_touchpad_restart_" . DriverPid . "_8"
	AssertEqual(1, State.Runs.Length, "one elevated launch")
	AssertEqual(Stem . ".ps1", State.Runs[1])
	AssertEqual(2, State.Deleted.Length, "a stale result is removed before the launch")
	AssertEqual(Stem . ".result", State.Deleted[1])
	AssertEqual(Stem . ".result.stage", State.Deleted[2])
	AssertEqual(Stem . ".ps1", State.Written[1][1])
	AssertEqual(Chr(0xFEFF) . _GestureRestartBuildPsScript(Stem . ".result"), State.Written[1][2],
		"PowerShell 5.1 needs the byte-order mark")
	AssertEqual(1, State.Timers.Length, "the completion is watched")
	AssertEqual(-TimingsGet("gestures", "worker_result_poll_ms"), State.Timers[1][2])
	AssertEqual(8, _GestureRestartJob["epoch"])
	AssertEqual(4242, _GestureRestartJob["pid"])
	AssertEqual(false, _GestureRestartJob["starting"])
	AssertEqual(Stem . ".ps1", _GestureRestartJob["script"])
	AssertEqual(Stem . ".result", _GestureRestartJob["result"])
	AssertTrue(_GestureRestartJob["done"] == Done)
}
Test("gestures: the touchpad restart launches one elevated worker and watches it (gesture-restart-launch)",
	_GTR_Launch)

_GTR_Isolated() {
	State := _GTR_With(_GTR_IsolatedBody, Map("isolated", true))
	AssertEqual(0, State.Runs.Length, "an isolated profile elevates nothing")
	AssertEqual(0, State.Written.Length)
}
_GTR_IsolatedBody(State) {
	global _GestureRestartJob
	AssertTrue(GestureRestartTouchpadDevice())
	AssertEqual(7, _GestureRestartJob["epoch"])
}
Test("gestures: an isolated profile reports success without elevating (gesture-restart-launch)", _GTR_Isolated)

_GTR_Busy() {
	for Ports, Said in Map(Map(), "already pending", Map("alive", 99), "already running",
			Map("resultExists", "A"), "completion is pending") {
		Run := _GTR_With(_GTR_BusyBody.Bind(Said == "already pending"), Ports)
		AssertEqual(0, Run.Runs.Length, "no second launch: " . Said)
		AssertContains(Run.Log, Said)
	}
}
_GTR_BusyBody(Starting, State) {
	global _GestureRestartJob
	if Starting
		_GestureRestartJob["starting"] := true
	else
		_GestureRestartJob["pid"] := 99
	AssertFalse(GestureRestartTouchpadDevice())
}
Test("gestures: a restart under way refuses a second one (gesture-restart-launch)", _GTR_Busy)

; A finished worker is settled on the spot, then the new restart starts.
_GTR_Settles() {
	for Ports in [Map("resultExists", "A", "settles", true), Map("settles", true)] {
		State := _GTR_With(_GTR_SettlesBody, Ports)
		AssertEqual(1, State.Polls.Length, "the finished job is read once")
		AssertEqual(7, State.Polls[1])
		AssertEqual(1, State.Runs.Length)
	}
}
_GTR_SettlesBody(State) {
	global _GestureRestartJob
	_GestureRestartJob["pid"] := 99
	AssertTrue(GestureRestartTouchpadDevice())
}
Test("gestures: a finished restart is settled before the next one (gesture-restart-launch)", _GTR_Settles)

_GTR_Failures() {
	for Ports, Said in Map(Map("written", false), "Could not write", Map("launchFails", true), "The elevation was refused") {
		State := _GTR_With(_GTR_FailureBody, Ports)
		AssertContains(State.Log, Said)
		AssertContains(State.Log, "[ERROR]")
		if Ports.Has("launchFails")
			AssertContains(State.Deleted[State.Deleted.Length], ".ps1", "the unused script is removed")
		else
			AssertEqual(0, State.Runs.Length, "nothing runs without its script")
	}
}
_GTR_FailureBody(State) {
	global _GestureRestartJob
	AssertFalse(GestureRestartTouchpadDevice((*) => 0))
	AssertEqual(false, _GestureRestartJob["starting"], "the reservation is given back")
	AssertEqual(0, _GestureRestartJob["done"])
	AssertEqual(0, _GestureRestartJob["pid"])
}
Test("gestures: a restart that cannot start leaves nothing reserved (gesture-restart-launch)", _GTR_Failures)

_GTR_LostReservation() {
	State := _GTR_With(_GTR_LostBody, Map("steals", true))
	AssertContains(State.Log, "Touchpad restart lost its reservation while its worker started.")
}
_GTR_LostBody(State) {
	global _GestureRestartJob
	AssertEqual(0, GestureRestartTouchpadDevice(), "the caller is told that the restart is lost")
	AssertEqual(0, _GestureRestartJob["pid"])
}
Test("gestures: a lost restart reservation is never silently published (gesture-restart-launch)",
	_GTR_LostReservation)

_GTR_ReservationRefusals() {
	_GTR_With(_GTR_ReservationBody)
}
_GTR_ReservationBody(State) {
	global _GestureRestartJob
	for Candidate in [0, Map("epoch", 1), Map("epoch", 1, "starting", false)]
		AssertThrows(_GestureRestartReserve.Bind(Candidate), "only a starting candidate reserves")
	Armed := []
	Candidate := _GTR_IdleJob(), Candidate["starting"] := true, Candidate["epoch"] := 8
	AssertTrue(_GestureRestartReserve(Candidate, (Fn, Period) => Armed.Push(Period)))
	AssertTrue(_GestureRestartJob == Candidate)
	AssertEqual(1, Armed.Length)
	AssertEqual(-TimingsGet("gestures", "worker_result_poll_ms"), Armed[1])
	AssertFalse(_GestureRestartReserve(Candidate), "one reservation at a time")
	_GestureRestartAbortReservation(3)
	AssertEqual(true, _GestureRestartJob["starting"], "another epoch releases nothing")
	Candidate["done"] := 1
	_GestureRestartAbortReservation(8)
	AssertEqual(false, _GestureRestartJob["starting"])
	AssertEqual(0, _GestureRestartJob["done"])
	Candidate["done"] := 1
	_GestureRestartAbortReservation(8)
	AssertEqual(1, _GestureRestartJob["done"], "a published job is not rewound")
	_GestureRestartJob["pid"] := 5
	Second := _GTR_IdleJob(), Second["starting"] := true
	AssertFalse(_GestureRestartReserve(Second), "a running worker blocks the reservation")
}
Test("gestures: the restart is reserved once and only by its own epoch (gesture-restart-launch)",
	_GTR_ReservationRefusals)

_GTR_Elevated() {
	Commands := []
	Note(Function, Target, WorkingDir := "", Options := "", &Pid := 0) {
		Commands.Push([Target, Options])
		Pid := 77
	}
	Launched := 0
	Elevate() {
		GestureRestartRunElevated("C:\Temp dir\worker.ps1", &Launched)
	}
	Run.DefineProp("Call", { Call: Note })
	try Elevate()
	finally Run.DeleteProp("Call")
	AssertEqual(77, Launched)
	Command := Commands[1][1]
	AssertEqual(1, InStr(Command, '*RunAs "' . ShellRunner_WinPsPath() . '" '), "elevated, by absolute path")
	AssertContains(Command, " -NoProfile ")
	AssertContains(Command, ' -File "C:\Temp dir\worker.ps1"')
	AssertEqual("Hide", Commands[1][2], "no console flashes")
}
Test("gestures: the worker runs elevated, hidden, with a quoted script path (gesture-restart-launch)",
	_GTR_Elevated)





; ======================================
; ======================================
; ======= 3/ Automatic setup ===========
; ======================================
; ======================================

_GTR_Configure(Applied, Restarted, &Restarts, &Refreshes, &Log) {
	Restarts := [], Refreshes := 0, Answer := ""
	Restart(OnDone := 0) {
		Restarts.Push(OnDone)
		return Restarted
	}
	Refresh(*) {
		Refreshes += 1
	}
	Configure() {
		Answer := GestureAutoConfigureRegistry("done-port")
	}
	Doubles := [[TouchpadRegistryApply, (*) => Applied], [GestureSystemRequestRefresh, Refresh],
		[GestureRestartTouchpadDevice, Restart]]
	Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles, Configure))
	return Answer
}

_GTR_ConfigureOutcomes() {
	AssertTrue(_GTR_Configure(true, true, &Restarts, &Refreshes, &Log))
	AssertEqual(1, Refreshes, "the menu is refreshed from the registry")
	AssertEqual(1, Restarts.Length)
	AssertEqual("done-port", Restarts[1])
	AssertContains(Log, "[SUCCESS]")
	AssertFalse(_GTR_Configure(false, true, &Restarts, &Refreshes, &Log))
	AssertEqual(1, Refreshes, "partly written values show in the menu too")
	AssertEqual(0, Restarts.Length, "no restart over a failed write")
	AssertContains(Log, "[ERROR]")
	AssertFalse(_GTR_Configure(true, false, &Restarts, &Refreshes, &Log))
	AssertContains(Log, "[ERROR]")
	AssertFalse(InStr(Log, "[SUCCESS]"))
}
Test("gestures: the automatic setup restarts the touchpad only over written values (gesture-auto-configure)",
	_GTR_ConfigureOutcomes)

_GTR_Deferred(Outcome, Suspended := false) {
	State := { Calls: [], Timers: [], Log: "" }
	Configure(OnDone := 0) {
		State.Calls.Push(OnDone)
		if Outcome == "throws"
			throw Error("registry gone")
		return Outcome == "started"
	}
	Doubles := [[GestureAutoConfigureRegistry, Configure],
		[SetTimer, (Action, Period := "") => State.Timers.Push([Action, Period])]]
	Was := A_IsSuspended
	try {
		Suspend(Suspended)
		State.Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles, _DeferredGestureAutoConfigure))
	} finally Suspend(Was)
	return State
}

_GTR_DeferredOutcomes() {
	Run := _GTR_Deferred("started")
	AssertEqual(1, Run.Calls.Length)
	AssertEqual("_DeferredGestureAutoConfigureDone", Run.Calls[1].Name, "its end is reported")
	AssertContains(Run.Log, "[START]")
	AssertFalse(InStr(Run.Log, "[ERROR]"))
	AssertEqual(0, Run.Timers.Length)
	Run := _GTR_Deferred("refused")
	AssertContains(Run.Log, "could not start")
	Run := _GTR_Deferred("throws")
	AssertContains(Run.Log, "registry gone")
	AssertFalse(InStr(Run.Log, "could not start"), "one cause, reported once")
}
Test("gestures: the deferred setup runs once and reports why it could not (gesture-auto-configure)",
	_GTR_DeferredOutcomes)

_GTR_DeferredPaused() {
	Run := _GTR_Deferred("started", true)
	AssertEqual(0, Run.Calls.Length, "a paused driver configures nothing")
	AssertEqual(1, Run.Timers.Length, "it waits")
	AssertEqual("_DeferredGestureAutoConfigure", Run.Timers[1][1].Name)
	AssertEqual(-TimingsGet("gestures", "auto_configure_delay_ms"), Run.Timers[1][2])
}
Test("gestures: the deferred setup waits while the driver is paused (gesture-auto-configure)",
	_GTR_DeferredPaused)

_GTR_DoneReported() {
	Log := UpdaterLog_Of(_DeferredGestureAutoConfigureDone.Bind(true))
	AssertContains(Log, "[SUCCESS]")
	AssertFalse(InStr(Log, "[ERROR]"))
	Log := UpdaterLog_Of(_DeferredGestureAutoConfigureDone.Bind(false))
	AssertContains(Log, "[ERROR]")
	AssertFalse(InStr(Log, "[SUCCESS]"))
}
Test("gestures: the deferred setup says whether the restart completed (gesture-auto-configure)",
	_GTR_DoneReported)
