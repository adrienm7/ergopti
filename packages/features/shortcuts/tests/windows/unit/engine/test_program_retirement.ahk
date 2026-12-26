; tests/unit/shortcuts/engine/test_program_retirement.ahk

; ==============================================================================
; MODULE: User Program Poll and Stop Tests
; DESCRIPTION:
; The one-shot watch of running programs and the stop that retires them: each
; answer is an acknowledgment, never a hope. Handles and timers are stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

_PAS_Test(Name, Body) {
	Test("user program retirement: " . Name . " (program-retirement)", _PAA_With.Bind(_PAL_Isolated.Bind(Body)))
}

_PAS_Arming(Directory) {
	global _UserProgramPollOwner
	Period := -TimingsGet("gestures", "aux_shell_cleanup_retry_ms")
	State := _PAL_State()
	AssertEqual(true, _ProgramActions_EnsurePoll(_PAL_Port.Bind(State)))
	Owner := _UserProgramPollOwner
	AssertEqual(1, State["periods"].Length)
	AssertEqual(Period, State["periods"][1], "one shot after the registry's retry delay")
	AssertEqual(true, Owner["scheduled"])
	AssertEqual(false, Owner["active"])
	AssertEqual(false, Owner["acquiring"])
	AssertEqual(false, Owner["cancelled"])
	AssertEqual(0, A_IsCritical)
	AssertEqual(true, _ProgramActions_EnsurePoll(), "an idle owner rearms its own callback")
	AssertEqual(2, State["periods"].Length)
	Owner["active"] := true
	AssertEqual(true, _ProgramActions_EnsurePoll(), "a running poll is already watching")
	AssertEqual(2, State["periods"].Length, "and is not rearmed from inside")
	Owner["active"] := false
	for Field in ["cancelled", "acquiring"] {
		Owner[Field] := true
		AssertEqual(false, _ProgramActions_EnsurePoll(), Field)
		Owner[Field] := false
	}
	AssertEqual(2, State["periods"].Length)
	for Refusal in ["yes", 2, 0] {
		_UserProgramPollOwner := 0
		State := _PAL_State()
		State["arm"] := Refusal
		AssertEqual(false, _ProgramActions_EnsurePoll(_PAL_Port.Bind(State)), "only an exact acknowledgment arms")
		AssertEqual(Period, State["periods"][1])
		AssertEqual(0, State["periods"][2], "a doubtful timer is canceled")
		AssertEqual(0, _UserProgramPollOwner)
	}
}
_PAS_Test("the watch is armed once, on an exact acknowledgment", _PAS_Arming)

_PAS_RealTimer(Directory) {
	global _UserProgramPollOwner
	PreviousCritical := Critical("On")
	try {
		Armed := _ProgramActions_EnsurePoll()
		Stopped := _ProgramActions_StopPoll()
	} finally Critical(PreviousCritical)
	AssertEqual(true, Armed, "without a port the driver's timer arms the watch")
	AssertEqual(true, Stopped)
	AssertEqual(0, _UserProgramPollOwner)
}
_PAS_Test("the watch uses the driver's timer by default", _PAS_RealTimer)

_PAS_Period(Directory) {
	global _TimingsCache, _UserProgramPollOwner
	Saved := _TimingsCache
	try {
		for Period in [0, -5] {
			_UserProgramPollOwner := 0
			Cache := Saved.Clone()
			Section := Cache["gestures"].Clone()
			Section["aux_shell_cleanup_retry_ms"] := Period
			Cache["gestures"] := Section
			_TimingsCache := Cache
			State := _PAL_State()
			AssertEqual(false, _ProgramActions_EnsurePoll(_PAL_Port.Bind(State)), "period " . Period)
			AssertEqual(1, State["periods"].Length, "no timer is armed with it")
			AssertEqual(0, State["periods"][1])
		}
	} finally _TimingsCache := Saved
}
_PAS_Test("a period that is not positive arms nothing", _PAS_Period)

_PAS_Stopping(Directory) {
	global _UserProgramPollOwner
	AssertEqual(true, _ProgramActions_StopPoll(), "nothing to cancel")
	State := _PAL_State()
	Owner := _PAL_Watch(State)
	Stale := Map("set", _PAL_Port.Bind(State), "callback", Owner["callback"], "active", false,
		"acquiring", false, "cancelled", false, "scheduled", true)
	AssertEqual(false, _ProgramActions_StopPoll(Stale), "a retired owner acknowledges nothing")
	AssertEqual(true, Stale["cancelled"])
	AssertEqual(false, Stale["scheduled"])
	AssertEqual(Owner, _UserProgramPollOwner, "the current watch stays")
	AssertEqual(0, State["periods"][1])
	for Refusal in ["1", 2, false] {
		State["cancel"] := Refusal
		Owner["scheduled"] := true
		AssertEqual(false, _ProgramActions_StopPoll())
		AssertEqual(true, Owner["scheduled"], "an unacknowledged cancel leaves the timer owed")
		AssertEqual(Owner, _UserProgramPollOwner)
	}
	State["cancel"] := 1
	for Field in ["active", "acquiring"] {
		Owner[Field] := true
		AssertEqual(false, _ProgramActions_StopPoll(), Field)
		AssertEqual(Owner, _UserProgramPollOwner)
		Owner[Field] := false
	}
	AssertEqual(true, _ProgramActions_StopPoll())
	AssertEqual(0, _UserProgramPollOwner)
}
_PAS_Test("the watch ends only on an acknowledged cancel", _PAS_Stopping)

_PAS_Admitted() {
	_PAA_Arrange(_PAA_Kinds()[1])
	return _ProgramActions_Snapshot("gesture__tap_3")
}

_PAS_PollRetiresTheOverdue(Directory) {
	global _UserProgramEntries, _UserProgramPollOwner
	Snapshot := _PAS_Admitted()
	Timeout := TimingsGet("gestures", "aux_shell_timeout_ms")
	State := _PAL_State()
	Owner := _PAL_Watch(State)
	Keep := _PAL_Entry("gesture__tap_3", 1, Snapshot)
	Keep["started"] := A_TickCount - Timeout + 5000
	Canceled := _PAL_Entry("keyboard__a", 1, Snapshot)
	Canceled["cancelled"] := true
	Overdue := _PAL_Entry("keyboard__b", 1, Snapshot)
	Overdue["started"] := A_TickCount - Timeout
	Unadmitted := Snapshot.Clone()
	Unadmitted["generation"] -= 1
	Foreign := _PAL_Entry("keyboard__c", 1, Unadmitted)
	AssertEqual(true, ProgramActions_Poll(Owner))
	AssertEqual(1, _UserProgramEntries.Count, "only the admitted program inside its time remains")
	AssertEqual(Keep, _UserProgramEntries["gesture__tap_3"])
	AssertEqual(0, Keep["handle"].Calls)
	for Entry in [Canceled, Overdue, Foreign]
		AssertEqual(1, Entry["handle"].Calls)
	AssertEqual(false, Owner["active"])
	AssertEqual(1, State["periods"].Length, "the survivor is watched again")
	Assert(State["periods"][1] < 0)
	AssertEqual(true, Owner["scheduled"])
	Keep["cancelled"] := true
	AssertEqual(true, ProgramActions_Poll(), "without a name the current watch polls")
	AssertEqual(0, _UserProgramEntries.Count)
	AssertEqual(0, _UserProgramPollOwner, "nothing left to watch")
}
_PAS_Test("a poll retires canceled, overdue and unadmitted programs", _PAS_PollRetiresTheOverdue)

_PAS_PollRefuses(Directory) {
	global _UserProgramEntries, _UserProgramPollOwner
	AssertEqual(false, ProgramActions_Poll(), "no watch")
	State := _PAL_State()
	Owner := _PAL_Watch(State)
	Entry := _PAL_Entry("keyboard__a")
	Entry["cancelled"] := true
	AssertEqual(false, ProgramActions_Poll(Map("active", false, "acquiring", false)), "a retired watch's late timer")
	Owner["active"] := true
	AssertEqual(false, ProgramActions_Poll(Owner), "a poll does not run inside itself")
	Owner["active"] := false
	Owner["acquiring"] := true
	AssertEqual(false, ProgramActions_Poll(Owner))
	AssertEqual(true, Owner["early"], "a timer that beat its own arming is noted")
	Owner["acquiring"] := false
	AssertEqual(0, Entry["handle"].Calls)
	Owner["scheduled"] := true
	Snapshot := _PAS_Admitted()
	Entry["cancelled"] := false
	Entry["snapshot"] := Snapshot
	Owner["cancelled"] := true
	AssertEqual(true, ProgramActions_Poll(Owner))
	AssertEqual(1, Entry["handle"].Calls, "a canceled watch retires what it held")
}
_PAS_Test("a late, nested or early timer does no work", _PAS_PollRefuses)

_PAS_LostWatchStopsAll(Directory) {
	global _UserProgramEntries, _UserProgramPollOwner, _UserProgramPaused, _UserProgramGeneration
	for Paused in [false, true] {
		_UserProgramPaused := false
		Snapshot := _PAS_Admitted()
		State := _PAL_State()
		Owner := _PAL_Watch(State)
		Entry := _PAL_Entry("gesture__tap_3", 1, Snapshot)
		State["arm"] := 0
		_UserProgramPaused := Paused
		if Paused
			Entry["cancelled"] := false
		Before := _UserProgramGeneration
		ProgramActions_Poll(Owner)
		Assert(Entry["handle"].Calls >= 1, "a program that cannot be watched is terminated")
		AssertEqual(0, _UserProgramEntries.Count)
		AssertEqual(Paused, _UserProgramPaused, "the pause posture is kept")
		if !Paused
			AssertEqual(Before + 1, _UserProgramGeneration, "outstanding captures are withdrawn")
		_UserProgramPollOwner := 0
	}
}
_PAS_Test("a watch that cannot be rearmed stops every program", _PAS_LostWatchStopsAll)

_PAS_StopAnswers(Directory) {
	global _UserProgramEntries, _UserProgramGeneration, _UserProgramPaused, _UserProgramAcquiring, _UserProgramPollOwner
	Before := _UserProgramGeneration
	AssertEqual(true, ProgramActions_Stop())
	AssertEqual(Before + 1, _UserProgramGeneration)
	AssertEqual(false, _UserProgramPaused)
	AssertEqual(true, ProgramActions_Stop(true))
	AssertEqual(true, _UserProgramPaused)
	AssertEqual(true, ProgramActions_Stop("yes"))
	AssertEqual(false, _UserProgramPaused, "only an exact true pauses")
	_UserProgramAcquiring := Map()
	AssertEqual(false, ProgramActions_Stop(), "an acquisition in flight is not yet stopped")
	_UserProgramAcquiring := 0
	State := _PAL_State()
	_PAL_Watch(State)
	State["cancel"] := 0
	AssertEqual(false, ProgramActions_Stop(), "an owed timer is not stopped")
	State["cancel"] := 1
	AssertEqual(true, ProgramActions_Stop())
	AssertEqual(0, _UserProgramPollOwner)
	State := _PAL_State()
	_PAL_Watch(State)
	Refused := _PAL_Entry("keyboard__a", 0)
	Accepted := _PAL_Entry("keyboard__b")
	AssertEqual(false, ProgramActions_Stop())
	AssertEqual(1, _UserProgramEntries.Count)
	AssertEqual(1, Accepted["handle"].Calls, "one refusal does not spare the others")
	Assert(IsObject(_UserProgramPollOwner), "the refused program stays watched")
	Refused["handle"].Receipt := 1
	AssertEqual(true, ProgramActions_Stop())
}
_PAS_Test("a stop answers true only when nothing is left", _PAS_StopAnswers)

_PAS_UserCommandsRefuse(Directory) {
	global _UserCommandEntries
	Saved := _UserCommandEntries
	Retained := Map("binding", "keyboard__command", "finished", false, "stop_cause", "", "acquiring", true,
		"completion_seen", false, "handle", 0)
	try {
		_UserCommandEntries := Map("keyboard__command", Retained)
		AssertEqual(false, ProgramActions_Stop(), "a user command that is still alive refuses the stop")
		AssertEqual("cancelled", Retained["stop_cause"])
	} finally _UserCommandEntries := Saved
}
_PAS_Test("a live user command refuses the stop", _PAS_UserCommandsRefuse)
