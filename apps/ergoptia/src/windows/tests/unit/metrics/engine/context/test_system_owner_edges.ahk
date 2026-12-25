; tests/unit/metrics/engine/context/test_system_owner_edges.ahk

; ==============================================================================
; MODULE: System Event Owner Edge Tests
; DESCRIPTION:
; Lock, sleep and keep-awake records through a pause, a broken clock and a journal
; that answers badly: each measured time is written once, or kept with its reason.
; ==============================================================================

#Requires AutoHotkey v2.0

; An owner over a clock and a journal the test drives.
_KSOE_World() {
	World := {Tick: 0, Stamp: "2026-01-01 10:00:00.000", Allowed: true, Answer: 1, Commits: true, Rows: [], Frame: 0,
		Asks: 0, DenyFrom: 0}
	World.Owner := KLSystemEventOwner(_KSOE_Clock.Bind(World), _KSOE_Append.Bind(World), _KSOE_Allowed.Bind(World))
	return World
}
_KSOE_Clock(World) {
	return World.Frame ? World.Frame : Map("tick", World.Tick, "timestamp", World.Stamp)
}
_KSOE_Allowed(World) {
	World.Asks += 1
	return World.Allowed && (!World.DenyFrom || World.Asks < World.DenyFrom)
}
_KSOE_Append(World, Entry, Guard, Commit) {
	if World.Commits {
		World.Rows.Push(Entry)
		Commit.Call()
	}
	return World.Answer
}
_KSOE_At(World, Tick) {
	World.Tick := Tick
	return World
}
_KSOE_Refuses(Kind, Reason, Callback) {
	Failure := 0
	try Callback.Call()
	catch Any as Err
		Failure := Err
	AssertTrue(Failure is Kind, Reason . ": got " . (Failure is Error ? Failure.Message : "no refusal"))
	AssertContains(Failure.Message, Reason)
}

_KSOE_Make(Ports*) => KLSystemEventOwner(Ports*)

_KSOE_Ports() {
	Fine := (*) => true
	for Ports in [[0, Fine, Fine], [Fine, 0, Fine], [Fine, Fine, 0]]
		_KSOE_Refuses(TypeError, "requires callable clock", _KSOE_Make.Bind(Ports*))
	World := _KSOE_World()
	for Frame in [[], Map("tick", 1), Map("timestamp", "t")] {
		World.Frame := Frame
		_KSOE_Refuses(TypeError, "must return tick and timestamp", () => World.Owner.Observe("lock"))
	}
	for Stamp in ["", 5] {
		World.Frame := Map("tick", 1, "timestamp", Stamp)
		_KSOE_Refuses(ValueError, "nonempty string", () => World.Owner.Observe("lock"))
	}
	AssertEqual(0, World.Rows.Length)
	AssertFalse(World.Owner.Intervals.Locked, "a refused edge changes nothing")
	for Bad in [0, Map("kind", "awake"), Map("duration_ms", 4)]
		_KSOE_Refuses(TypeError, "needs its kind and duration_ms", World.Owner.RecordCompleted.Bind(World.Owner, Bad))
}
Test("system owner: a broken clock or port is refused, not guessed (system-owner-edges)", _KSOE_Ports)

_KSOE_Rows() {
	World := _KSOE_World()
	AssertTrue(_KSOE_At(World, 10).Owner.Observe("lock"))
	Previous := Critical(37)
	try {
		AssertTrue(_KSOE_At(World, 25).Owner.Observe("unlock"))
		AssertEqual(37, A_IsCritical)
		AssertTrue(World.Owner.RecordCompleted(Map("kind", "awake", "duration_ms", 9)))
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
	AssertEqual(4, World.Rows.Length)
	for Index, Action in ["lock", "unlock", "passive_period", "passive_period"] {
		AssertEqual("system_event", World.Rows[Index]["type"])
		AssertEqual(Action, World.Rows[Index]["action"])
		AssertEqual(World.Stamp, World.Rows[Index]["timestamp"])
	}
	AssertFalse(World.Rows[1].Has("kind"), "an edge measures nothing")
	AssertEqual("lock", World.Rows[3]["kind"])
	AssertEqual(15, World.Rows[3]["duration_ms"])
	AssertEqual("awake", World.Rows[4]["kind"])
	AssertEqual(9, World.Rows[4]["duration_ms"])
	AssertEqual("", World.Owner.LastFailure)
}
Test("system owner: an edge and a finished time are written with their day (system-owner-edges)", _KSOE_Rows)

_KSOE_Paused() {
	World := _KSOE_World()
	World.Owner.Observe("lock")
	World.Allowed := false
	AssertTrue(_KSOE_At(World, 40).Owner.Observe("unlock"), "a pause leaves nothing to write")
	AssertEqual(1, World.Rows.Length)
	AssertFalse(World.Owner.RecordCompleted(Map("kind", "awake", "duration_ms", 9)))
	AssertEqual("collection-paused", World.Owner.LastFailure)
	AssertFalse(World.Owner.Observe("lock"), "a record still waits")
	AssertEqual(1, World.Owner.Pending.Length)
	World.Allowed := true
	AssertTrue(World.Owner.Drain())
	AssertEqual("", World.Owner.LastFailure)
	AssertEqual(2, World.Rows.Length)
	AssertEqual(9, World.Rows[2]["duration_ms"], "what ended before the pause is kept")
	AssertTrue(_KSOE_At(World, 90).Owner.Observe("unlock"))
	AssertEqual(3, World.Rows.Length, "a lock hidden by the pause has no length")
	World.Allowed := false
	AssertTrue(World.Owner.Drain())
	AssertEqual("", World.Owner.LastFailure)
}
Test("system owner: a pause hides what happens in it and keeps what ended before (system-owner-edges)", _KSOE_Paused)

; The pause can also begin between two records of one delivery.
_KSOE_PausedMidway() {
	World := _KSOE_World()
	World.Owner.Enqueue("lock", Map(), World.Stamp), World.Owner.Enqueue("unlock", Map(), World.Stamp)
	Generation := World.Owner.Intervals.Generation
	; Asked on entry, before the record, for its admission and for its commit.
	World.DenyFrom := 5
	AssertFalse(World.Owner.Drain())
	AssertEqual("collection-paused", World.Owner.LastFailure)
	AssertEqual(1, World.Rows.Length)
	AssertEqual(1, World.Owner.Pending.Length)
	AssertEqual(Generation + 1, World.Owner.Intervals.Generation)
	World.DenyFrom := 0
	AssertTrue(World.Owner.Drain())
	AssertEqual("unlock", World.Rows[2]["action"])
	World := _KSOE_World()
	World.Owner.Enqueue("lock", Map(), World.Stamp)
	World.DenyFrom := 3
	AssertFalse(World.Owner.Drain())
	AssertEqual("publication-invalidated", World.Owner.LastFailure)
	AssertFalse(World.Owner.Draining, "the next delivery can run")
	AssertEqual(1, World.Owner.Pending.Length)
}
Test("system owner: a pause between two records keeps the second (system-owner-edges)", _KSOE_PausedMidway)

_KSOE_Answers() {
	for Case_ in [[2, false, "publication-invalidated", 1], [0, false, "", 0], [0, true, "append-contract", 0],
		[2, true, "append-contract", 0], [1, false, "append-contract", 1], [3, false, "append-contract", 1],
		["1", false, "append-contract", 1], ["", true, "append-contract", 0]] {
		World := _KSOE_World()
		World.Answer := Case_[1], World.Commits := Case_[2]
		Delivered := World.Owner.Observe("lock")
		Name := "answer <" . Case_[1] . "> committed " . Case_[2]
		AssertEqual(Case_[3], World.Owner.LastFailure, Name)
		AssertEqual(Case_[3] = "", Delivered, Name)
		AssertEqual(Case_[4], World.Owner.Pending.Length, Name)
		World.Answer := 1, World.Commits := true
		AssertTrue(World.Owner.Drain(), Name)
		AssertEqual(Case_[2] ? 1 : Case_[4], World.Rows.Length, Name . ": never written twice")
	}
}
Test("system owner: each answer of the journal keeps or ends one record (system-owner-edges)", _KSOE_Answers)

_KSOE_Stop() {
	World := _KSOE_World()
	World.Owner.Observe("lock")
	World.Allowed := false
	Previous := Critical(37)
	try {
		AssertTrue(_KSOE_At(World, 50).Owner.Stop())
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
	AssertEqual(1, World.Rows.Length, "the time of a pause is not measured at the exit")
	AssertTrue(World.Owner.Stopping && World.Owner.Stopped)
	_KSOE_Refuses(Error, "cannot observe transitions", () => World.Owner.Observe("lock"))
	_KSOE_Refuses(Error, "cannot record a measurement",
		() => World.Owner.RecordCompleted(Map("kind", "awake", "duration_ms", 1)))
	World := _KSOE_World()
	AssertTrue(World.Owner.Stop(), "nothing open: nothing to write")
	AssertEqual(0, World.Rows.Length)
	World := _KSOE_World()
	World.Owner.Observe("sleep")
	World.Answer := 2, World.Commits := false
	AssertFalse(_KSOE_At(World, 7).Owner.Stop())
	AssertTrue(World.Owner.Stopping)
	AssertFalse(World.Owner.Stopped)
	_KSOE_Refuses(Error, "cannot observe transitions", () => World.Owner.Observe("wake"))
	World.Answer := 1, World.Commits := true
	AssertTrue(_KSOE_At(World, 99).Owner.Stop())
	AssertEqual(7, World.Rows[2]["duration_ms"], "the length is the one of the first stop")
}
Test("system owner: the exit closes an open time once (system-owner-edges)", _KSOE_Stop)

_KSOE_Generations() {
	World := _KSOE_World(), Owner := World.Owner
	Owner.Enqueue("lock", Map("a", 1), "t")
	Record := Owner.Pending[1], Generation := Owner.Intervals.Generation
	AssertEqual(1, Record["entry"]["a"])
	AssertFalse(Record["committed"])
	AssertTrue(Owner.IsCurrent(Record, Generation))
	AssertFalse(Owner.IsCurrent(Record, Generation + 1))
	AssertFalse(Owner.IsCurrent(Map(), Generation))
	_KSOE_Refuses(Error, "invalidated system event cannot commit", () => Owner.Commit(Record, Generation + 1))
	AssertFalse(Record["committed"])
	Owner.RemoveHead(Map())
	AssertEqual(1, Owner.Pending.Length, "only the head itself leaves")
	Previous := Critical(37)
	try {
		Owner.Pause()
		AssertEqual(1, Owner.Pending.Length, "a pause forgets no finished record")
		AssertEqual(Generation + 1, Owner.Intervals.Generation)
		Owner.Reset()
		AssertEqual(0, Owner.Pending.Length)
		AssertEqual(Generation + 2, Owner.Intervals.Generation)
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
	AssertFalse(Owner.IsCurrent(Record, Generation + 2))
	Owner.Stopped := true, Owner.Pending := [Record]
	AssertFalse(Owner.IsCurrent(Record, Generation + 2), "a stopped owner writes nothing")
}
Test("system owner: a record belongs to one owner state (system-owner-edges)", _KSOE_Generations)
