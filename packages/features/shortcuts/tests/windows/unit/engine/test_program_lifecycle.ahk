; tests/unit/shortcuts/engine/test_program_lifecycle.ahk

; ==============================================================================
; MODULE: User Program Lifecycle Tests
; DESCRIPTION:
; A program runs only while admitted, at most one at a time, and its owner is
; retired on completion, timeout, refusal or stop. Running cases start a private
; script of this runtime; the others use stand-in handles and timer ports.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body over no program, no acquisition and no poll, then restores them.
_PAL_Isolated(Body, Directory) {
	global _UserProgramEntries, _UserProgramAcquiring, _UserProgramPollOwner
	AssertEqual(0, _UserProgramEntries.Count, "SETUP: no program is borrowed")
	Saved := [_UserProgramEntries, _UserProgramAcquiring, _UserProgramPollOwner]
	PreviousCritical := Critical("Off")
	try {
		_UserProgramEntries := Map(), _UserProgramAcquiring := 0, _UserProgramPollOwner := 0
		Body.Call(Directory)
	} finally {
		Suspend(false)
		_UserProgramAcquiring := 0
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !ProgramActions_Stop(true) && A_TickCount < Deadline
			_UserProgramPollOwner := 0
		_UserProgramEntries := Saved[1], _UserProgramAcquiring := Saved[2], _UserProgramPollOwner := Saved[3]
		Critical(PreviousCritical)
	}
}

_PAL_Test(Name, Body) {
	Test("user program lifecycle: " . Name . " (program-lifecycle)", _PAA_With.Bind(_PAL_Isolated.Bind(Body)))
}

; Stores a program that writes "ran" to Directory\receipt, or one that stays.
_PAL_Program(Directory, Body := 'FileAppend("ran", A_Args[1])', Executable := A_AhkPath) {
	Script := Directory . "\program.ahk", Receipt := Directory . "\receipt"
	if FileExist(Script)
		FileDelete(Script)
	FileAppend("#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n" . Body . "`n", Script, "UTF-8")
	Scalar := '{"version":1,"executable":' . JsonStringLiteral(Executable) . ',"arguments":['
		. JsonStringLiteral(Script) . ',' . JsonStringLiteral(Receipt) . ']}'
	Kind := _PAA_Kinds()[1]
	_PAA_Assign(Kind, "run_program")
	_PAA_Parameters(Kind, Scalar)
	_PAA_Write(Kind, "run_program", Scalar)
	return {Binding: Kind.Binding, Receipt: Receipt, Kind: Kind}
}

; An assignment table that runs a step at each read of a slot.
class _PAL_Probe extends Map {
	Reads := 0
	Step := 0
	Get(Key, Default := "") {
		this.Reads += 1
		Value := super.Get(Key, Default)
		if IsObject(this.Step) {
			Answer := this.Step.Call(this.Reads)
			if Answer is String
				Value := Answer
		}
		return Value
	}
}

_PAL_ProbeSlot(Step) {
	global GestureAssignments
	Probe := _PAL_Probe()
	Probe["tap_3"] := "run_program"
	Probe.Step := Step
	GestureAssignments := Probe
	return Probe
}

_PAL_RunsOnce(Directory) {
	global _UserProgramEntries, _UserProgramAcquiring, _UserProgramPollOwner
	Program := _PAL_Program(Directory)
	AssertEqual(true, ProgramActions_Run(Program.Binding))
	AssertEqual(1, _UserProgramEntries.Count)
	AssertEqual(Program.Binding, _UserProgramEntries[Program.Binding]["binding"])
	AssertEqual(false, _UserProgramEntries[Program.Binding]["cancelled"])
	Assert(IsObject(_UserProgramPollOwner), "a running program is watched")
	AssertEqual(0, _UserProgramAcquiring, "the acquisition is released")
	AssertEqual(false, ProgramActions_Run(Program.Binding), "one program at a time")
	_RPA_WaitSettled()
	AssertEqual("ran", FileRead(Program.Receipt))
	AssertEqual(0, A_IsCritical, "a run leaves the thread interruptible")
}
_PAL_Test("an admitted program runs once and is retired", _PAL_RunsOnce)

_PAL_BusyOwnerRefuses(Directory) {
	global _UserProgramEntries, _UserProgramAcquiring, _UserProgramPollOwner
	Program := _PAL_Program(Directory)
	Held := Map("generation", 1)
	_UserProgramAcquiring := Held
	AssertEqual(false, ProgramActions_Run(Program.Binding), "another acquisition is in flight")
	AssertEqual(Held, _UserProgramAcquiring, "and is left to its owner")
	_UserProgramAcquiring := 0
	_UserProgramPollOwner := Map("set", (*) => 1, "callback", 0, "active", false, "acquiring", false)
	AssertEqual(false, ProgramActions_Run(Program.Binding), "a timer is still owed")
	_UserProgramPollOwner := 0
	_UserProgramEntries["keyboard__x"] := Map("binding", "keyboard__x", "handle", _PAL_Handle(1), "cancelled", false)
	AssertEqual(false, ProgramActions_Run(Program.Binding), "a program is still owned")
	AssertEqual(1, _UserProgramEntries.Count)
	_UserProgramEntries.Delete("keyboard__x")
	AssertFalse(FileExist(Program.Receipt))
}
_PAL_Test("an owed acquisition, timer or program refuses another", _PAL_BusyOwnerRefuses)

_PAL_AssertRefused(Program) {
	global _UserProgramEntries, _UserProgramAcquiring, _UserProgramPollOwner
	AssertEqual(false, ProgramActions_Run(Program.Binding))
	AssertEqual(0, _UserProgramEntries.Count, "nothing is left running")
	AssertEqual(0, _UserProgramAcquiring)
	AssertFalse(FileExist(Program.Receipt), "the program never ran")
}

_PAL_RefusedCapture(Directory) {
	global ConfigurationFile, _UserProgramPollOwner
	Program := _PAL_Program(Directory)
	_PAA_Assign(Program.Kind, "none")
	_PAL_AssertRefused(Program)
	_PAA_Assign(Program.Kind, "run_program")
	Saved := ConfigurationFile
	ConfigurationFile := Directory . "\absent.toml"
	_PAL_AssertRefused(Program)
	ConfigurationFile := Saved
	Reads := _PAL_ProbeSlot((Count) => Count == 1 ? (ProgramActions_Stop(), 0) : 0)
	_PAL_AssertRefused(Program)
	AssertEqual(1, Reads.Reads, "a stop during the capture ends the request there")
	_PAL_ProbeSlot((Count) => Count >= 2 ? "none" : 0)
	_PAL_AssertRefused(Program)
}
_PAL_Test("a refused or overtaken capture starts nothing", _PAL_RefusedCapture)

_PAL_LostAfterStart(Directory) {
	global _UserProgramPollOwner
	Program := _PAL_Program(Directory, "Sleep(30000)`n" . 'FileAppend("ran", A_Args[1])')
	Reads := _PAL_ProbeSlot((Count) => Count >= 3 ? "none" : 0)
	_PAL_AssertRefused(Program)
	AssertEqual(3, Reads.Reads, "SETUP: admission was asked at capture, before and after the start")
	AssertEqual(0, _UserProgramPollOwner, "the watch of a retired program ends")
}
_PAL_Test("a program that loses its admission at start is terminated", _PAL_LostAfterStart)

_PAL_StartRefusals(Directory) {
	global _UserProgramPollOwner
	_PAL_AssertRefused(_PAL_Program(Directory, , Directory . "\missing.exe"))
	AssertEqual(0, _UserProgramPollOwner)
	Program := _PAL_Program(Directory)
	Watch := Map("set", (*) => 1, "callback", 0, "active", false, "acquiring", false, "cancelled", true,
		"scheduled", false, "early", false)
	_PAL_ProbeSlot((Count) => Count == 1 ? (_PAL_SetOwner(Watch), 0) : 0)
	_PAL_AssertRefused(Program)
	_UserProgramPollOwner := 0
	_PAL_ProbeSlot((Count) => Count == 1 ? (_PAL_SetOwner(Map("set", 0, "callback", 0)), 0) : 0)
	_PAL_AssertRefused(Program)
	_UserProgramPollOwner := 0
}
_PAL_SetOwner(Owner) {
	global _UserProgramPollOwner
	_UserProgramPollOwner := Owner
}
_PAL_Test("a refused start or watch leaves nothing running", _PAL_StartRefusals)

; A handle whose termination answers its receipt, or raises it.
class _PAL_Handle {
	__New(Receipt) {
		this.Receipt := Receipt
		this.Calls := 0
	}
	terminate() {
		this.Calls += 1
		if this.Receipt is Error
			throw this.Receipt
		return this.Receipt
	}
}

_PAL_Entry(Binding, Receipt := 1, Snapshot := 0) {
	global _UserProgramEntries
	Entry := Map("binding", Binding, "cancelled", false, "handle", _PAL_Handle(Receipt),
		"snapshot", Snapshot, "started", A_TickCount)
	_UserProgramEntries[Binding] := Entry
	return Entry
}

; A timer port that records its periods; Answers maps "arm" and "cancel".
_PAL_Port(State, Callback, Period) {
	State["periods"].Push(Period)
	return State[Period == 0 ? "cancel" : "arm"]
}

_PAL_Watch(State) {
	global _UserProgramPollOwner
	AssertEqual(true, _ProgramActions_EnsurePoll(_PAL_Port.Bind(State)))
	State["periods"] := []
	return _UserProgramPollOwner
}

_PAL_State() => Map("periods", [], "arm", 1, "cancel", 1)

_PAL_Retirement(Directory) {
	global _UserProgramEntries, _UserProgramPollOwner
	State := _PAL_State()
	Owner := _PAL_Watch(State)
	Other := _PAL_Entry("keyboard__other")
	for Receipt in [false, "1", 0, 2, Error("refused")] {
		Entry := _PAL_Entry("keyboard__a", Receipt)
		AssertEqual(false, _ProgramActions_Retire(Entry), "only an exact acknowledgment retires")
		AssertEqual(true, Entry["cancelled"])
		AssertEqual(Entry, _UserProgramEntries["keyboard__a"], "the refused handle stays owned")
	}
	Entry := _PAL_Entry("keyboard__a")
	AssertEqual(true, _ProgramActions_Retire(Entry))
	AssertFalse(_UserProgramEntries.Has("keyboard__a"))
	AssertEqual(Owner, _UserProgramPollOwner, "the watch stays while a program is owned")
	Stale := Map("binding", "keyboard__other", "handle", _PAL_Handle(1), "cancelled", false)
	AssertEqual(true, _ProgramActions_Retire(Stale))
	AssertEqual(Other, _UserProgramEntries["keyboard__other"], "a successor's entry is not dropped")
	AssertEqual(true, _ProgramActions_Retire(Other))
	AssertEqual(0, _UserProgramPollOwner, "the last retirement ends the watch")
}
_PAL_Test("a program is dropped only on its own acknowledged termination", _PAL_Retirement)

_PAL_Lines(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := [_LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED]
	Lines := []
	try {
		LoggerSetTestSink((Line) => InStr(Line, "[UserProgram]", true) ? Lines.Push(Line) : 0)
		_LOGGER_ERROR_ENABLED := true
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		Body.Call()
	} finally _LOGGER_TEST_SINK := Saved[1], _LOGGER_ERROR_ENABLED := Saved[2]
	return Lines
}

_PAL_Completion(Snapshot, Code?) {
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	Entry := _PAL_Entry(Snapshot["binding"], 1, Snapshot)
	return _PAL_Lines(() => AssertEqual(true, _ProgramActions_Done(Entry, Code?)))
}

_PAL_ExitStatus(Directory) {
	global _UserProgramEntries
	Program := _PAL_Program(Directory)
	Snapshot := _ProgramActions_Snapshot(Program.Binding)
	AssertEqual(0, _PAL_Completion(Snapshot, 0).Length, "success is silent")
	AssertFalse(_UserProgramEntries.Has(Program.Binding))
	for Code in [1, 0xFFFFFFFF] {
		Lines := _PAL_Completion(Snapshot, Code)
		AssertEqual(1, Lines.Length)
		AssertContains(Lines[1], "exited with status " . Code . ".")
	}
	for Code in [-1, 0x100000000, "3"] {
		Lines := _PAL_Completion(Snapshot, Code)
		AssertEqual(1, Lines.Length, Code . "")
		AssertContains(Lines[1], "invalid exit status")
	}
	Lines := _PAL_Completion(Snapshot)
	AssertEqual(1, Lines.Length, "a missing status is invalid")
	AssertContains(Lines[1], "invalid exit status")
}
_PAL_Test("a completion reports only a failed or unreadable status", _PAL_ExitStatus)

; Moves one thing the completion depends on, from inside its admission check.
_PAL_Alter(Change, Entry, Successor, Count) {
	global _UserProgramEntries, _UserProgramGeneration, _UserProgramPaused
	if Change == "cancel"
		Entry["cancelled"] := true
	else if Change == "pause"
		_UserProgramPaused := true
	else if Change == "suspend"
		Suspend(true)
	else if Change == "stop"
		_UserProgramGeneration += 1
	else
		_UserProgramEntries[Successor["binding"]] := Successor
	return 0
}

_PAL_Overtaken(Directory) {
	global _UserProgramEntries, _UserProgramGeneration, _UserProgramPaused, _UserProgramPollOwner
	Program := _PAL_Program(Directory)
	Snapshot := _ProgramActions_Snapshot(Program.Binding)
	Binding := Program.Binding
	for Change in ["cancel", "pause", "suspend", "stop", "replace"] {
		State := _PAL_State()
		_PAL_Watch(State)
		Entry := _PAL_Entry(Binding, 1, Snapshot)
		Successor := Map("binding", Binding)
		Reads := _PAL_ProbeSlot(_PAL_Alter.Bind(Change, Entry, Successor))
		Lines := _PAL_Lines(() => AssertEqual(true, _ProgramActions_Done(Entry, 9)))
		Suspend(false)
		_UserProgramPaused := false
		AssertEqual(0, Lines.Length, "a completion overtaken while it was checked stays silent: " . Change)
		AssertEqual(1, Reads.Reads, "SETUP: the change landed during the admission check: " . Change)
		if Change == "replace" {
			AssertEqual(Successor, _UserProgramEntries[Binding], "the successor keeps its place")
			_UserProgramEntries.Delete(Binding)
		} else {
			AssertFalse(_UserProgramEntries.Has(Binding), Change)
			AssertEqual(0, _UserProgramPollOwner, "the last completion ends the watch")
		}
		_UserProgramPollOwner := 0
		_UserProgramGeneration := Snapshot["generation"]
	}
}
_PAL_Test("a completion overtaken during its check reports nothing", _PAL_Overtaken)

_PAL_DoneOwnership(Directory) {
	global _UserProgramEntries, _UserProgramPollOwner
	Program := _PAL_Program(Directory)
	Snapshot := _ProgramActions_Snapshot(Program.Binding)
	Reads := _PAL_ProbeSlot(0)
	Stale := Map("binding", Program.Binding, "snapshot", Snapshot, "cancelled", false)
	AssertEqual(true, _ProgramActions_Done(Stale, 1))
	AssertEqual(0, Reads.Reads, "a completion nobody owns reads nothing")
	Entry := _PAL_Entry(Program.Binding, 1, Snapshot)
	Entry["cancelled"] := true
	AssertEqual(true, _ProgramActions_Done(Entry, 1))
	AssertEqual(0, Reads.Reads, "a canceled completion checks no admission")
	State := _PAL_State()
	Owner := _PAL_Watch(State)
	Other := _PAL_Entry("keyboard__other")
	Entry := _PAL_Entry(Program.Binding, 1, Snapshot)
	AssertEqual(true, _ProgramActions_Done(Entry, 0))
	AssertEqual(Owner, _UserProgramPollOwner, "another program keeps the watch")
	Broken := Map("binding", "keyboard__broken")
	_UserProgramEntries["keyboard__broken"] := Broken
	AssertEqual(false, _ProgramActions_Done(Broken, 0), "an unreadable entry is not acknowledged")
	_UserProgramEntries.Delete("keyboard__broken")
}
_PAL_Test("a completion retires only the entry it owns", _PAL_DoneOwnership)
