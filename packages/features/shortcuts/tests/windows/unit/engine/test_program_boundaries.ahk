; tests/unit/shortcuts/engine/test_program_boundaries.ahk

; ==============================================================================
; MODULE: User Program Boundary Tests
; DESCRIPTION:
; The exact edges of the program owner: the instant a run's time is up, what an
; unsupported binding reads, a section or a mark left behind by a callback, and
; a start that raises.
; ==============================================================================

#Requires AutoHotkey v2.0

_PAB_Test(Name, Body) {
	Test("user program boundaries: " . Name . " (program-boundaries)", _PAA_With.Bind(_PAL_Isolated.Bind(Body)))
}

; An entry whose start is exactly the timeout before the instant it is read.
class _PAB_DueNow extends Map {
	Timeout := 0
	__Item[Key] {
		get => Key == "started" ? A_TickCount - this.Timeout : super[Key]
		set => super[Key] := value
	}
}

; The tick can advance between the two reads, so the edge is met over attempts.
_PAB_ExactDeadline(Directory) {
	global _UserProgramEntries, _UserProgramPollOwner
	_PAA_Arrange(_PAA_Kinds()[1])
	Snapshot := _ProgramActions_Snapshot("gesture__tap_3")
	Retired := false
	State := _PAL_State()
	loop 50 {
		Owner := _PAL_Watch(State)
		Entry := _PAB_DueNow()
		Entry.Timeout := TimingsGet("gestures", "aux_shell_timeout_ms")
		for Key, Value in Map("binding", "gesture__tap_3", "cancelled", false, "handle", _PAL_Handle(1),
			"snapshot", Snapshot)
			Entry[Key] := Value
		_UserProgramEntries["gesture__tap_3"] := Entry
		PreviousCritical := Critical("On")
		ProgramActions_Poll(Owner)
		Critical(PreviousCritical)
		Retired := !_UserProgramEntries.Has("gesture__tap_3")
		if Retired
			break
		_UserProgramEntries.Delete("gesture__tap_3")
		_ProgramActions_StopPoll()
	}
	Assert(Retired, "a program is retired at the very instant its time is up")
}
_PAB_Test("a run ends at its timeout, not after it", _PAB_ExactDeadline)

class _PAB_Watched extends Map {
	Asked := 0
	Has(Key) {
		this.Asked += 1
		return super.Has(Key)
	}
}

_PAB_UnsupportedReadsNothing(Directory) {
	global GestureActionParameters
	Table := _PAB_Watched()
	GestureActionParameters := Table
	AssertEqual(false, _ProgramActions_Snapshot("other__tap_3"))
	AssertEqual(0, Table.Asked, "no parameter is read for a binding that cannot run a program")
}
_PAB_Test("an unsupported binding reads no parameter", _PAB_UnsupportedReadsNothing)

_PAB_EarlyMarkCleared(Directory) {
	global _UserProgramPollOwner
	State := _PAL_State()
	Owner := _PAL_Watch(State)
	Owner["early"] := true
	AssertEqual(true, _ProgramActions_EnsurePoll(), "a mark left on an idle owner does not refuse its next timer")
	AssertEqual(false, Owner["early"])
}
_PAB_Test("an earlier early timer does not refuse the next one", _PAB_EarlyMarkCleared)

_PAB_Hold() {
	Critical("On")
	return "none"
}

_PAB_SectionSurvives(Directory) {
	Program := _PAL_Program(Directory)
	_PAL_ProbeSlot((*) => _PAB_Hold())
	PreviousCritical := Critical("Off")
	Answer := ProgramActions_Run(Program.Binding)
	Held := A_IsCritical
	Critical(PreviousCritical)
	AssertEqual(false, Answer)
	Assert(Held, "a run never ends a section a callback opened")
}
_PAB_Test("a section opened during the capture stays open", _PAB_SectionSurvives)

; The native task registry, raising as a task is first filed: start() is then
; left with a suspended child and raises to its caller.
class _PAB_Registry extends Map {
	Armed := true
	__Item[Key] {
		get => super[Key]
		set {
			super[Key] := value
			if this.Armed {
				this.Armed := false
				throw Error("registry refused")
			}
		}
	}
}

_PAB_RaisingStart(Directory) {
	global _UserProgramEntries, _SR_TreeOwnedTasks
	Program := _PAL_Program(Directory)
	Saved := _SR_TreeOwnedTasks
	Registry := _PAB_Registry()
	for Key, Value in Saved
		Registry.Set(Key, Value)
	try {
		_SR_TreeOwnedTasks := Registry
		Answer := ProgramActions_Run(Program.Binding)
		Armed := Registry.Armed
	} finally {
		for Key, Value in Registry
			if !Saved.Has(Key)
				Saved.Set(Key, Value)
		_SR_TreeOwnedTasks := Saved
	}
	AssertEqual(false, Armed, "SETUP: the start raised")
	AssertEqual(false, Answer, "a start that raises is not a started program")
	AssertEqual(0, _UserProgramEntries.Count, "and its suspended child is retired")
	AssertFalse(FileExist(Program.Receipt))
}
_PAB_Test("a start that raises is a refusal", _PAB_RaisingStart)
