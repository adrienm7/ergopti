; tests/unit/shortcuts/engine/test_program_guards.ahk

; ==============================================================================
; MODULE: User Program Reentrancy Tests
; DESCRIPTION:
; What happens when a callback runs inside an acquisition, a poll, a stop or a
; completion report, and how a driver starts. Handles and ports are stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

_PAG_Test(Name, Body) {
	Test("user program guards: " . Name . " (program-guards)", _PAA_With.Bind(_PAL_Isolated.Bind(Body)))
}

_PAG_DuringAcquisition(Directory) {
	Program := _PAL_Program(Directory)
	Seen := []
	_PAL_ProbeSlot((Count) => Count == 1
		? (Seen.Push(ProgramActions_Run(Program.Binding), ProgramActions_Stop()), 0) : 0)
	AssertEqual(false, ProgramActions_Run(Program.Binding), "a stop during the acquisition withdraws it")
	AssertEqual(false, Seen[1], "no second program while one is being acquired")
	AssertEqual(false, Seen[2], "a stop cannot acknowledge an acquisition in flight")
	AssertFalse(FileExist(Program.Receipt))
}
_PAG_Test("an acquisition in flight refuses a second run and a stop", _PAG_DuringAcquisition)

_PAG_ForeignAcquisition(Directory) {
	global _UserProgramAcquiring
	Program := _PAL_Program(Directory)
	Successor := Map("generation", 99)
	_PAL_ProbeSlot((Count) => Count == 1 ? (_PAG_Acquire(Successor), "none") : 0)
	AssertEqual(false, ProgramActions_Run(Program.Binding))
	AssertEqual(Successor, _UserProgramAcquiring, "a run releases only its own acquisition")
}
_PAG_Acquire(Value) {
	global _UserProgramAcquiring
	_UserProgramAcquiring := Value
}
_PAG_Test("a run releases only its own acquisition", _PAG_ForeignAcquisition)

; A handle that reports the watch's state, or runs a step, while it terminates.
class _PAG_Handle {
	__New(Step) {
		this.Step := Step
		this.Calls := 0
	}
	terminate() {
		this.Calls += 1
		return this.Step.Call()
	}
}

_PAG_DuringPoll(Directory) {
	global _UserProgramPollOwner, _UserProgramGeneration, _UserProgramEntries
	State := _PAL_State()
	Owner := _PAL_Watch(State)
	Owner["scheduled"] := true
	Seen := []
	Entry := _PAL_Entry("keyboard__a")
	Entry["cancelled"] := true
	Entry["handle"] := _PAG_Handle(() => (Seen.Push(Owner["active"], Owner["scheduled"],
		ProgramActions_Poll(Owner), _ProgramActions_StopPoll()), 1))
	Before := _UserProgramGeneration
	AssertEqual(true, ProgramActions_Poll(Owner))
	AssertEqual(1, Entry["handle"].Calls, "a nested timer retires nothing again")
	AssertEqual(true, !!Seen[1], "the running poll is marked")
	AssertEqual(false, !!Seen[2], "its one-shot timer is spent")
	AssertEqual(false, Seen[3], "a poll does not run inside itself")
	AssertEqual(false, Seen[4], "a running poll cannot be acknowledged as stopped")
	AssertEqual(0, _UserProgramPollOwner, "the empty watch ends after the poll")
	AssertEqual(Before, _UserProgramGeneration, "retiring the last program withdraws nothing else")
}
_PAG_Test("a poll is not reentered and ends quietly when empty", _PAG_DuringPoll)

_PAG_CompletionDuringStop(Directory) {
	global _UserProgramEntries
	Entry := _PAL_Entry("keyboard__a")
	Entry["handle"] := _PAG_Handle(() => (_UserProgramEntries.Delete("keyboard__a"), 0))
	AssertEqual(false, ProgramActions_Stop(), "a refused termination is never an acknowledged stop")
}
_PAG_Test("a stop answers false when a termination refuses", _PAG_CompletionDuringStop)

_PAG_StopArmsTheWatch(Directory) {
	global _UserProgramPollOwner
	PreviousCritical := Critical("On")
	try {
		Entry := _PAL_Entry("keyboard__a", 0)
		Answer := ProgramActions_Stop()
		Watch := _UserProgramPollOwner
		Armed := IsObject(Watch) && Watch["scheduled"]
		Entry["handle"].Receipt := 1
		Final := ProgramActions_Stop()
	} finally Critical(PreviousCritical)
	AssertEqual(false, Answer)
	AssertTrue(Armed, "a refused program is retried by a scheduled watch")
	AssertEqual(true, Final)
}
_PAG_Test("a refused stop arms the watch that retries it", _PAG_StopArmsTheWatch)

_PAG_SuccessorDuringReport(Directory) {
	global _UserProgramEntries, _LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Program := _PAL_Program(Directory)
	Entry := _PAL_Entry(Program.Binding, 1, _ProgramActions_Snapshot(Program.Binding))
	Successor := Map("binding", Program.Binding)
	Saved := [_LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED]
	try {
		LoggerSetTestSink((Line) => InStr(Line, "[UserProgram]", true)
			? (_UserProgramEntries[Program.Binding] := Successor) : 0)
		_LOGGER_ERROR_ENABLED := true
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		AssertEqual(true, _ProgramActions_Done(Entry, 5))
	} finally _LOGGER_TEST_SINK := Saved[1], _LOGGER_ERROR_ENABLED := Saved[2]
	AssertEqual(Successor, _UserProgramEntries[Program.Binding], "the report's successor keeps its place")
	_UserProgramEntries.Delete(Program.Binding)
}
_PAG_Test("an entry replaced during the report is left alone", _PAG_SuccessorDuringReport)

_PAG_UnreadableAdmission(Directory) {
	Program := _PAL_Program(Directory)
	Snapshot := _ProgramActions_Snapshot(Program.Binding)
	AssertEqual(false, _ProgramActions_Admitted(Map()), "an incomplete capture refuses without raising")
	_PAL_ProbeSlot((*) => _PPS_Raise())
	AssertEqual(false, _ProgramActions_Admitted(Snapshot), "an unreadable slot refuses without raising")
	Message := ""
	try _ProgramActions_BeforeAdopt(Snapshot)
	catch Error as Err
		Message := Err.Message
	AssertContains(Message, "admission changed")
}
_PAG_Test("an admission that cannot be read is refused", _PAG_UnreadableAdmission)

_PAG_ShortestPeriod(Directory) {
	global _TimingsCache, _UserProgramPollOwner
	Saved := _TimingsCache
	try {
		Cache := Saved.Clone()
		Section := Cache["gestures"].Clone()
		Section["aux_shell_cleanup_retry_ms"] := 1
		Cache["gestures"] := Section
		_TimingsCache := Cache
		State := _PAL_State()
		AssertEqual(true, _ProgramActions_EnsurePoll(_PAL_Port.Bind(State)), "one millisecond is a period")
		AssertEqual(-1, State["periods"][1])
	} finally _TimingsCache := Saved
}
_PAG_Test("the shortest positive period is accepted", _PAG_ShortestPeriod)

_PAG_RunStampsItsStart(Directory) {
	global _UserProgramEntries
	Program := _PAL_Program(Directory)
	Before := A_TickCount
	AssertEqual(true, ProgramActions_Run(Program.Binding))
	Entry := _UserProgramEntries[Program.Binding]
	Assert(Entry["started"] >= Before && Entry["started"] <= A_TickCount, "the run's age is measured from its start")
	_RPA_WaitSettled()
}
_PAG_Test("a run records when it started", _PAG_RunStampsItsStart)

; A freshly loaded driver, in a child that holds only this module.
_PAG_FreshDriver(Directory) {
	global _DriverDir
	Owner := _DriverProductionFileForSymbol("ProgramActions_Run", _DriverDir)
	Script := Directory . "\fresh.ahk"
	FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n#Include " . Owner . "`n"
		. "ExitApp(_UserProgramPaused == false && _UserProgramEntries.Count == 0 && _UserProgramGeneration == 0 ? 7 : 1)`n",
		Script, "UTF-8")
	AssertEqual(7, RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"'),
		"a starting driver admits programs and owns none")
}
_PAG_Test("a starting driver is not paused", _PAG_FreshDriver)
