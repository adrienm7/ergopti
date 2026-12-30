; tests/unit/settings/engine/publication/test_write_lease_interrupted.ahk

; ==============================================================================
; MODULE: Configuration Write Lease Interrupted
; DESCRIPTION:
; What a lease or a reload barrier answers when its table, its object or its
; path changes in the middle of the call, as an interrupting thread can do it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body while each call of Function goes through: Moment receives the number
; of the call and whether it is over, and may change what the caller relies on.
; Returns the number of calls.
_WLI_During(Function, Moment, Body) {
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Calls := 0
	Port(Self, Args*) {
		Number := ++Calls
		Moment.Call(Number, false)
		Answer := Native(Self, Args*)
		Moment.Call(Number, true)
		return Answer
	}
	Function.DefineProp("Call", { Call: Port })
	try Body.Call()
	finally Function.DeleteProp("Call")
	return Calls
}

; Runs Change once, at the given call of a function, before or after it.
_WLI_At(Number, Over, Change) => (Call, Ended) => Call == Number && Ended == Over ? Change.Call() : 0

_WLI_Alter(Subject) => Subject.Altered := true
_WLI_Repair(Subject) => Subject.HasOwnProp("Altered") ? Subject.DeleteProp("Altered") : 0

_WLI_WithBarrier(Names, Body) {
	Paths := []
	for Name in Names
		Paths.Push(_WLA_Path(Name))
	Bundle := _ConfigWriteTerminalTryAcquire(Paths)
	AssertTrue(Bundle is Object)
	State := _ConfigWriteLeaseState(), Tokens := Bundle.tokens, Members := Tokens.Clone()
	Kept := []
	for Member in Members
		Kept.Push(Member.key, Member.id)
	try Body.Call(Bundle)
	finally {
		if _ConfigWriteTerminalIsActive() {
			Bundle.tokens := Tokens
			_WLI_Repair(Bundle)
			State.terminal := Bundle
			State.owners.Clear()
			for Member in Members {
				Tokens[A_Index] := Member
				Member.key := Kept[2 * A_Index - 1], Member.id := Kept[2 * A_Index]
				_WLI_Repair(Member)
				State.owners[Member.key] := Member
			}
			AssertTrue(_ConfigWriteTerminalRelease(Bundle), "the repaired barrier is released")
		} else {
			State.terminal := false
			State.owners.Clear()
		}
	}
}

_WLI_WithWriter(Body) {
	Token := _ConfigWriteLeaseTryAcquire(_WLA_Path("writer"))
	AssertTrue(Token is Object)
	State := _ConfigWriteLeaseState(), Owners := State.owners, Key := Token.key
	try Body.Call(Token)
	finally {
		State.owners := Owners
		Token.key := Key
		_WLI_Repair(Token)
		if _ConfigWriteLeaseTryAcquire("", "", 0) {
			Owners[Key] := Token
			AssertTrue(_ConfigWriteLeaseRelease(Token), "the repaired lease is released")
		} else
			Owners.Clear()
	}
}





; ============================
; ============================
; ======= 2/ Admission =======
; ============================
; ============================

; Each change happens while the asked path is normalized, after the first check.
_WLI_AdmissionRow(Title, Change, Undo) {
	Path := _WLA_Path("asked")
	for Acquire in [_ConfigWriteLeaseTryAcquire, _ConfigWriteTerminalTryAcquire] {
		Ask := Acquire, Granted := "unasked"
		try _WLI_During(_ConfigWriteLeaseKey, _WLI_At(1, true, Change), () => Granted := Ask.Call(Path))
		finally Undo.Call()
		AssertEqual(0, Granted, Ask.Name . " after " . Title)
	}
	AssertFalse(_ConfigWriteTerminalIsActive())
	AssertEqual(0, _ConfigWriteLeaseOwners().Count)
}

_WLI_AdmissionChanges() {
	State := _ConfigWriteLeaseState(), Owners := State.owners, Saved := State.next_id
	_WLI_AdmissionRow("the numbers were damaged", () => State.next_id := -1, () => State.next_id := Saved)
	_WLI_AdmissionRow("a member was added to the table", () => Owners.Note := 1,
		() => Owners.HasOwnProp("Note") ? Owners.DeleteProp("Note") : 0)
	_WLI_AdmissionRow("a barrier of unknown origin", () => State.terminal := {}, () => State.terminal := false)
	Other := false, Hidden := _WLA_Path("other")
	; Whoever got in first keeps out the others, even once hidden from the table.
	Enter() {
		Other := _ConfigWriteTerminalTryAcquire(Hidden)
		AssertTrue(Other is Object)
		State.terminal := false
		Owners.Clear()
	}
	Leave() {
		State.terminal := Other
		Owners[Other.tokens[1].key] := Other.tokens[1]
		AssertTrue(_ConfigWriteTerminalRelease(Other))
	}
	_WLI_AdmissionRow("a hidden barrier", Enter, Leave)
	Write() {
		Other := _ConfigWriteLeaseTryAcquire(_WLA_Path("asked"))
		AssertTrue(Other is Object)
		Owners.Clear()
	}
	Finish() {
		Owners[Other.key] := Other
		AssertTrue(_ConfigWriteLeaseRelease(Other))
	}
	_WLI_AdmissionRow("a hidden writer", Write, Finish)
}
Test("config lease interrupted: a change while the path is read refuses the newcomer",
	_WLI_AdmissionChanges)

; The table replaced as a whole: the newcomer must not write into either one.
_WLI_ReplacedTable() {
	State := _ConfigWriteLeaseState(), Owners := State.owners, Path := _WLA_Path("asked")
	Twin := { owners: Owners, terminal: false, next_id: State.next_id }
	for Acquire in [_ConfigWriteLeaseTryAcquire, _ConfigWriteTerminalTryAcquire] {
		Calls := 0
		_ConfigWriteLeaseState.DefineProp("Call", { Call: (Self, *) => ++Calls == 1 ? State : Twin })
		try AssertEqual(0, Acquire.Call(Path), Acquire.Name)
		finally _ConfigWriteLeaseState.DeleteProp("Call")
		AssertEqual(0, Owners.Count)
	}
	Granted := "unasked"
	try _WLI_During(_ConfigWriteLeaseKey, _WLI_At(1, true, () => State.owners := Map()),
		() => Granted := _ConfigWriteLeaseTryAcquire(Path))
	finally State.owners := Owners
	AssertEqual(0, Granted, "other owners")
	; Between the check of the table and the check of its owners.
	try _WLI_During(_ConfigWriteLeaseState, _WLI_At(2, false, () => Owners.Note := 1),
		() => Granted := _ConfigWriteLeaseTryAcquire(Path))
	finally {
		if Owners.HasOwnProp("Note")
			Owners.DeleteProp("Note")
	}
	AssertEqual(0, Granted, "owners changed after the check of the table")
}
Test("config lease interrupted: a table replaced during the call admits nobody", _WLI_ReplacedTable)

; An owner present at the first check refuses, even when it leaves right after.
_WLI_NoWaiting() {
	Writer := _ConfigWriteLeaseTryAcquire(_WLA_Path("leaving"))
	Granted := "unasked"
	try _WLI_During(_ConfigWriteLeaseKey, _WLI_At(1, false, () => _ConfigWriteLeaseRelease(Writer)),
		() => Granted := _ConfigWriteTerminalTryAcquire(_WLA_Path("asked")))
	finally {
		_ConfigWriteLeaseRelease(Writer)
		_ConfigWriteTerminalRelease(Granted)
	}
	AssertEqual(0, Granted, "a writer was in when the barrier was asked")
	Barrier := _ConfigWriteTerminalTryAcquire(_WLA_Path("leaving"))
	try _WLI_During(_ConfigWriteLeaseKey, _WLI_At(1, false, () => _ConfigWriteTerminalRelease(Barrier)),
		() => Granted := _ConfigWriteTerminalTryAcquire(_WLA_Path("asked")))
	finally {
		_ConfigWriteTerminalRelease(Barrier)
		_ConfigWriteTerminalRelease(Granted)
	}
	AssertEqual(0, Granted, "another barrier was in")
}
Test("config lease interrupted: a barrier is refused by whoever is in when it is asked", _WLI_NoWaiting)





; ==========================
; ==========================
; ======= 3/ Release =======
; ==========================
; ==========================

; Release of a writer whose object or table changes at one step of the call.
_WLI_WriterRow(Title, Function, Number, Over, Change, Before := 0) {
	_WLI_WithWriter((Token) => (
		Before ? Before.Call(Token) : 0,
		Answer := "unasked",
		_WLI_During(Function, _WLI_At(Number, Over, () => Change.Call(Token)),
			() => Answer := _ConfigWriteLeaseRelease(Token)),
		AssertEqual(0, Answer, Title),
		AssertTrue(_ConfigWriteLeaseTryAcquire("", "", 0), Title . ": the lease is still held")))
}

_WLI_WriterChanges() {
	State := _ConfigWriteLeaseState(), Owners := State.owners
	Entry(Value) => (Token) => Owners[Token.key] := Value
	_WLI_WriterRow("repaired too late", _ConfigWriteLeaseOwners, 1, false, _WLI_Repair, _WLI_Alter)
	_WLI_WriterRow("no path left", _ConfigWriteLeaseOwners, 1, false, (Token) => Token.DeleteProp("key"))
	_WLI_WriterRow("another table", _ConfigWriteLeaseOwners, 1, true, (Token) => State.owners := Owners.Clone())
	Check := _ConfigWriteLeaseTryAcquire
	_WLI_WriterRow("no entry", Check, 2, true, (Token) => Owners.Delete(Token.key))
	_WLI_WriterRow("a text entry", Check, 2, true, Entry("text"))
	_WLI_WriterRow("an entry without number", Check, 2, true, Entry({}))
	_WLI_WriterRow("a damaged entry", Check, 3, false, Entry({ id: 0 }))
	; A successor in the table refuses at once, whatever happens to it later.
	_WLI_WithWriter((Token) => (
		Answer := "unasked",
		_WLI_During(Check, (Call, Over) => Call == 2 && Over ? Owners[Token.key] := { id: Token.id + 1 }
			: Call == 3 && !Over ? Owners[Token.key] := Token : 0,
			() => Answer := _ConfigWriteLeaseRelease(Token)),
		AssertEqual(0, Answer, "a successor's entry"),
		AssertTrue(_ConfigWriteLeaseTryAcquire("", "", 0), "the successor's entry is not freed")))
}
Test("config lease interrupted: a writer changed during its release stays held", _WLI_WriterChanges)

; A member asked to leave alone is refused at the step that sees the barrier.
_WLI_MemberChanges() {
	Row(Title, Names, Number, Change) {
		_WLI_WithBarrier(Names, (Bundle) => (
			Member := Bundle.tokens[Names.Length],
			Answer := "unasked",
			_WLI_During(_ConfigWriteTerminalTryAcquire, _WLI_At(Number, true, () => Change.Call(Bundle, Member)),
				() => Answer := _ConfigWriteLeaseRelease(Member)),
			AssertEqual(0, Answer, Title),
			AssertTrue(_ConfigWriteTerminalIsActive(), Title)))
	}
	Row("no list left", ["a", "b"], 2, (Bundle, Member) => (Bundle.DeleteProp("tokens")))
	Row("no path left", ["a", "b"], 2, (Bundle, Member) => (Member.DeleteProp("key")))
	Row("no path left after the proof", ["a"], 3, (Bundle, Member) => (Member.DeleteProp("key")))
	Row("a text in the list", ["a", "b"], 3, (Bundle, Member) => (Bundle.tokens[1] := "text"))
}
Test("config lease interrupted: a member never leaves its barrier alone", _WLI_MemberChanges)

_WLI_BarrierReleaseChanges() {
	Row(Title, Change, Before := 0) {
		_WLI_WithBarrier(["a", "b"], (Bundle) => (
			Before ? Before.Call(Bundle) : 0,
			Answer := "unasked",
			_WLI_During(_ConfigWriteTerminalTryAcquire, (Call, Over) => Change.Call(Bundle, Call, Over),
				() => Answer := _ConfigWriteTerminalRelease(Bundle)),
			AssertEqual(0, Answer, Title),
			AssertTrue(_ConfigWriteTerminalIsActive(), Title),
			AssertTrue(_ConfigWriteLeaseState().terminal == Bundle, Title)))
	}
	Row("repaired too late", (Bundle, Call, Over) => Call == 1 && Over ? _WLI_Repair(Bundle) : 0, _WLI_Alter)
	Row("damaged before it retires", (Bundle, Call, Over) => Call == 2 && !Over ? _WLI_Alter(Bundle) : 0)
}
Test("config lease interrupted: a barrier damaged during its release stays closed",
	_WLI_BarrierReleaseChanges)

; Once the barrier is retired, only its own entries leave the table.
_WLI_BarrierLeavesOthers() {
	State := _ConfigWriteLeaseState(), Owners := State.owners
	_WLI_WithBarrier(["a", "b", "c"], Body)
	Body(Bundle) {
		Keys := [Bundle.tokens[1].key, Bundle.tokens[2].key, Bundle.tokens[3].key]
		Foreign := { id: Bundle.id + 1 }
		Change(Call, Over) {
			if Call != 2 || !Over
				return
			Owners.Delete(Keys[1])
			Owners[Keys[2]] := Foreign
		}
		Answer := "unasked"
		_WLI_During(_ConfigWriteTerminalTryAcquire, Change, () => Answer := _ConfigWriteTerminalRelease(Bundle))
		AssertEqual(1, Answer)
		AssertEqual(1, Owners.Count, "the entry of another owner stays")
		AssertTrue(Owners[Keys[2]] == Foreign)
		AssertEqual(0, State.terminal)
	}
}
Test("config lease interrupted: a barrier frees only its own entries", _WLI_BarrierLeavesOthers)





; ===========================
; ===========================
; ======= 4/ Shutdown =======
; ===========================
; ===========================

; The barrier is proved whole, then each member again: a loss in between refuses.
_WLI_ShutdownSteps() {
	for Step in [_ConfigWriteTerminalAuthorize, _ConfigWriteTerminalClaimShutdown, _ConfigWriteTerminalCancelShutdown] {
		Action := Step
		_WLI_WithBarrier(["a", "b"], Body)
		Body(Bundle) {
			Bundle.authorized := Action != _ConfigWriteTerminalAuthorize
			Bundle.shutdown_claimed := Action == _ConfigWriteTerminalCancelShutdown
			Before := Bundle.authorized . Bundle.shutdown_claimed
			Answer := "unasked"
			_WLI_During(_ConfigWriteTerminalTryAcquire, _WLI_At(1, true, () => _WLI_Alter(Bundle.tokens[2])),
				() => Answer := Action.Call(Bundle))
			AssertEqual(0, Answer, Action.Name)
			AssertEqual(Before, Bundle.authorized . Bundle.shutdown_claimed, Action.Name . " changed nothing")
		}
	}
}
Test("config lease interrupted: a member lost during a shutdown step stops it", _WLI_ShutdownSteps)





; ============================
; ============================
; ======= 5/ Selection =======
; ============================
; ============================

_WLI_OwnsExactOnce() {
	_WLI_WithBarrier(["a"], Body)
	Body(Bundle) {
		Bundle.id += 1
		Answer := "unasked"
		_WLI_During(_ConfigWriteLeaseSelectOwner, _WLI_At(1, false, () => Bundle.id -= 1),
			() => Answer := _ConfigWriteTerminalOwnsExact(Bundle, _WLA_Path("a")))
		AssertEqual(0, Answer, "the first proof failed")
		Bundle.id := Bundle.tokens[1].id + 1
		AssertTrue(_ConfigWriteTerminalOwnsExact(Bundle, _WLA_Path("a")))
	}
}
Test("config lease interrupted: a barrier refused once is not proved by a repair", _WLI_OwnsExactOnce)

; The member of the asked path is proved again after the barrier.
_WLI_SelectedMemberLost() {
	_WLI_WithBarrier(["a", "b"], Body)
	Body(Bundle) {
		Reads := 0, Answer := "unasked", Native := Func.Prototype.GetOwnPropDesc("Call").Call
		Port(Self, Subject) {
			if Subject == Bundle && ++Reads == 3
				_WLI_Alter(Bundle.tokens[1])
			return Native(Self, Subject)
		}
		ObjGetBase.DefineProp("Call", { Call: Port })
		try Answer := _ConfigWriteLeaseSelectOwner(Bundle, _WLA_Path("b"))
		finally ObjGetBase.DeleteProp("Call")
		AssertEqual(0, Answer)
		AssertEqual(4, Reads, "the member asks for one more proof of the barrier")
	}
}
Test("config lease interrupted: a member lost after the proof of its barrier is not selected",
	_WLI_SelectedMemberLost)

; The short path ends as it began: a producer replaced during the last proof
; takes back the answer.
_WLI_ProducerReplacedAtTheEnd() {
	_WLI_WithBarrier(["a"], Body)
	Body(Bundle) {
		Reads := 0, Answer := "unasked", Native := Func.Prototype.GetOwnPropDesc("Call").Call
		Port(Self, Subject) {
			if Subject == Bundle && ++Reads == 4
				FileReadActivityKey.DefineProp("Call", { Call: Native })
			return Native(Self, Subject)
		}
		ObjGetBase.DefineProp("Call", { Call: Port })
		try Answer := _ConfigWriteLeaseSelectOwner(Bundle, _WLA_Path("a"))
		finally {
			ObjGetBase.DeleteProp("Call")
			if FileReadActivityKey.HasOwnProp("Call")
				FileReadActivityKey.DeleteProp("Call")
		}
		AssertEqual(4, Reads, "the replacement came with the member's own proof")
		AssertEqual(0, Answer)
	}
}
Test("config lease interrupted: a producer replaced during the last proof selects nobody",
	_WLI_ProducerReplacedAtTheEnd)

; A save selects its owner at every write: with many targets, the last one
; must not cost a proof of the whole barrier for each target before it.
_WLI_SelectionCost() {
	Names := ["a", "b", "c", "d", "e", "f"]
	_WLI_WithBarrier(Names, Body)
	Body(Bundle) {
		Path := _WLA_Path("f"), Last := Bundle.tokens[6]
		Nothing(*) => 0
		Select() => AssertTrue(_ConfigWriteLeaseSelectOwner(Bundle, Path) == Last)
		Direct := _WLI_During(ObjGetBase, Nothing, Select)
		AssertTrue(Direct < 4 * 12, "two proofs are enough: " . Direct . " objects read")
		; A replaced producer is not trusted with the short path.
		for Producer in [_ConfigWriteLeaseOwns, _ConfigWriteTerminalTryAcquire, _ConfigWriteLeaseTryAcquire,
				_ConfigWriteLeaseState, _ConfigWriteLeaseDataObject, _ConfigWriteLeasePlainContainer,
				_ConfigWriteLeaseStateIsData, _ConfigWriteLeaseKey, FileReadActivityKey] {
			Watched := Producer, Whole := 0
			_WLI_During(Watched, Nothing, () => Whole := _WLI_During(ObjGetBase, Nothing, Select))
			AssertTrue(Whole > 1.5 * Direct, Watched.Name . " replaced: " . Whole . " objects read, not " . Direct)
		}
	}
}
Test("config lease interrupted: the last of many targets costs no proof of each", _WLI_SelectionCost)
