; tests/unit/gestures/engine/test_touchpad_restart_poll.ahk

; ==============================================================================
; MODULE: Touchpad Restart Completion
; DESCRIPTION:
; What the driver does when it looks at the elevated worker: it waits while the
; worker runs, then reports its end once, removes its files and calls back.
; No process or file is touched.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs one poll over a private job. Ports answers: pid, result (the worker's
; text, false when absent), alive, epoch (the polled one), starting.
_GRP_Poll(Ports) {
	global _GestureRestartJob
	State := { Deleted: [], Timers: [], Done: [], Log: "" }
	Saved := _GestureRestartJob
	Result := Ports.Get("result", false)
	Doubles := [
		[FileExist, (Path) => Result is String ? "A" : ""],
		[ProcessExist, (Pid) => Ports.Get("alive", 0)],
		[FSRead, (Path) => Result],
		[FSDelete, (Path) => State.Deleted.Push(Path)],
		[SetTimer, (Action, Period := "") => State.Timers.Push(Period)]]
	try {
		_GestureRestartJob := Map("epoch", 3, "pid", Ports.Get("pid", 50), "script", "C:\job.ps1",
			"result", "C:\job.result", "done", (Ok) => State.Done.Push(Ok), "starting", Ports.Get("starting", false))
		State.Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles,
			_GestureRestartPoll.Bind(Ports.Get("epoch", 3))))
		State.Job := _GestureRestartJob
	} finally _GestureRestartJob := Saved
	return State
}

_GRP_Success() {
	State := _GRP_Poll(Map("result", "0", "alive", 50))
	AssertEqual(1, State.Done.Length, "the caller hears once")
	AssertTrue(State.Done[1], "a written result wins over a live process id")
	AssertEqual(3, State.Deleted.Length)
	AssertEqual("C:\job.ps1", State.Deleted[1])
	AssertEqual("C:\job.result", State.Deleted[2])
	AssertEqual("C:\job.result.stage", State.Deleted[3])
	AssertEqual(0, State.Job["pid"])
	AssertEqual(0, State.Job["done"])
	AssertEqual(0, State.Timers.Length)
	AssertContains(State.Log, "[SUCCESS]")
	AssertFalse(InStr(State.Log, "[ERROR]"))
}
Test("gestures: a finished restart is reported once and leaves no file (gesture-restart-poll)", _GRP_Success)

_GRP_Failure() {
	State := _GRP_Poll(Map("result", "1`nAccess denied."))
	AssertEqual(1, State.Done.Length)
	AssertFalse(State.Done[1])
	AssertContains(State.Log, "Access denied")
	AssertFalse(InStr(State.Log, "Access denied.."), "the reason's period is not doubled")
	State := _GRP_Poll(Map("result", false))
	AssertFalse(State.Done[1], "a worker gone without a result failed")
	AssertContains(State.Log, "result missing")
	State := _GRP_Poll(Map("result", "7"))
	AssertContains(State.Log, "no reason given (7)")
}
Test("gestures: a failed restart is reported with its reason (gesture-restart-poll)", _GRP_Failure)

_GRP_Waits() {
	for Ports in [Map("alive", 50), Map("starting", true)] {
		State := _GRP_Poll(Ports)
		AssertEqual(1, State.Timers.Length, "looked at again later")
		AssertEqual(-TimingsGet("gestures", "worker_result_poll_ms"), State.Timers[1])
		AssertEqual(0, State.Done.Length)
		AssertEqual(0, State.Deleted.Length)
	}
}
Test("gestures: a restart still running is looked at again later (gesture-restart-poll)", _GRP_Waits)

_GRP_Stale() {
	for Ports in [Map("epoch", 2, "result", "0"), Map("pid", 0, "result", "0")] {
		State := _GRP_Poll(Ports)
		AssertEqual(0, State.Done.Length + State.Timers.Length + State.Deleted.Length,
			"a settled or older job is left alone")
	}
}
Test("gestures: a poll of an older or settled restart does nothing (gesture-restart-poll)", _GRP_Stale)
