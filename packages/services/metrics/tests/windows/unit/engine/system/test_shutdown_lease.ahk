; tests/unit/metrics/engine/system/test_shutdown_lease.ahk

; ==============================================================================
; MODULE: Shutdown Lease Tests
; DESCRIPTION:
; What an exit takes and gives back: the lease of the shutdown, the interval that
; is still open, and the timers of a module. A refused exit leaves the driver as it
; was, and what could not be closed stays owned so the next exit closes it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

_KSL_Lease(Home) {
	Generation := Keystats.lifecycle_generation
	Previous := Critical(37)
	try {
		Keystats.initialized := false
		AssertFalse(KL_BeginShutdown(), "statistics that never started have nothing to close")
		AssertFalse(Keystats._shutting_down)
		Keystats._shutting_down := true
		AssertFalse(KL_CancelShutdown())
		AssertTrue(Keystats._shutting_down)
		Keystats._shutting_down := false, Keystats.initialized := true
		AssertEqual(Generation, Keystats.lifecycle_generation)
		AssertTrue(KL_CancelShutdown(), "no exit under way: nothing to give back")
		AssertEqual(Generation, Keystats.lifecycle_generation)
		AssertTrue(KL_BeginShutdown())
		AssertTrue(Keystats._shutting_down)
		AssertEqual(Generation + 1, Keystats.lifecycle_generation)
		AssertTrue(KL_BeginShutdown(), "the lease is taken once")
		AssertEqual(Generation + 1, Keystats.lifecycle_generation)
		AssertTrue(KL_CancelShutdown())
		AssertFalse(Keystats._shutting_down)
		AssertEqual(Generation + 2, Keystats.lifecycle_generation, "work of the refused exit is out of date")
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
}
Test("Shutdown lease: an exit takes it once and a refused one gives it back (shutdown-lease)",
	JournalHome_Run.Bind(_KSL_Lease))

; Runs Body with an open interval and the recording journal; Accept is its answer.
_KSL_WithInterval(Body, Home) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogRejectSuspend, _Stub_AppendLogHook
	Saved := [_Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogRejectSuspend, _Stub_AppendLogHook]
	_Stub_AppendLogRows := [], _Stub_AppendLogAccept := true
	_Stub_AppendLogRejectSuspend := false, _Stub_AppendLogHook := 0
	Keystats.session_app := "editor.exe"
	Owner := {active: true, name: "Recorder"}
	try Body.Call(Owner, () => _KL_StopObservedInterval(Owner, "active", "name", "screen_recording_end", "tool"), Home)
	finally {
		_Stub_AppendLogRows := Saved[1], _Stub_AppendLogAccept := Saved[2]
		_Stub_AppendLogRejectSuspend := Saved[3], _Stub_AppendLogHook := Saved[4]
	}
}

_KSL_ClosesOnce(Owner, Close, Home) {
	global _Stub_AppendLogRows
	Previous := Critical(37)
	try {
		AssertTrue(Close.Call())
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
	AssertEqual(1, _Stub_AppendLogRows.Length)
	Row := _Stub_AppendLogRows[1]
	AssertEqual("screen_recording_end", Row["type"])
	AssertEqual("editor.exe", Row["app"])
	AssertEqual("Recorder", Row["tool"])
	AssertFalse(Owner.active)
	AssertEqual("", Owner.name)
	AssertTrue(Close.Call(), "a closed interval is closed")
	AssertEqual(1, _Stub_AppendLogRows.Length, "and is written once")
}

_KSL_PrivacyDrop(Owner, Close, Home) {
	global _Stub_AppendLogAccept
	_Stub_AppendLogAccept := false
	AssertTrue(Close.Call(), "an interval the user excluded is closed without a row")
	AssertFalse(Owner.active)
	AssertEqual("", Owner.name)
}

_KSL_PausedKeepsIt(Owner, Close, Home) {
	global _Stub_AppendLogRejectSuspend, _Stub_AppendLogRows
	_Stub_AppendLogRejectSuspend := true
	AssertFalse(Close.Call())
	AssertTrue(Owner.active, "a paused driver closes it later")
	AssertEqual("Recorder", Owner.name)
	_Stub_AppendLogRejectSuspend := false
	AssertTrue(Close.Call())
	AssertEqual(1, _Stub_AppendLogRows.Length)
}

_KSL_FailureKeepsIt(Owner, Close, Home) {
	global _Stub_AppendLogHook, _Stub_AppendLogAccept
	_Stub_AppendLogAccept := false
	_Stub_AppendLogHook := (*) => _KSL_Throw("disk full")
	AssertFalse(Close.Call())
	AssertTrue(Owner.active)
	AssertEqual("Recorder", Owner.name)
	AssertEqual(1, JournalHome_Logged(Home, "Cannot close screen_recording_end interval during shutdown: disk full."))
}
_KSL_Throw(Text) {
	throw Error(Text)
}

; Another interval opened while the row was written is not this one's to close.
_KSL_SuccessorSurvives(Owner, Close, Home) {
	AssertFalse(_KL_CommitObservedIntervalClose(Owner, "active", "name", "recorder"), "names differ by case")
	AssertTrue(Owner.active)
	Owner.active := false
	AssertFalse(_KL_CommitObservedIntervalClose(Owner, "active", "name", "Recorder"), "nothing is open")
	AssertEqual("Recorder", Owner.name)
	Owner.active := true
	Previous := Critical(37)
	try {
		AssertTrue(_KL_CommitObservedIntervalClose(Owner, "active", "name", "Recorder"))
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
}

for _KSL_Name, _KSL_Body in Map("is written once", _KSL_ClosesOnce, "the user excluded leaves no row", _KSL_PrivacyDrop,
	"waits for the end of a pause", _KSL_PausedKeepsIt, "that cannot be written stays open", _KSL_FailureKeepsIt,
	"is not another one", _KSL_SuccessorSurvives)
	Test("Shutdown lease: an open interval " . _KSL_Name . " (shutdown-lease)",
		JournalHome_Run.Bind(_KSL_WithInterval.Bind(_KSL_Body)))

_KSL_Tick(*) {
}

_KSL_Fails(Kind, Reason, Callback) {
	Failure := 0
	try Callback.Call()
	catch Any as Err
		Failure := Err
	AssertTrue(Failure is Kind, Reason . ": got " . (Failure is Error ? Failure.Message : "no refusal"))
	AssertContains(Failure.Message, Reason)
}

_KSL_TimerSpecs(Home) {
	Good := (Changes := Map()) => _KSL_Spec(Changes)
	Calls := []
	Port := (Callback, Period) => Calls.Push(Period)
	Start := (Owner, Specs, Timer := Port) => KL_TimerGroupStart.Bind(Owner, Specs, Timer, "probe")
	_KSL_Fails(TypeError, "owner must be an object", Start.Call(0, [Good.Call()]))
	_KSL_Fails(TypeError, "non-empty Array", Start.Call({}, []))
	_KSL_Fails(TypeError, "non-empty Array", Start.Call({}, Map(1, 2)))
	_KSL_Fails(TypeError, "admission port must be callable", Start.Call({}, [Good.Call()], 0))
	for Name in ["property", "callback", "period"] {
		Spec := Good.Call()
		Spec.Delete(Name)
		_KSL_Fails(TypeError, "specification is incomplete", Start.Call({}, [Spec]))
	}
	_KSL_Fails(TypeError, "specification is incomplete", Start.Call({}, [[1, 2, 3]]))
	for Bad in ["", 5]
		_KSL_Fails(TypeError, "property must be a non-empty string", Start.Call({}, [Good.Call(Map("property", Bad))]))
	_KSL_Fails(ValueError, "duplicate keystats timer property: tick_fn", Start.Call({}, [Good.Call(), Good.Call()]))
	_KSL_Fails(TypeError, "callback must be callable", Start.Call({}, [Good.Call(Map("callback", 0))]))
	_KSL_Fails(ValueError, "period must be non-zero", Start.Call({}, [Good.Call(Map("period", 0))]))
	_KSL_Fails(ValueError, "period must be non-zero", Start.Call({}, [Good.Call(Map("period", "soon"))]))
	_KSL_Fails(ValueError, "period must be non-zero", Start.Call({}, [Good.Call(Map("period", "soon", "arm", false))]))
	AssertEqual(0, Calls.Length, "a refused group arms no timer")
}
_KSL_Spec(Changes) {
	Spec := Map("property", "tick_fn", "callback", _KSL_Tick, "period", 1000)
	for Name, Value in Changes
		Spec[Name] := Value
	return Spec
}
Test("Shutdown lease: an ill-formed timer group is refused before a timer is armed (shutdown-lease)",
	JournalHome_Run.Bind(_KSL_TimerSpecs))

_KSL_TimerGroup(Home) {
	Calls := [], Owner := {}
	Port := (Callback, Period) => Calls.Push([Callback, Period])
	Specs := [_KSL_Spec(Map()), _KSL_Spec(Map("property", "later_fn", "period", 0, "arm", false)),
		_KSL_Spec(Map("property", "once_fn", "period", -5, "arm", true))]
	Previous := Critical(37)
	try {
		AssertTrue(KL_TimerGroupStart(Owner, Specs, Port))
		AssertEqual(37, A_IsCritical)
		AssertEqual(2, Calls.Length, "a timer said to wait is not armed")
		AssertEqual(1000, Calls[1][2])
		AssertEqual(-5, Calls[2][2])
		for Name in ["tick_fn", "later_fn", "once_fn"]
			AssertTrue(Owner.%Name% == _KSL_Tick, Name)
		AssertFalse(KL_TimerGroupStart(Owner, [_KSL_Spec(Map())], Port), "a group starts once")
		AssertEqual(2, Calls.Length)
		_KSL_Fails(TypeError, "owner must be an object", () => KL_TimerGroupStop(0, ["tick_fn"], Port))
		_KSL_Fails(TypeError, "properties must be an Array", () => KL_TimerGroupStop(Owner, "tick_fn", Port))
		_KSL_Fails(TypeError, "cancellation port must be callable", () => KL_TimerGroupStop(Owner, ["tick_fn"], 0))
		_KSL_Fails(TypeError, "property must be a non-empty string", () => KL_TimerGroupStop(Owner, [""], Port))
		_KSL_Fails(TypeError, "property must be a non-empty string", () => KL_TimerGroupStop(Owner, [7], Port))
		AssertEqual(37, A_IsCritical)
		Owner.later_fn := 0
		AssertFalse(KL_TimerGroupStop(Owner, ["tick_fn", "later_fn", "absent_fn", "once_fn"], Port, "probe"))
		AssertEqual(4, Calls.Length, "one bad entry does not keep the others running")
		AssertEqual(0, Calls[4][2])
		AssertEqual(1, JournalHome_Logged(Home, "Cannot stop probe timer group (later_fn: owned value is not callable)"))
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
}
Test("Shutdown lease: a timer group arms and stops each timer it owns (shutdown-lease)",
	JournalHome_Run.Bind(_KSL_TimerGroup))

_KSL_TimerFailures(Home) {
	Owner := {}
	Refuse := (Callback, Period) => Period = 0 ? _KSL_Throw("still running") : _KSL_Throw("no timer left")
	_KSL_Fails(Error, "no timer left", () => KL_TimerGroupStart(Owner, [_KSL_Spec(Map())], Refuse, "probe"))
	AssertTrue(Owner.HasOwnProp("tick_fn"), "a timer that may still run stays owned")
	AssertEqual(1, JournalHome_Logged(Home, "Cannot roll back probe timer group (tick_fn: still running)"))
	AssertFalse(KL_TimerGroupStop(Owner, ["tick_fn"], Refuse, "probe"))
	AssertEqual(1, JournalHome_Logged(Home, "Cannot stop probe timer group (tick_fn: still running)"))
	AssertTrue(Owner.HasOwnProp("tick_fn"))
	AssertTrue(KL_TimerGroupStop(Owner, ["tick_fn"], (*) => 0))
	AssertFalse(Owner.HasOwnProp("tick_fn"))
}
Test("Shutdown lease: a timer that refuses to stop is reported and kept (shutdown-lease)",
	JournalHome_Run.Bind(_KSL_TimerFailures))
