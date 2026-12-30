; tests/unit/metrics/engine/system/test_system_owner_boundaries.ahk

; ==============================================================================
; MODULE: System Owner Boundary Tests
; DESCRIPTION:
; What a pause or a broken clock leaves in the record of locks and measured times,
; and a timer group whose owner lets go of a timer while it is being canceled.
; ==============================================================================

#Requires AutoHotkey v2.0

; An owner whose clock and permission the test sets, over a journal that keeps every row.
_KSOB_World() {
	World := {Tick: 0, Allowed: true, Rows: []}
	Append(Entry, Guard, Commit) {
		World.Rows.Push(Entry)
		Commit.Call()
		return 1
	}
	World.Owner := KLSystemEventOwner(() => Map("tick", World.Tick, "timestamp", "2026-01-01 10:00:00.000"),
		Append, () => World.Allowed)
	return World
}

; The end of the first lock is seen by nobody: the time until the second end is not a lock.
_KSOB_PauseForgetsTheLock() {
	World := _KSOB_World()
	World.Tick := 1000
	AssertTrue(World.Owner.Observe("lock"))
	World.Allowed := false, World.Tick := 2000
	AssertTrue(World.Owner.Observe("sleep"), "nothing waits to be written")
	AssertEqual("", World.Owner.Intervals.Kind, "a pause leaves no interval open")
	World.Allowed := true, World.Tick := 9000
	AssertTrue(World.Owner.Observe("unlock"))
	Actions := ""
	for Row in World.Rows
		Actions .= Row["action"] . " "
	AssertEqual("lock unlock ", Actions, "no time is counted across the pause")
}
Test("System owner boundaries: an edge seen during a pause closes no interval (system-owner-boundaries)",
	_KSOB_PauseForgetsTheLock)

_KSOB_BrokenClock() {
	World := _KSOB_World()
	World.Tick := 1000
	AssertTrue(World.Owner.Observe("lock"))
	Rows := World.Rows.Length
	for Tick in ["late", 1000.5, 999] {
		World.Tick := Tick, Failure := 0
		try World.Owner.RecordCompleted(Map("kind", "awake", "duration_ms", 5))
		catch ValueError as Err
			Failure := Err
		AssertTrue(IsObject(Failure), "a clock that says " . Tick . " is refused")
		AssertContains(Failure.Message, "monotonic integer clock")
	}
	AssertEqual(Rows, World.Rows.Length, "nothing is written")
	AssertEqual(0, World.Owner.Pending.Length, "nothing waits")
}
Test("System owner boundaries: a measured time needs a clock that goes forward (system-owner-boundaries)",
	_KSOB_BrokenClock)

; The timer port of an owner that lets go of the timer by itself as soon as it is canceled.
_KSOB_LettingGo(Owner, FailArm, Callback, Period) {
	if Period = 0
		Owner.DeleteProp("tick_fn")
	else if FailArm
		throw Error("no timer left")
}

_KSOB_TimerAlreadyGone() {
	Specs := [Map("property", "tick_fn", "callback", (*) => 0, "period", 1000)]
	Owner := {}, Failure := 0
	try KL_TimerGroupStart(Owner, Specs, _KSOB_LettingGo.Bind(Owner, true), "probe")
	catch Error as Err
		Failure := Err
	AssertTrue(IsObject(Failure) && Failure.Message == "no timer left", "the first failure is the one reported")
	AssertFalse(Owner.HasOwnProp("tick_fn"), "a start that failed gives nothing back to the owner")

	AssertTrue(KL_TimerGroupStart(Owner, Specs, _KSOB_LettingGo.Bind(Owner, false), "probe"))
	AssertTrue(KL_TimerGroupStop(Owner, ["tick_fn"], _KSOB_LettingGo.Bind(Owner, false), "probe"))
	AssertFalse(Owner.HasOwnProp("tick_fn"), "a stop gives nothing back to the owner")
}
Test("System owner boundaries: a timer let go during its cancellation stays gone (system-owner-boundaries)",
	_KSOB_TimerAlreadyGone)
