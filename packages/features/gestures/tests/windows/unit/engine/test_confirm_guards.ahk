; tests/unit/gestures/engine/test_confirm_guards.ahk

; ==============================================================================
; MODULE: Confirmation Guards
; DESCRIPTION:
; A destructive action is dropped when the driver is paused between two steps of
; its confirmation, when its target is no longer the one asked about, and when
; a restart or a long language name cannot be honored.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; A recording system. The window stays the same; the driver is paused while the
; PauseAt-th look at it is taken.
class _GCG_System {
	__New(PauseAt := 0) {
		this.PauseAt := PauseAt, this.Looks := 0
		this.Deferred := [], this.Questions := []
	}
	ActiveWindow() => { Hwnd: 11, Pid: 22, Class: "Fixture" }
	Defer(Fn) => this.Deferred.Push(Fn)
	WindowSnapshot(Hwnd) {
		this.Looks += 1
		if this.Looks == this.PauseAt
			Suspend(true)
		return this.ActiveWindow()
	}
	Ask(Message, Title) {
		this.Questions.Push(Message)
		return "OK"
	}
	Activate(Hwnd) => true
}

_GCG_PausedAt(Look) {
	Run := { System: _GCG_System(Look), Ran: [], Answered: "unset", Log: "" }
	Steps() {
		GestureInvokeAction("unblock_file_selection", "gesture__tap_3", Run.System)
		Run.Answered := Run.System.Deferred[1].Call()
	}
	Was := A_IsSuspended
	try Run.Log := UpdaterLog_Of(() => UpdaterDoubles_With(
		[[_GestureRunAction, (Args*) => Run.Ran.Push(Args[1])]], Steps))
	finally Suspend(Was)
	return Run
}





; ==========================
; ==========================
; ======= 2/ Pausing =======
; ==========================
; ==========================

_GCG_Pauses() {
	for Look, Said in Map(2, "before its question", 3, "before focus restoration",
			4, "before dispatch") {
		Run := _GCG_PausedAt(Look)
		AssertEqual(0, Run.Ran.Length, Said)
		AssertTrue(Run.Answered == false, Said)
		AssertEqual(Look == 2 ? 0 : 1, Run.System.Questions.Length, Said)
		AssertContains(Run.Log, Said . ": the script is suspended.")
	}
	Run := _GCG_PausedAt(0)
	AssertEqual(1, Run.Ran.Length, "an unpaused confirmation runs")
}
Test("gestures: a pause between two confirmation steps drops the action (gesture-confirm)", _GCG_Pauses)





; ==========================
; ==========================
; ======= 3/ Targets =======
; ==========================
; ==========================

_GCG_Adapter() {
	Run := { System: _GCG_System(), Result: "unset" }
	UpdaterDoubles_With([[SystemControl, (*) => Run.System]],
		() => GestureInvokeAction("empty_trash", "gesture__tap_3"))
	AssertEqual(1, Run.System.Deferred.Length, "the real adapter is used when none is given")
	Broken := { ActiveWindow: (*) => _GCG_NoDesktop() }
	Log := UpdaterLog_Of(() => Run.Result := GestureInvokeAction("empty_trash", "gesture__tap_3", Broken))
	AssertTrue(Run.Result == false)
	AssertContains(Log, "failed during confirmation preflight: no desktop.")
}
_GCG_NoDesktop() {
	throw Error("no desktop")
}
Test("gestures: a confirmed action asks through the system adapter, and a broken one is logged (gesture-confirm)",
	_GCG_Adapter)

_GCG_Incomplete() {
	for Partial in [{ Pid: 2, Class: "a" }, { Hwnd: 1, Class: "a" }, { Hwnd: 1, Pid: 2 }] {
		Caught := ""
		try _GestureCopyWindowSnapshot(Partial)
		catch TypeError as Err
			Caught := Err.Message
		AssertEqual("A confirmed window target requires HWND, PID and class.", Caught)
	}
}
Test("gestures: an incomplete window answer says what is missing (gesture-confirm)", _GCG_Incomplete)

_GCG_Lease() {
	Sys := { WindowSnapshot: (This, Hwnd) => { Hwnd: 1, Pid: 2, Class: "a" },
		ProcessTargetIsLive: (This, Lease) => true }
	Target(Lease?) {
		Value := { Hwnd: 1, Pid: 2, Class: "a", TargetPid: 5 }
		if IsSet(Lease)
			Value.ProcessLease := Lease
		return Value
	}
	Live(Value, Pid := 5, Refusal := "") {
		Result := []
		UpdaterDoubles_With([[GestureSysForceQuitTarget, (*) => { Pid: Pid, Refusal: Refusal }]],
			() => Result.Push(_GestureConfirmedTargetIsLive(Value, Sys)))
		return Result[1]
	}
	AssertTrue(Live(Target({ Pid: 5 })))
	AssertFalse(Live(Target()), "no handle on the process")
	AssertFalse(Live(Target(0)), "a handle never acquired")
	AssertFalse(Live(Target({})), "a handle on no process")
	AssertFalse(Live(Target({ Pid: 6 })), "a handle on another process")
	AssertFalse(Live(Target({ Pid: 5 }), 6), "another process is behind the window")
	AssertFalse(Live(Target({ Pid: 5 }), 5, "it is the desktop"), "the process may no longer be quit")
}
Test("gestures: a force quit keeps only the process it was asked about (gesture-confirm)", _GCG_Lease)





; =====================================
; =====================================
; ======= 4/ Limits and restart =======
; =====================================
; =====================================

_GCG_LongLanguage() {
	Long := ""
	Loop LLM_Translate_Config()["max_language_bytes"] + 1
		Long .= "a"
	ErrorText := ""
	AssertFalse(GestureValidateActionParameter("llm_prompt_prediction",
		"translate" . LLM_PROMPT_ACTION_SEPARATOR . "2" . LLM_PROMPT_ACTION_SEPARATOR . Long, &ErrorText))
	AssertEqual(t("dialog.gestures.param_err_llm_prompt"), ErrorText)
}
Test("parameters: an over-long translation language is refused with its prompt (gesture-parameter-accepted)",
	_GCG_LongLanguage)

_GCG_Restart(Job, Body) {
	global _GestureRestartJob
	Saved := _GestureRestartJob
	try {
		_GestureRestartJob := Job
		Body.Call()
	} finally _GestureRestartJob := Saved
}

_GCG_Job(Pid := 0) => Map("epoch", 7, "pid", Pid, "script", "C:\job.ps1", "result", "C:\job.result",
	"done", 0, "starting", false)

_GCG_PausedPoll() {
	Timers := []
	Note(Action, Period := "") => Timers.Push(Period)
	Was := A_IsSuspended
	try {
		Suspend(true)
		_GCG_Restart(_GCG_Job(50), () => UpdaterDoubles_With([[SetTimer, Note]], () => _GestureRestartPoll(7)))
	} finally Suspend(Was)
	AssertEqual(1, Timers.Length, "the completion waits for the driver to resume")
	AssertEqual(-TimingsGet("gestures", "worker_result_poll_ms"), Timers[1])
}
Test("gestures: a paused driver keeps a restart completion for later (gesture-restart-poll)", _GCG_PausedPoll)

_GCG_FailedPoll() {
	Log := ""
	Poll() {
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[FileExist, (*) => "A"], [FSRead, (*) => "1"],
			[FSDelete, (*) => true]], () => _GestureRestartPoll(7)))
	}
	_GCG_Restart(_GCG_Job(50), Poll)
	AssertContains(Log, "Touchpad restart failed or did not publish a result.")
	AssertFalse(InStr(Log, "[SUCCESS]"))
}
Test("gestures: a failed restart is never reported as completed (gesture-restart-poll)", _GCG_FailedPoll)

; Its caller reports the failure when the restart answers no: an exception
; would skip that report.
_GCG_Lost() {
	Answer := "", Log := ""
	Steal(Function, Path, &Pid) {
		_GestureRestartAbortReservation(8)
		Pid := 4242
	}
	try {
		GestureRestartRunElevated.DefineProp("Call", { Call: Steal })
		_GCG_Restart(_GCG_Job(), () => Log := UpdaterLog_Of(() => UpdaterDoubles_With(
			[[TouchpadRegistrySkipsDeviceRestart, (*) => false], [FSWrite, (*) => true], [FSDelete, (*) => true],
			[SetTimer, (*) => 0]], () => Answer := GestureRestartTouchpadDevice())))
	} finally GestureRestartRunElevated.DeleteProp("Call")
	AssertEqual(0, Answer, "refused like every other failed launch")
	AssertContains(Log, "Touchpad restart lost its reservation while its worker started.")
	AssertFalse(InStr(Log, "worker launched"))
}
Test("gestures: a lost restart reservation is refused and named (gesture-restart-launch)", _GCG_Lost)
