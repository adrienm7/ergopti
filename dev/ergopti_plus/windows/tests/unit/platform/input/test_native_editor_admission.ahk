; tests/unit/platform/input/test_native_editor_admission.ahk

; ==============================================================================
; MODULE: Native Editor Admission And Settlement
; DESCRIPTION:
; What the native editor owner refuses, what it asks of its native port and what
; each terminal answer tells the caller. The port records calls; no window
; message, keyboard input or clipboard access happens.
; ==============================================================================

#Requires AutoHotkey v2.0

; A recorded port and request. State fields steer the answers of the port.
_NEA_State() {
	State := {Trace: [], Phase: 1, Callbacks: 0, Ok: -1, Message: "", Scheduled: 0,
		BeginStatus: 0, DecideStatus: 0, CloseStatus: 0, Current: true, Owner: 0}
	Port := Map("focus", () => Map("hwnd", 11, "control", 12, "pid", 13),
		"begin", (Owner) => (State.Owner := Owner, State.Trace.Push("begin"), State.BeginStatus),
		"poll", (Token) => Map("phase", State.Phase, "os_error", 1460),
		"decide", (Token, Commit) => (State.Trace.Push("decide:" . Commit), State.DecideStatus),
		"close", (Token) => (State.Trace.Push("close"), State.CloseStatus),
		"schedule", (Fn) => (State.Scheduled := Fn))
	State.Port := Port
	State.Opts := Map("native_port", Port, "admission", () => State.Current,
		"commit_failure", (Message) => (State.Trace.Push("recover:" . Message), 0))
	State.Done := (Ok, Message) => (State.Callbacks += 1, State.Ok := Ok, State.Message := Message)
	return State
}

; Runs Body with an idle native owner, unsuspended, and restores both.
_NEA_Isolate(Body) {
	global _TEXT_NATIVE_OWNER, _TEXT_NATIVE_SERIAL
	AssertFalse(IsObject(_TEXT_NATIVE_OWNER), "the case requires an idle native owner")
	Saved := {Serial: _TEXT_NATIVE_SERIAL, Suspended: A_IsSuspended}
	try {
		Suspend(false)
		Body.Call()
	} finally {
		_TEXT_NATIVE_OWNER := 0
		_TEXT_NATIVE_SERIAL := Saved.Serial
		Suspend(Saved.Suspended)
	}
}

_NEA_Queue(State, Text := "new") {
	return _TextSenderQueueNative(Text, State.Opts, State.Done)
}

_NEA_PortContract() {
	global _TextSenderNativeTestPort
	Saved := _TextSenderNativeTestPort
	try {
		_TextSenderNativeTestPort := 0
		Default := _TextSenderNativePort(Map())
		AssertTrue(Default["focus"] == _TextSenderNativeFocus)
		AssertTrue(Default["begin"] == _TextSenderNativeBegin)
		AssertTrue(Default["poll"] == _TextSenderNativePollReceipt)
		AssertTrue(Default["decide"] == _TextSenderNativeDecide)
		AssertTrue(Default["close"] == _TextSenderNativeClose)
		AssertTrue(Default["schedule"] == _TextSenderNativeSchedule)
		Shared := _NEA_State().Port
		_TextSenderNativeTestPort := Shared
		AssertTrue(_TextSenderNativePort(Map()) == Shared)
		Own := _NEA_State().Port
		AssertTrue(_TextSenderNativePort(Map("native_port", Own)) == Own, "the request's port wins")
		for Name in ["focus", "begin", "poll", "decide", "close", "schedule"] {
			Broken := Own.Clone()
			Broken.Delete(Name)
			Thrown := 0
			try _TextSenderNativePort(Map("native_port", Broken))
			catch as Err
				Thrown := Err
			AssertEqual("TypeError", Type(Thrown), "a port without " . Name . " is refused")
			AssertContains(Thrown.Message, Name)
		}
	} finally _TextSenderNativeTestPort := Saved
}
Test("native editor: a port must offer every operation (native-editor-admission)", _NEA_PortContract)

_NEA_QueueRefusals() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER, _TEXT_NATIVE_SERIAL
		Serial := _TEXT_NATIVE_SERIAL
		for Refusal in [{Text: 5, Extra: Map(), Needle: "literal Unicode"},
				{Text: "a", Extra: Map("deleted_text", 4), Needle: "literal Unicode"},
				{Text: "a", Extra: Map("deleted_text", "xy", "erase_before", 1), Needle: "exact deleted text"},
				{Text: "a", Extra: Map("deleted_text", "x"), Needle: "no erasure owner"}] {
			State := _NEA_State()
			for Key, Value in Refusal.Extra
				State.Opts[Key] := Value
			AssertEqual(0, _NEA_Queue(State, Refusal.Text))
			AssertEqual(1, State.Callbacks)
			AssertEqual(0, State.Ok)
			AssertContains(State.Message, Refusal.Needle)
			AssertFalse(IsObject(_TEXT_NATIVE_OWNER))
			AssertEqual(0, State.Scheduled)
		}
		AssertEqual(Serial, _TEXT_NATIVE_SERIAL, "a refused request spends no token")
	}
}
Test("native editor: malformed requests are refused before ownership (native-editor-admission)", _NEA_QueueRefusals)

_NEA_QueueOwnsOneImmutableRequest() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER, _TEXT_NATIVE_SERIAL
		Serial := _TEXT_NATIVE_SERIAL
		State := _NEA_State()
		AssertEqual(1, _NEA_Queue(State))
		Owner := _TEXT_NATIVE_OWNER
		AssertEqual(Serial + 1, Owner.Token)
		AssertEqual(12, Owner.Focus["control"])
		State.Opts["deleted_text"] := "changed by the caller"
		AssertFalse(Owner.Opts.Has("deleted_text"), "the queued options are a private copy")
		Other := _NEA_State()
		AssertEqual(0, _NEA_Queue(Other))
		AssertContains(Other.Message, "another native editor output is pending")
		AssertTrue(_TEXT_NATIVE_OWNER == Owner)
		AssertEqual(0, State.Callbacks)
		_TEXT_NATIVE_OWNER := 0
		_TextSenderPollNative(Owner)
		AssertEqual(0, Owner.Started, "the wake of a retired owner starts nothing")
		AssertEqual("", _TSCS_Join(State.Trace))
	}
}
Test("native editor: one private request owns the worker (native-editor-admission)", _NEA_QueueOwnsOneImmutableRequest)

_NEA_StartRefusals() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		for Outcome in ["suspended", "rejected", "rejected-after-prepare", "begin-status"] {
			State := _NEA_State()
			Checks := {Count: 0}
			if Outcome == "rejected"
				State.Current := false
			if Outcome == "rejected-after-prepare"
				State.Opts["atomic_prepare"] := (*) => (State.Current := false, 1)
			if Outcome == "begin-status"
				State.BeginStatus := 7
			AssertEqual(1, _NEA_Queue(State))
			if Outcome == "suspended"
				Suspend(true)
			State.Scheduled.Call()
			Suspend(false)
			AssertEqual(1, State.Callbacks, Outcome)
			AssertEqual(0, State.Ok, Outcome)
			AssertEqual(Outcome == "suspended" ? "driver suspended before native editor output"
				: Outcome == "begin-status" ? "native editor begin failed with status 7"
				: "output admission rejected", State.Message)
			AssertEqual(Outcome == "begin-status" ? "begin" : "", _TSCS_Join(State.Trace),
				"a worker that never started is neither closed nor recovered: " . Outcome)
			AssertFalse(IsObject(_TEXT_NATIVE_OWNER))
		}
	}
}
Test("native editor: a refused start launches and recovers nothing (native-editor-admission)", _NEA_StartRefusals)

_NEA_PhaseProtocol() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		_NEA_Queue(State)
		for Phase in [1, 3, 2, 2, 3] {
			State.Phase := Phase
			State.Scheduled := 0
			_TextSenderPollNative(_TEXT_NATIVE_OWNER)
			AssertTrue(IsObject(State.Scheduled), "a pending phase polls again: " . Phase)
		}
		AssertEqual("begin|decide:1", _TSCS_Join(State.Trace), "one decision, at the ready phase only")
		AssertEqual(0, State.Callbacks)
		State.Phase := 5
		State.Scheduled.Call()
		AssertEqual("native editor precondition refused; Win32 1460", State.Message)
		AssertEqual(0, State.Ok)
		AssertEqual("begin|decide:1|close", _TSCS_Join(State.Trace), "a refusal recovers nothing")
	}
}
Test("native editor: each phase has one answer (native-editor-admission)", _NEA_PhaseProtocol)

_NEA_SuspendedAtReadyCancels() {
	_NEA_Isolate(_Body)
	_Body() {
		State := _NEA_State()
		_NEA_Queue(State)
		State.Scheduled.Call()
		Suspend(true)
		State.Phase := 2
		State.Scheduled.Call()
		Suspend(false)
		State.Phase := 5
		State.Scheduled.Call()
		AssertEqual("begin|decide:0|close", _TSCS_Join(State.Trace))
		AssertEqual("driver suspended before native editor mutation", State.Message)
		AssertEqual(0, State.Ok)
	}
}
Test("native editor: a pause at the ready phase cancels the mutation (native-editor-admission)", _NEA_SuspendedAtReadyCancels)

_NEA_Faults() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		for Fault in [{Phase: 0, Decide: 0, Close: 0, Message: "native editor returned an invalid phase"},
				{Phase: 7, Decide: 0, Close: 0, Message: "native editor returned an invalid phase"},
				{Phase: 2, Decide: 9, Close: 0, Message: "native editor decision failed with status 9"},
				{Phase: 4, Decide: 0, Close: 3, Message: "native editor close failed with status 3"}] {
			State := _NEA_State()
			State.DecideStatus := Fault.Decide
			State.CloseStatus := Fault.Close
			_NEA_Queue(State)
			Owner := _TEXT_NATIVE_OWNER
			State.Phase := Fault.Phase
			State.Scheduled.Call()
			AssertEqual(1, State.Callbacks, Fault.Message)
			AssertEqual(Fault.Message, State.Message)
			AssertEqual(1, Owner.Faulted)
			AssertTrue(_TEXT_NATIVE_OWNER == Owner, "a live worker keeps its owner")
			State.CloseStatus := 0
			State.Scheduled.Call()
			AssertFalse(IsObject(_TEXT_NATIVE_OWNER))
			AssertEqual(1, State.Callbacks, "retirement does not answer twice")
		}
	}
}
Test("native editor: protocol violations fault the owner (native-editor-admission)", _NEA_Faults)

_NEA_DrainReportsOnceAndPersists() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		State.CloseStatus := 3
		_NEA_Queue(State)
		Owner := _TEXT_NATIVE_OWNER
		State.Phase := 4
		State.Scheduled.Call()
		for Index in [1, 2, 3] {
			State.Scheduled := 0
			_TextSenderPollNative(Owner)
			AssertTrue(IsObject(State.Scheduled), "an unclosed worker is polled again")
			AssertEqual(1, Owner.ServiceReported)
			AssertEqual(0, Owner.Done)
			AssertTrue(_TEXT_NATIVE_OWNER == Owner)
		}
		State.CloseStatus := 0
		State.Scheduled := 0
		_TextSenderPollNative(Owner)
		AssertEqual(1, Owner.Done)
		AssertEqual(0, State.Scheduled, "a settled owner polls no more")
		Recoveries := 0
		for Entry in State.Trace
			Recoveries += InStr(Entry, "recover:") == 1
		AssertEqual(2, Recoveries, "a late effect is invalidated again")
	}
}
Test("native editor: an unclosable worker is retried until it exits (native-editor-admission)", _NEA_DrainReportsOnceAndPersists)

_NEA_FinishAnswers() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		_NEA_Queue(State)
		Owner := _TEXT_NATIVE_OWNER
		Successor := {Token: 0}
		_TEXT_NATIVE_OWNER := Successor
		_TextSenderFinishNative(Owner, 6, 31)
		AssertTrue(_TEXT_NATIVE_OWNER == Successor, "a finish releases only its own owner")
		AssertEqual("native editor effect is indeterminate; Win32 31", State.Message)
		AssertEqual("recover:native editor effect is indeterminate; Win32 31", _TSCS_Join(State.Trace))
		_TextSenderFinishNative(Owner, 6, 31)
		AssertEqual(1, State.Callbacks)
		AssertEqual(1, State.Trace.Length, "a duplicate finish recovers nothing")
		_TEXT_NATIVE_OWNER := 0
		for Outcome in ["verified", "late-admission", "explicit-failure", "bad-recovery"] {
			Trial := _NEA_State()
			_NEA_Queue(Trial)
			Owner := _TEXT_NATIVE_OWNER
			if Outcome == "late-admission"
				Trial.Current := false
			if Outcome == "bad-recovery"
				Owner.Opts["commit_failure"] := "not callable"
			_TextSenderFinishNative(Owner, Outcome == "bad-recovery" ? 6 : Outcome == "explicit-failure" ? 5 : 4,
				0, Outcome == "explicit-failure" ? "stated reason" : "")
			AssertEqual(1, Trial.Callbacks)
			AssertEqual(Outcome == "verified", Trial.Ok, Outcome)
			Expected := Map("verified", "", "late-admission", "native editor output completed after its admission changed",
				"explicit-failure", "stated reason",
				"bad-recovery", "native editor settlement failed: native editor recovery must be callable")
			AssertEqual(Expected[Outcome], Trial.Message)
			AssertEqual(Outcome == "late-admission" ? "recover:" . Expected[Outcome] : "", _TSCS_Join(Trial.Trace))
		}
	}
}
Test("native editor: each terminal answer is stated once (native-editor-admission)", _NEA_FinishAnswers)

_NEA_PreparationFailureIsReported() {
	_NEA_Isolate(_Body)
	_Body() {
		State := _NEA_State()
		State.Opts["atomic_prepare"] := (*) => _Throw()
		State.Opts["atomic_journal"] := (Token) => (State.Trace.Push("journal"), true)
		_NEA_Queue(State)
		State.Scheduled.Call()
		State.Phase := 4
		State.Scheduled.Call()
		AssertEqual(1, State.Ok, "the verified effect stays acknowledged")
		AssertEqual("output emitted but journal preparation failed: no journal", State.Message)
		AssertEqual("begin|close", _TSCS_Join(State.Trace), "an unprepared journal is not written")
		_Throw() {
			throw Error("no journal")
		}
	}
}
Test("native editor: a failed preparation reaches the completion (native-editor-admission)", _NEA_PreparationFailureIsReported)

_NEA_RecoveryBoundary() {
	Seen := {Recovery: 0, Finalizer: -1, Message: ""}
	PreviousCritical := Critical("Off")
	try {
		_TextSenderNativeRecover({Opts: Map("commit_failure", _Recover)}, "why")
		AssertEqual("why", Seen.Message)
		AssertTrue(Seen.Recovery != 0, "mirrors are invalidated under Critical")
		AssertEqual(0, Seen.Finalizer, "presentation runs outside Critical")
		AssertEqual(0, A_IsCritical)
	} finally Critical(PreviousCritical)
	_Recover(Message) {
		Seen.Message := Message
		Seen.Recovery := A_IsCritical
		return () => Seen.Finalizer := A_IsCritical
	}
}
Test("native editor: recovery is atomic and its finalizer is not (native-editor-admission)", _NEA_RecoveryBoundary)

_NEA_ScheduleIsOneShot() {
	global TEXT_NATIVE_POLL_MS
	Seen := {Count: 0}
	Fn := () => Seen.Count += 1
	PreviousCritical := Critical("Off")
	try {
		_TextSenderNativeSchedule(Fn)
		AssertEqual(0, Seen.Count, "the poll is deferred")
		Sleep(TEXT_NATIVE_POLL_MS * 20)
		AssertEqual(1, Seen.Count)
	} finally {
		SetTimer(Fn, 0)
		Critical(PreviousCritical)
	}
}
Test("native editor: a poll is scheduled once (native-editor-admission)", _NEA_ScheduleIsOneShot)
