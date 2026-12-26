; tests/unit/ai/servers/managed/test_runtime_owner_edges.ahk

; ==============================================================================
; MODULE: Owned Runtime Edges (Windows)
; DESCRIPTION:
; The runtime owner when another thread acts between two of its steps, what a
; retired record still holds, and what each of its questions asks. The recording
; ports are those of test_ollama_runtime_captures.ahk.
;
; ROOT CAUSE ENCODED:
; A task that ends while its start returns was held for ever; a retired record
; that keeps its callbacks holds the search that started it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Hooks =======
; ========================
; ========================

; Runs Action once, right after the next write of Key in Target.
_LROE_AfterWrite(Target, Key, Action) {
	Native := Map.Prototype.GetOwnPropDesc("__Item")
	Target.DefineProp("__Item", {Get: Native.Get, Set: _LROE_Write.Bind(Native.Set, Key, Action)})
}
_LROE_Write(Write, Wanted, Action, Target, Value, Key) {
	Write.Call(Target, Value, Key)
	if Key != Wanted
		return
	Target.DeleteProp("__Item")
	Action.Call()
}

_LROE_With(Body, *) {
	W := _LORO_World()
	try {
		AssertEqual(true, W.Run())
		W.Take()
		Body.Call(W)
	} finally W.Close()
}





; ============================
; ============================
; ======= 2/ The Start =======
; ============================
; ============================

_LROE_CapturedTarget() {
	W := _LORO_World()
	try {
		W.At("authorize", () => W.Target["port"] := 9)
		AssertEqual(true, W.Run())
		Text := _LORO_Join(W.Arguments, " ")
		AssertContains(Text, "-Port 23456 ", "the port asked for is the one that was allowed")
	} finally W.Close()
}
Test("owned runtime edges: a target changed by its caller changes no launch", _LROE_CapturedTarget)

; The process ends after its start was accepted, before the start returns.
_LROE_EndsWhileStarting() {
	W := _LORO_World()
	try {
		W.At("start", () => _LROE_AfterWrite(W.Owner.Record, "accepted", () => W.Done.Call(3, "", "")))
		AssertEqual(true, W.Run(), "it did start")
		AssertEqual(1, W.Counts.Get("exit", 0), "its end is told")
		AssertEqual(1, W.Counts.Get("retire", 0), "its files are released once")
		AssertEqual(false, W.Owner.HasOwner(), "and nothing is held")
	} finally W.Close()
}
Test("owned runtime edges: a process that ends while it starts is released", _LROE_EndsWhileStarting)

_LROE_Adopted(W) {
	Record := W.Owner.Record, Record["task"] := 0
	AssertEqual(true, W.Owner._AdoptConstruction(Record, W.Task))
	AssertTrue(Record["task"] == W.Task)
}
Test("owned runtime edges: an adopted task is acknowledged", _LROE_With.Bind(_LROE_Adopted))





; ===============================
; ===============================
; ======= 3/ The Question =======
; ===============================
; ===============================

; The authority is asked only about a runtime that may still answer.
_LROE_NotAsked(W) {
	Owner := W.Owner, Record := Owner.Record
	for Key in ["cancelled", "terminal"] {
		Record[Key] := true
		AssertEqual(false, Owner._Current(Record), Key)
		Record[Key] := false
	}
	AssertEqual(false, Owner._Current(Record.Clone()), "another record")
	Suspend(true)
	try AssertEqual(false, Owner._Current(Record), "a paused application")
	finally Suspend(false)
	AssertEqual("", W.Take(), "none of them reaches the source")
	AssertEqual(true, Owner._Current(Record))
	AssertEqual("current", W.Take())
}
Test("owned runtime edges: the source is not asked about an ended runtime", _LROE_With.Bind(_LROE_NotAsked))

; What another thread does while the process says its number.
_LROE_ReadyOvertaken(Label, Change, W) {
	Record := W.Owner.Record
	W.At("pid", Change.Bind(W, Record))
	AssertEqual(false, W.Owner.ObserveReady(), Label)
	AssertEqual(0, W.Counts.Get("ready", 0), Label . " tells no one")
	AssertFalse(Record.Has("process_receipt"), Label . " keeps no receipt")
	Record["cancelled"] := false, Record["terminal"] := false, Record["ready"] := false
	Record["task"] := W.Task, W.Owner.Record := Record
}
for Row in [["another record", (W, Record) => W.Owner.Record := Record.Clone()],
	["another task", (W, Record) => Record["task"] := W.Task.Clone()],
	["a cancelled runtime", (W, Record) => Record["cancelled"] := true],
	["an ended runtime", (W, Record) => Record["terminal"] := true],
	["a runtime already ready", (W, Record) => Record["ready"] := true]]
	Test("owned runtime edges: " . Row[1] . " is not made ready", _LROE_With.Bind(_LROE_ReadyOvertaken.Bind(Row*)))

_LROE_ReadyOnce(W) {
	AssertEqual(true, W.Owner.ObserveReady())
	AssertEqual(0, W.Owner.Record["on_ready"], "the observer is let go once told")
}
Test("owned runtime edges: a ready runtime keeps no observer of it", _LROE_With.Bind(_LROE_ReadyOnce))





; ==========================
; ==========================
; ======= 4/ The End =======
; ==========================
; ==========================

_LROE_StopKeepsNothing(W) {
	Record := W.Owner.Record, Levels := []
	W.StopAnswer := false
	AssertEqual(false, W.Owner.Stop())
	AssertEqual(0, Record["on_exit"], "a runtime told to stop tells no exit")
	AssertEqual(0, Record["on_ready"], "nor that it is ready")
	W.StopAnswer := true
	_LSOE_WatchKeys(Record, "task", Levels)
	AssertEqual(true, W.Owner.Stop())
	_LSOE_AssertAtomic(Levels, 1, "the stopped task")
}
Test("owned runtime edges: a stop lets its observers go at once", _LROE_With.Bind(_LROE_StopKeepsNothing))

; A record that is not the owner's is never stopped in its name.
_LROE_ForeignStop(W) {
	Foreign := W.Owner.Record.Clone()
	AssertEqual(false, W.Owner._CancelRecord(Foreign))
	AssertEqual("", W.Take(), "its task is not ended")
	AssertEqual(false, Foreign["cancelled"])
}
Test("owned runtime edges: a foreign record is not stopped", _LROE_With.Bind(_LROE_ForeignStop))

_LROE_EndKeepsNothing(W) {
	W.RetireAnswer := false
	W.Done.Call(1, "", "")
	AssertEqual(true, W.Owner.HasOwner(), "its files are still owed")
	AssertEqual(0, W.Owner.Record["on_exit"], "its observer is not")
}
Test("owned runtime edges: an ended runtime keeps no observer", _LROE_With.Bind(_LROE_EndKeepsNothing))

; The runtime is replaced right after its source answered, before its end is told.
_LROE_EndOvertaken(W) {
	Record := W.Owner.Record
	W.Owner.DefineProp("_Current", {Call: _Overtaken})
	try W.Done.Call(1, "", "")
	finally W.Owner.DeleteProp("_Current")
	AssertEqual(0, W.Counts.Get("exit", 0), "an end that is no longer its own is not told")
	AssertEqual(false, Record["terminal"], "nor written")
	W.Owner.Record := Record
	_Overtaken(Self, Asked) {
		Self.Record := Asked.Clone()
		return true
	}
}
Test("owned runtime edges: the end of a replaced runtime is not told", _LROE_With.Bind(_LROE_EndOvertaken))





; ============================
; ============================
; ======= 5/ The Files =======
; ============================
; ============================

; Files are released for the owner's own record, once its task has ended.
_LROE_NotReleased(W) {
	Owner := W.Owner, Record := Owner.Record, Task := Record["task"]
	AssertEqual(false, Owner._Release(Record), "a live task")
	Record["task"] := 0
	for Key in ["building", "retirement_busy"] {
		Record[Key] := true
		AssertEqual(false, Owner._Release(Record), Key)
		Record[Key] := false
	}
	AssertEqual(false, Owner._Release(Record.Clone()), "another record")
	AssertEqual("", W.Take(), "nothing is released")
	Record["retirement_acked"] := true
	AssertEqual(true, Owner._Release(Record), "files already released are not released again")
	AssertEqual("", W.Take())
	AssertEqual(false, Owner.HasOwner())
}
Test("owned runtime edges: files are released once, after the task", _LROE_With.Bind(_LROE_NotReleased))

; Another thread takes the record while its files are released.
_LROE_ReleaseOvertaken(Label, Change, W) {
	Owner := W.Owner, Record := Owner.Record
	Record["task"] := 0
	W.At("retire", Change.Bind(W, Record))
	AssertEqual(false, Owner._Release(Record), Label)
	AssertEqual(true, Owner.HasOwner(), Label . " stays")
	Record["building"] := false, Record["task"] := 0, Owner.Record := Record
	AssertEqual(true, Owner._Release(Record), Label . " is let go afterwards")
	AssertEqual(1, W.Counts["retire"], "its files were already released")
}
for Row in [["another record", (W, Record) => W.Owner.Record := Record.Clone()],
	["a runtime being built", (W, Record) => Record["building"] := true],
	["a runtime with a task", (W, Record) => Record["task"] := W.Task]]
	Test("owned runtime edges: " . Row[1] . " is not let go with the released files", _LROE_With.Bind(_LROE_ReleaseOvertaken.Bind(Row*)))





; ==============================
; ==============================
; ======= 6/ The Callers =======
; ==============================
; ==============================

; What the receiver held is freed after the owner's short lock, not inside it.
_LROE_FreedOutside(Owner) {
	Levels := [], Kept := {}
	Kept.DefineProp("__Delete", {Call: (*) => Levels.Push(A_IsCritical)})
	AssertEqual(true, Owner.RetireCallbacks(&Kept))
	AssertEqual(1, Levels.Length, "the older value is freed")
	AssertEqual(0, Levels[1], "where the keyboard may still be read")
}
Test("owned runtime edges: a replaced receiver is freed outside the lock", () => _LROE_FreedOutside(_LORO_World().Owner))

_LROE_MachineRefused() {
	Message := "", What := ""
	_AAG_WithFn(DllCall, (*) => 0, _Ask)
	_Ask() {
		try _OllamaRuntimeNativeMachine()
		catch OSError as Err
			What := Err.What
	}
	AssertEqual("Native host architecture observation was refused.", What)
}
Test("owned runtime edges: an unreadable architecture says so", _LROE_MachineRefused)
