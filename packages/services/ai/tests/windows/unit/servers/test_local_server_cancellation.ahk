; tests/unit/ai/servers/test_local_server_cancellation.ahk

; ==============================================================================
; MODULE: Local Server Cancellation Tests
; DESCRIPTION:
; Checks what a cancellation, a shutdown and a pause stop, what they keep, and what
; they report as still owed.
; The scripted ports load from test_local_server_sweep_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Cancellation And Pause =======
; =========================================
; =========================================

_LSWC_Cancel(World) {
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	World.Native.Rescan()
	AssertEqual(true, World.Call("Cancel"), "a search whose requests all ended owes nothing")
	_LSWC_AssertIdle(World)
	AssertEqual(true, World.Native.Cancel(), "nothing is owed any more")
	AssertEqual(2, World.Transport.Cancels.Length)
	AssertEqual(false, World.Native.IsCurrent(Receipt), "a cancellation retires the captured rows")
	AssertEqual(false, World.Native.Closed)
	AssertEqual(1, World.Published.Length)
	AssertEqual(true, World.Native.Rescan(), "a canceled owner searches again")
	World.Native.Cancel(true)
	AssertEqual(true, World.Native.Closed)
	AssertEqual(false, World.Native.Rescan(), "a closed owner does not")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a cancellation stops the search and its rows", _LSWC_With.Bind(_LSWC_Cancel))

; The pause of the driver counts a false answer as a step that failed.
_LSWC_PauseWhileSearching(World) {
	World.Native.Rescan()
	AssertEqual(2, World.Transport.Records.Count, "setup: two requests are running")
	AssertEqual(true, World.Native.Pause(), "a pause that ended them is complete")
	_LSWC_AssertIdle(World)
	AssertEqual(2, World.Transport.Cancels.Length, "each was ended once")
}
Test("local server sweep contract: a pause during a search is complete", _LSWC_With.Bind(_LSWC_PauseWhileSearching))

_LSWC_CancelDebts(World) {
	World.Transport.Records["other"] := Map("id", "other")
	World.Transport.Settles := false
	AssertEqual(false, World.Native.Cancel(), "a request without a job is still owed")
	World.Transport.Settles := true
	AssertEqual(true, World.Native.Cancel())
	World.Native.Rescan()
	World.Transport.Settles := false
	AssertEqual(false, World.Native.Cancel())
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual(false, World.Call("RetryPending"))
	World.Transport.Settles := true
	World.Transport.Settled := false
	AssertEqual(false, World.Native.RetryPending(), "the transport can still owe something")
	_LSWC_AssertIdle(World)
	World.Transport.Settled := true
	AssertEqual(true, World.Native.RetryPending())
}
Test("local server sweep contract: a cancellation tells what is still owed", _LSWC_With.Bind(_LSWC_CancelDebts))

; The request settles only at the second question, so its job is still held.
_LSWC_CancelHeldJob(World) {
	World.Native.Rescan()
	World.Transport.Answer(2, 200)
	World.Transport.Settles := false
	World.Arm("cancel", 2, () => World.Transport.Settles := true)
	AssertEqual(false, World.Native.Cancel(), "a held job is a debt")
	AssertEqual(1, World.Native.Jobs.Count)
	AssertEqual(0, World.Transport.Records.Count)
	AssertEqual(true, World.Native.Cancel())
}
Test("local server sweep contract: a held job is owed after its request", _LSWC_With.Bind(_LSWC_CancelHeldJob))

_LSWC_CancelTimerRefused(Verdict, World) {
	World.Native.Rescan()
	World.TimerVerdict := Verdict
	AssertEqual(false, World.Native.Cancel(), "a poll that is not stopped keeps its job")
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual("timer", World.Errors[1]["kind"])
	AssertEqual("Local server queue timer was refused.", World.Errors[1]["detail"].Message)
	AssertEqual("", World.Errors[1]["id"])
	World.TimerVerdict := true
	AssertEqual(true, World.Native.RetryPending())
}
for Verdict in [false, "1", 2]
	Test("local server sweep contract: a poll stopped with " . Type(Verdict) . " " . Verdict . " is still owed",
		_LSWC_With.Bind(_LSWC_CancelTimerRefused.Bind(Verdict)))

_LSWC_CancelWhileSending(World) {
	Seen := []
	World.Arm("probe", 1, () => Seen.Push(World.Native.Cancel()))
	World.Native.Rescan()
	AssertEqual(false, Seen[1], "a job being sent is not settled yet")
	AssertEqual(1, World.Transport.Probes.Length, "the canceled sweep goes no further")
	AssertEqual(0, World.Published.Length)
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a cancellation during the send stops the sweep", _LSWC_With.Bind(_LSWC_CancelWhileSending))

_LSWC_CancelDropsSuccessor(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	World.Native.Rescan()
	AssertEqual(false, World.Native.Cancel())
	World.Transport.Settles := true
	AssertEqual(true, World.Native.RetryPending())
	AssertEqual(2, World.Transport.Probes.Length, "the waiting sweep is canceled with the running one")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a cancellation also drops the waiting sweep", _LSWC_With.Bind(_LSWC_CancelDropsSuccessor))

_LSWC_ClosedDropsSuccessor(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	World.Native.Rescan()
	World.Change("closed")
	World.Transport.Settles := true
	World.Native.RetryPending()
	AssertEqual(0, World.Native.Jobs.Count, "a closed owner promotes no successor")
	AssertEqual(2, World.Transport.Probes.Length)
}
Test("local server sweep contract: a closed owner sends no waiting request", _LSWC_With.Bind(_LSWC_ClosedDropsSuccessor))

; Stopping a poll lets the slot change hands before it is released.
_LSWC_ReleaseOvertaken(World) {
	World.Native.PortScans := Map("beta", _LSWC_Stopped("beta", 9002))
	World.Native.Rescan()
	World.Arm("timer", 1, () => (World.Native.Cancel(), World.Native.Rescan()))
	AssertEqual(false, World.Native.Cancel(), "the slot now belongs to a newer job")
	AssertEqual(1, World.Native.Jobs.Count, "an older release cannot free it")
	AssertEqual("active", World.Native.Jobs["alpha"]["phase"])
	AssertEqual(1, World.Timers.Count)
}
Test("local server sweep contract: a release overtaken by a newer job spares it", _LSWC_With.Bind(_LSWC_ReleaseOvertaken))

_LSWC_PauseIdle(World) {
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	AssertEqual(true, World.Native.Pause())
	AssertEqual(true, World.Native.IsCurrent(Receipt, "m1"), "an idle pause keeps the rows and their models")
	AssertEqual(false, World.Native.IsStale())
}
Test("local server sweep contract: pausing an idle owner keeps its rows", _LSWC_With.Bind(_LSWC_PauseIdle))

_LSWC_PauseBusy(Kind, World) {
	World.Sweep()
	Native := World.Native
	Receipt := Native.Capture("alpha")
	switch Kind {
		case "job": Native.Jobs["alpha"] := Map("id", "alpha", "phase", "active", "busy", false, "timer", (*) => 0, "successor", 0, "settle", 0)
		case "request": World.Transport.Records["alpha"] := Map("id", "alpha")
		case "search": Native.Controller.Active := true
		case "setup": Native.RescanBusy := true
		case "queued": Native.QueuedRescan := Map()
		case "scan": Native.ScanWaiters := []
		case "closed": Native.Closed := true
	}
	AssertEqual(true, Native.Pause())
	AssertEqual(0, Native.Views.Count, "work in flight is canceled with its rows")
	AssertEqual(false, Native.Controller.IsSweeping())
	AssertEqual(Kind == "closed", Native.Closed)
	AssertEqual(0, World.Transport.Records.Count)
}
for Kind in ["job", "request", "search", "setup", "queued", "scan", "closed"]
	Test("local server sweep contract: pausing with a " . Kind . " in flight cancels it", _LSWC_With.Bind(_LSWC_PauseBusy.Bind(Kind)))

_LSWC_PauseTwoJobs(World) {
	World.Native.Rescan()
	World.Native.Pause()
	_LSWC_AssertIdle(World)
	AssertEqual(2, World.Transport.Cancels.Length)
}
Test("local server sweep contract: pausing a sweep stops every request", _LSWC_With.Bind(_LSWC_PauseTwoJobs))

_LSWC_JobMemory(World) {
	Counter := {Freed: 0}
	World.Native.Rescan()
	World.Native.Jobs["alpha"]["witness"] := _LSMC_Witness(Counter)
	World.Native.Cancel()
	World.Transport.Probes := [], World.TimerCalls := []
	AssertEqual(1, Counter.Freed, "a released job is freed with its poll")
}
Test("local server sweep contract: a released job is not kept alive by its poll", _LSWC_With.Bind(_LSWC_JobMemory))
