; tests/unit/shortcuts/engine/test_user_command_stop_outcomes.ahk

; ==============================================================================
; MODULE: User Command Poll, Retirement and Stop (Windows)
; DESCRIPTION:
; When a running command is stopped, how a refused termination is retried, what a
; reload or a pause cancels, and that a command's captures and timer are released
; exactly once.
; ==============================================================================

#Requires AutoHotkey v2.0

_A4PollCauses(World) {
	global _UserCommandEntries
	Limit := TimingsGet("gestures", "run_command_timeout_ms")
	Entry := _A4Entry()
	_UserCommandPoll(Entry)
	AssertEqual("", Entry["stop_cause"], "a young command runs on")
	AssertEqual(1, World.Timers.Length, "and is looked at again")
	AssertEqual(0, World.Terminations)
	Entry := _A4Entry("none", Map("started", A_TickCount - Limit))
	_UserCommandPoll(Entry)
	AssertEqual("timeout", Entry["stop_cause"])
	AssertTrue(Entry["finished"])
	AssertEqual(1, World.Terminations)
	AssertEqual(1, World.Notices.Length)
	Entry := _A4Entry()
	_A4Sized(Entry["out"], TimingsGet("limits", "user_action_output_bytes") + 1)
	_UserCommandPoll(Entry)
	AssertEqual("overflow", Entry["stop_cause"])
	AssertEqual(2, World.Notices.Length)
	Entry := _A4Entry("none", Map("generation", -5))
	_UserCommandPoll(Entry)
	AssertEqual("cancelled", Entry["stop_cause"])
	AssertEqual(2, World.Notices.Length, "a withdrawn command says nothing")
	Entry := _A4Entry("none", Map("stop_cause", "start_failure", "started", 0))
	_UserCommandPoll(Entry)
	AssertEqual("start_failure", Entry["stop_cause"], "a first cause is kept")
	Before := World.Terminations
	_UserCommandPoll(Entry)
	AssertEqual(Before, World.Terminations, "a released command is not polled")
	AssertEqual(1, World.Timers.Length)
	Released := _A4Entry("none", Map("finished", true, "started", 0))
	_UserCommandPoll(Released)
	AssertEqual("", Released["stop_cause"], "nor marked")
}
Test("user command: the poll stops a late, noisy or withdrawn command (user-command-stop)",
	_A4CaptureCase.Bind(_A4PollCauses))

_A4ArmPoll(World) {
	Entry := _A4Entry("none", Map("acquiring", true))
	AssertTrue(_UserCommandArmPoll(Entry) == false, "not while it is being acquired")
	Entry["acquiring"] := false
	AssertEqual("armed", _UserCommandArmPoll(Entry))
	Poll := Entry["poll"]
	_UserCommandArmPoll(Entry)
	AssertTrue(Entry["poll"] == Poll, "one timer callback per command")
	Entry["finished"] := true
	AssertTrue(_UserCommandArmPoll(Entry) == false)
	AssertTrue(_UserCommandArmPoll(Map("finished", false, "binding", "gone", "acquiring", false)) == false)
	AssertEqual(2, World.Timers.Length)
	AssertEqual(0, A_IsCritical, "the caller's criticality is restored")
}
Test("user command: the poll is armed once per retained command (user-command-stop)",
	_A4CaptureCase.Bind(_A4ArmPoll))

_A4RetireReceipts(World) {
	global _UserCommandEntries
	for Receipt in [0, 2, "1x"] {
		World.Receipt := Receipt
		Entry := _A4Entry("none", Map("stop_cause", "timeout"))
		Armed := World.Timers.Length
		AssertTrue(_UserCommandRetire(Entry) == false, "receipt " . Receipt)
		AssertFalse(Entry["finished"])
		AssertEqual(Armed + 1, World.Timers.Length, "an unacknowledged stop is retried")
	}
	AssertEqual(0, World.Notices.Length, "nothing is announced before the process is gone")
	_A4Stub(_A4CmdTerminate, (*) => _A4Raise("access denied"))
	AssertTrue(_UserCommandRetire(Entry) == false, "a termination that raises")
	_A4Unstub()
}
Test("user command: a refused termination is retried (user-command-stop)",
	_A4CaptureCase.Bind(_A4RetireReceipts))

_A4RetireStates(World) {
	global _UserCommandEntries
	AssertTrue(_UserCommandRetire(Map("finished", true, "binding", "a4")) == true)
	Entry := _A4Entry("none", Map("acquiring", true))
	AssertTrue(_UserCommandRetire(Entry) == false, "a start still in progress keeps its entry")
	AssertFalse(Entry["finished"])
	AssertEqual(0, World.Timers.Length)
	World.Receipt := 0
	Entry := _A4Entry("none", Map("completion_seen", true, "stop_cause", "timeout"))
	AssertTrue(_UserCommandRetire(Entry) == true, "a command that ended is released")
	AssertTrue(Entry["finished"])
	AssertEqual(0, World.Notices.Length)
	World.Receipt := 1
	Entry := _A4Entry()
	AssertTrue(_UserCommandRetire(Entry) == true)
	AssertEqual(0, World.Notices.Length, "no cause, no notice")
	Entry := _A4Entry("none", Map("stop_cause", "timeout", "generation", -5))
	_UserCommandRetire(Entry)
	AssertEqual(0, World.Notices.Length)
	Entry := _A4Entry("none", Map("stop_cause", "timeout"))
	Entry.Delete("handle")
	AssertTrue(_UserCommandRetire(Entry) == true, "no process was ever made")
	AssertEqual(1, World.Notices.Length)
}
Test("user command: retiring releases each command once (user-command-stop)",
	_A4CaptureCase.Bind(_A4RetireStates))

_A4DoneStates(World) {
	global _UserCommandEntries
	Gone := Map("finished", true, "binding", "a4")
	AssertTrue(_UserCommandDone(Gone, 1) == true)
	AssertEqual(1, Gone.Count - 1, "a released command is left alone")
	Entry := _A4Entry("none", Map("stop_cause", "timeout", "acquiring", true))
	_UserCommandDone(Entry, 1)
	AssertEqual(1, World.Notices.Length, "the stop's cause is reported, not the exit code")
	AssertContains(_A4LogText(World.Records), "was stopped after")
	AssertFalse(InStr(_A4LogText(World.Records), "exited with code"))
	AssertTrue(Entry["completion_seen"])
	AssertFalse(Entry["finished"], "the start that is still running releases it")
	_UserCommandDone(_A4Entry("none", Map("stop_cause", "timeout", "generation", -5)), 1)
	_UserCommandDone(_A4Entry("none", Map("generation", -5)), 1)
	AssertEqual(1, World.Notices.Length, "a withdrawn command reports nothing")
}
Test("user command: a completion reports once and only when current (user-command-stop)",
	_A4CaptureCase.Bind(_A4DoneStates))

; Withdraws the command from inside one callout of its report.
_A4ReportWithdrawnAt(Point, World) {
	Entry := _A4Entry(Point == "output" ? "copy" : "none")
	_A4Write(Entry["out"], "text")
	Stop := (*) => UserActions_StopCommands()
	if Point == "size"
		_A4Stub(_UserCommandOutputOverflows, (*) => (UserActions_StopCommands(), true))
	else if Point == "error read"
		_A4Stub(_UserCommandRead, (*) => (UserActions_StopCommands(), "boom"))
	else if Point == "success log"
		_A4Stub(LoggerSuccess, Stop)
	else
		_A4Stub(_UserCommandRead, (*) => (UserActions_StopCommands(), "text"))
	_UserCommandReport(Entry, Point == "error read" ? 2 : 0)
	AssertEqual(0, World.Notices.Length + World.Copied.Length, Point)
	AssertEqual(Point == "size" ? "cancelled" : "cancelled", Entry["stop_cause"], Point)
}
for _A4Point in ["size", "error read", "success log", "output"]
	Test("user command: withdrawn during its " . _A4Point . " (user-command-stop)",
		_A4CaptureCase.Bind(_A4ReportWithdrawnAt.Bind(_A4Point)))

_A4ReportStale(World) {
	Looked := []
	_A4Stub(_UserCommandOutputOverflows, (*) => (Looked.Push(1), false))
	_UserCommandReport(_A4Entry("none", Map("generation", -5)), 2)
	AssertEqual(0, Looked.Length + World.Records.Length, "a stale command is not looked at")
}
Test("user command: a stale command is not reported (user-command-stop)",
	_A4CaptureCase.Bind(_A4ReportStale))

_A4FinishStates(World) {
	global _UserCommandEntries
	AssertTrue(_UserCommandFinish(_A4Entry("none", Map("acquiring", true))) == false)
	AssertTrue(_UserCommandFinish(Map("finished", true, "acquiring", false)) == false)
	Entry := _A4Entry()
	_UserCommandArmPoll(Entry)
	Poll := Entry["poll"]
	AssertTrue(_UserCommandFinish(Entry) == true)
	AssertFalse(Entry.Has("poll"))
	AssertTrue(World.Timers[2][1] == Poll)
	AssertEqual(0, World.Timers[2][2], "its timer is deleted")
	AssertEqual(Entry["out"], World.Deleted[1])
	AssertEqual(Entry["err"], World.Deleted[2])
	Old := _A4Entry(), Successor := _A4Entry()
	_UserCommandFinish(Old)
	AssertTrue(_UserCommandEntries["a4"] == Successor, "a successor keeps its binding")
	AssertEqual(2, World.Timers.Length, "no timer, no deletion of one")
	Never := _A4Entry("none", Map("start_attempted", false))
	AssertTrue(_UserCommandFinish(Never) == true)
	AssertEqual(4, World.Deleted.Length)
	AssertEqual(0, World.Records.Length)
	_A4Stub(FSDelete, (*) => false)
	_UserCommandFinish(_A4Entry())
	AssertContains(_A4LogText(World.Records), "warn UserActions A capture of a run_command binding could not be deleted.")
	AssertEqual(0, A_IsCritical)
}
Test("user command: a command releases its timer and captures once (user-command-stop)",
	_A4CaptureCase.Bind(_A4FinishStates))

_A4StopAll(World) {
	global _UserCommandEntries, _UserCommandGeneration
	AssertTrue(UserActions_StopCommands() == true, "nothing to stop")
	Running := _A4Entry()
	Late := _A4Entry("none", Map("binding", "b", "stop_cause", "timeout"))
	_UserCommandEntries["a4"] := Running, _UserCommandEntries["b"] := Late
	Before := _UserCommandGeneration
	World.Receipt := 0
	AssertTrue(UserActions_StopCommands() == false, "a process still alive is reported")
	AssertEqual(Before + 1, _UserCommandGeneration)
	AssertEqual("cancelled", Running["stop_cause"])
	AssertEqual("timeout", Late["stop_cause"], "a first cause is kept")
	AssertEqual(2, World.Terminations)
	World.Receipt := 1
	AssertTrue(UserActions_StopCommands() == true)
	AssertEqual(0, _UserCommandEntries.Count)
	AssertEqual(0, World.Notices.Length)
	AssertEqual(0, A_IsCritical)
}
Test("user command: a pause cancels every running command (user-command-stop)",
	_A4CaptureCase.Bind(_A4StopAll))

; A registry that notes whether it is read without being interrupted.
class _A4Registry extends Map {
	Seen := []
	Get(Args*) {
		this.Seen.Push(A_IsCritical)
		return super.Get(Args*)
	}
	Clone() {
		this.Seen.Push(A_IsCritical)
		return super.Clone()
	}
}

; Each shared change is made without interruption, so no timer can interleave.
_A4Uninterrupted(World) {
	global _UserCommandEntries, _UserCommandGeneration
	Registry := _A4Registry()
	_UserCommandEntries := Registry
	Alone := []
	_A4Stub(TimerSetCallback, (*) => (Alone.Push(A_IsCritical), true))
	Entry := _A4Entry()
	Registry.Seen := []
	_UserCommandArmPoll(Entry)
	AssertTrue(Alone[1] != 0, "the poll is armed uninterrupted")
	Registry.Seen := []
	_UserCommandFinish(Entry)
	AssertTrue(Registry.Seen[1] != 0, "a release is uninterrupted")
	_A4Entry()
	Registry.Seen := []
	UserActions_StopCommands()
	AssertTrue(Registry.Seen[1] != 0, "a stop reads every command uninterrupted")
	_A4Stub(_UserCommandEpochCurrent, (Generation) => (Alone.Push(A_IsCritical), false))
	Alone := []
	_A4Stub(TimerSetCallback, (*) => true)
	_UserCommandStart("a4", "line", "none", _UserCommandGeneration)
	AssertTrue(Alone[1] != 0, "a start reserves its binding uninterrupted")
}
Test("user command: its shared state changes uninterrupted (user-command-stop)",
	_A4CaptureCase.Bind(_A4Uninterrupted))
