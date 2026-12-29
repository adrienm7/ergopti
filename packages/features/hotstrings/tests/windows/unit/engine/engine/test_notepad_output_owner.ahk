; tests/unit/hotstrings/engine/engine/test_notepad_output_owner.ahk

; ==============================================================================
; MODULE: One Output at a Time in Notepad
; DESCRIPTION:
; How an expansion replaces its trigger in Notepad as one edit: what it is
; asked with, when it is still wanted, what is known once it is done, and what is
; forgotten when nobody can tell whether it was.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with what Notepad's output tells the rest of the driver noted too.
_HNO_With(Desk, Body) {
	Note(Name, Answer := "") => (Args*) => (Desk.Calls.Push(Name . (Args.Length ? " " . _HUI_Join(Args) : "")), Answer)
	return _HTO_With(Desk, () => _HUI_With([[LoggerWarn, (Args*) => Desk.Calls.Push("warn " . Args[Args.Length])], [_LLM_Bridge_ApplyBufferEdit, Note("ai lost")],
		[_PrefixCommitInputContext, Note("context", 5)], [_PrefixFinishInputContext, Note("finish")], [_PrefixScheduleRender, Note("draw")],
		[_ResolveFireCategory, (Spec) => "cat"], [_ResolveFireHType, (Spec) => "kind"]], Body))
}

_HNO_Spec(More*) => _HRR_Object("Trigger", "ab", "Length", 2, "Replacement", "out", More*)

; The owner of an output that replaces « ab » after « x ».
_HNO_Owner(Desk, More*) {
	_HTT_Set("x ab", true)
	return _HSE_NewNotepadOwner(_HNO_Spec(More*), "out", "", 2, 2, Map("Hwnd", Desk.Window, "Pid", Desk.Pid), 44, _HSE_CaptureNotepadDispatchState())
}

_HNO_Held(Body) {
	PreviousCritical := Critical("On")
	try return Body.Call()
	finally Critical(PreviousCritical)
}





; ==============================
; ==============================
; ======= 1/ The request =======
; ==============================
; ==============================

_HNO_Request() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, _PrefixInputContextGeneration, _PrefixDeferredGeneration, _PrefixContentGeneration, _HSE_TerminalOwnerSerial
		Before := _HSE_TerminalOwnerSerial
		Owner := _HNO_Owner(Desk)
		for Field, Value in Map("Id", Before + 1, "Pending", true, "NativeLiteral", true, "FinalSucceeded", false, "Committed", false, "CompletionClaimed", false,
				"OutputOwnershipReleased", false, "EraseUnits", 2, "Backspaces", 2, "BufferSnapshot", "x ab", "DeletedText", "ab", "PlainInsertedText", "out", "EndCharPart", "",
				"FinalizerClaimed", false, "CaptureAdmitted", false, "OnlyText", true, "TrailingText", "", "Hwnd", 70, "Pid", 80, "RegistryGeneration", HSE_RegistryGeneration,
				"DecisionGeneration", HSE_RuntimeDecisionGeneration, "InputGeneration", _PrefixInputContextGeneration, "ContentGeneration", _PrefixContentGeneration,
				"LifecycleGeneration", _PrefixDeferredGeneration, "Trigger", "ab", "ReplacementForLog", "out", "HType", "kind", "Category", "cat", "Section", "", "IsPrivate", false, "SyntheticOwner", 44)
			AssertTrue(Owner[Field] == Value, Field)
		AssertTrue(Owner["TrailingChars"].Length == 0 && Owner.Count == 32, "and nothing else: " . Owner.Count)
		Current := () => 1
		Marked := _HNO_Owner(Desk, "Section", "s", "IsPrivate", true, "PublicationCurrent", Current, "UserCodeGeneration", 3)
		AssertTrue(Marked["Section"] == "s" && Marked["IsPrivate"] == true && Marked["PublicationCurrent"] == Current && Marked["UserCodeOwned"] == true)
		New(Text, Units, State) => _HSE_NewNotepadOwner(_HNO_Spec(), "out", Text, Units, 0, Map("Hwnd", 1, "Pid", 2), 0, State)
		State := _HSE_CaptureNotepadDispatchState()
		AssertTrue(New(".", 0, State)["DeletedText"] == "" && New(".", 0, State)["PlainInsertedText"] == "out." && New(".", 0, State)["EndCharPart"] == ".")
		AssertTrue(New("", 4, State)["DeletedText"] == "x ab", "the whole text")
		for Units in [-1, 5, "2", 1.0]
			_HTRR_Refuses("ValueError", "must fit the captured", New.Bind("", Units, State), "more than there is")
		_HTRR_Refuses("Error", "initialized prefix ownership", New.Bind("", 2, 0), "before the start")
		AssertTrue(State.Count == 6 && State["Buffer"] == "x ab" && State["ContentGeneration"] == _PrefixContentGeneration && State["LifecycleGeneration"] == _PrefixDeferredGeneration)
	}
}
Test("notepad output: one edit is asked with the text it replaces (notepad-output-owner)", _HNO_Request)

; Before the engine has set any one of its generations there is no dispatch
; authority to capture: the answer is the Integer 0, whichever one is missing.
_HNO_NoStateBeforeTheStart() {
	global HSE_Buffer, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global _PrefixInputContextGeneration, _PrefixDeferredGeneration, _PrefixContentGeneration
	Saved := [HSE_Buffer, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration,
		_PrefixInputContextGeneration, _PrefixDeferredGeneration, _PrefixContentGeneration]
	Names := ["HSE_Buffer", "HSE_RegistryGeneration", "HSE_RuntimeDecisionGeneration",
		"_PrefixInputContextGeneration", "_PrefixDeferredGeneration", "_PrefixContentGeneration"]
	Forget(Which) {
		switch Which {
			case 1: HSE_Buffer := unset
			case 2: HSE_RegistryGeneration := unset
			case 3: HSE_RuntimeDecisionGeneration := unset
			case 4: _PrefixInputContextGeneration := unset
			case 5: _PrefixDeferredGeneration := unset
			case 6: _PrefixContentGeneration := unset
		}
	}
	Restore() {
		HSE_Buffer := Saved[1], HSE_RegistryGeneration := Saved[2], HSE_RuntimeDecisionGeneration := Saved[3]
		_PrefixInputContextGeneration := Saved[4], _PrefixDeferredGeneration := Saved[5], _PrefixContentGeneration := Saved[6]
	}
	AssertTrue(_HSE_CaptureNotepadDispatchState() is Map, "control: every generation is set")
	for Name in Names {
		try {
			Forget(A_Index)
			State := _HSE_CaptureNotepadDispatchState()
		} finally Restore()
		AssertExact("Integer 0", Type(State) . " " . State, "no state without " . Name)
	}
}
Test("notepad output: no dispatch state before every generation is set (notepad-output-owner)", _HNO_NoStateBeforeTheStart)

_HNO_Begun() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, _PrefixContentGeneration
		Owner := _HNO_Owner(Desk), Asked := 0
		AssertTrue(_HSE_BeginOwnedNotepadTransaction(Owner, (Args*) => Asked := Args) == Owner && _HSE_TerminalOwner == Owner && Owner["CaptureAdmitted"])
		AssertTrue(Asked[1] == "out" && Asked[2].Count == 6 && Asked[2]["mode"] == "native" && Asked[2]["erase_before"] == 2 && Asked[2]["deleted_text"] == "ab")
		Wanted := Asked[2]["admission"]
		AssertTrue(Wanted.Call() == true)
		_HTT_Set("x abc")
		AssertTrue(Wanted.Call() == false, "one more letter was typed")
		_HTT_Set("x ab"), _PrefixContentGeneration += 1
		AssertTrue(Wanted.Call() == false)
		_PrefixContentGeneration -= 1
		AssertTrue(_HTO_Told(Desk) == "hold")
		Second := _HNO_Owner(Desk)
		AssertTrue(_HSE_BeginOwnedNotepadTransaction(Second, (*) => 0) == false && _HSE_TerminalOwner == Owner, "a second waits for nobody")
		AssertTrue(_HTO_Told(Desk) == "error / suppress 0 / clear 44")
		AssertTrue(_HNO_Held(() => Asked[2]["atomic_commit"].Call()) is Func, "done")
		AssertTrue(_HTT_Shown() == "x out|1|0|")
		_HTO_Told(Desk)
		AssertTrue(Asked[3].Call(true, "") == true && Owner["FinalSucceeded"] && _HSE_TerminalOwner == 0)
		AssertTrue(_HTO_Told(Desk) == "suppress 0 / clear 44 / release 1")
		AssertTrue(Asked[3].Call(false, "late") == true && _HTO_Told(Desk) == "", "answered once")
		Desk.Hold := false, Refused := _HNO_Owner(Desk)
		AssertTrue(_HSE_BeginOwnedNotepadTransaction(Refused, (*) => 0) == false && _HSE_TerminalOwner == 0 && Refused["CompletionClaimed"] && !Refused["Pending"] && Refused["OutputOwnershipReleased"])
		AssertTrue(InStr(_HTO_Told(Desk), "hold / suppress 0 / clear 44 / warn ") == 1, "keys that cannot be held")
		Desk.Hold := true
		_HTRR_Refuses("TypeError", "must be callable", () => _HSE_BeginOwnedNotepadTransaction(_HNO_Owner(Desk), 5), "no sender")
		AssertTrue(_HTO_Told(Desk) == "error / suppress 0 / clear 44")
		_HTRR_Refuses("Error", "busy", () => _HSE_BeginOwnedNotepadTransaction(_HNO_Owner(Desk), _HOR_Throw), "a sender that fails")
		AssertTrue(_HTO_Told(Desk) == "hold / error / suppress 0 / clear 44 / release 0" && _HSE_TerminalOwner == 0)
		AssertTrue(_HSE_BeginOwnedNotepadTransaction(_HNO_Owner(Desk), (Text, Opts, Done) => Done(false, "no")) == false)
		Own := _HNO_Owner(Desk), Own["CommitFn"] := 5
		_HSE_BeginOwnedNotepadTransaction(Own, (Args*) => Asked := Args)
		AssertTrue(Asked[2]["atomic_commit"] == 5)
		Sent := []
		_HSE_CompleteNotepadOwner(Own, false)
		_HUI_With([[TextSend, (Text, Opts, Done) => Sent.Push(Text)]], () => _HSE_BeginOwnedNotepadTransaction(_HNO_Owner(Desk)))
		AssertTrue(_HUI_Join(Sent) == "out", "Notepad's own sender unless another is given")
	}
}
Test("notepad output: it holds the keys until its answer (notepad-output-owner)", _HNO_Begun)





; =============================
; =============================
; ======= 2/ The answer =======
; =============================
; =============================

_HNO_Commits() {
	Desk := _HTO_Desk(), Effects := []
	Desk.Mirror := (Effect) => Effects.Push(_HUI_Join([Effect.IsPrivate, Effect.ClearAll, Effect.DeleteFromEnd, Effect.InsertedText, Effect.EndCharEmitted, Effect.EndCharText, Effect.KnownBoundaryAfter]))
	_HNO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, _PrefixPrivateResidue
		Row := 0
		for More in [[], ["PlainInsertedText", "out.", "EndCharPart", "."], ["OpensWord", true, "OutputIsFinal", true], ["IsPrivate", true], ["PlainInsertedText", ""],
				["UndoTriggerUnits", 2, "Longer", { Spec: "S", Covered: 4, Letters: "ab" }]] {
			_PrefixPrivateResidue := false
			Owner := _HNO_Owner(Desk)
			loop More.Length // 2
				Owner[More[2 * A_Index - 1]] := More[2 * A_Index]
			_HSE_TerminalOwner := Owner, _HTO_Told(Desk)
			Finish := _HNO_Held(_HSE_CommitNotepadOwner.Bind(Owner))
			AssertTrue(Owner["Committed"] == true && Owner["Effect"].InsertedText == Owner["PlainInsertedText"])
			AssertTrue(_HNO_Held(_HSE_CommitNotepadOwner.Bind(Owner)) == 0, "once")
			Shown := _HTT_Shown() . " " . _HTO_Told(Desk) . " " . _PrefixPrivateResidue
			AssertTrue(Shown == ["x out|1|0| last t 0", "x out.|1|0| last . 0", "|1|0| last t 0", "x out|1|0|x out last t 1", "x |1|0| last  0",
				"x out|1|0| last t / longer S|4|x ab|1|ab / undo 2|x ab|1|70|notepad|ab 0"][Row += 1], "commit " . Row . ": " . Shown)
			Finish.Call(), Finish.Call()
			AssertTrue(_HTO_Told(Desk) == "effect / row ab|out|kind|cat||" . Owner["IsPrivate"], "told once")
		}
		AssertTrue(_HUI_Join(Effects, " / ") == "0|0|2|out|0||0 / 0|0|2|out.|1|.|1 / 0|0|2|out|0||1 / 1|0|2|out|0||0 / 0|0|2||0||0 / 0|0|2|out|0||0", _HUI_Join(Effects, " / "))
		Owner := _HNO_Owner(Desk), _HSE_TerminalOwner := Owner
		Finish := _HNO_Held(_HSE_CommitNotepadOwner.Bind(Owner))
		_HTT_Set("x outz"), _HTO_Told(Desk), Finish.Call()
		AssertTrue(_HTO_Told(Desk) == "row ab|out|kind|cat||0", "a bubble is not redrawn over what was typed since")
	}
}
Test("notepad output: a done edit is known at once (notepad-output-owner)", _HNO_Commits)

_HNO_CommitRefused() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, _PrefixInputContextGeneration, _PrefixContentGeneration, _PrefixDeferredGeneration
		New() {
			Owner := _HNO_Owner(Desk), _HSE_TerminalOwner := Owner
			return Owner
		}
		Fails(Words, Owner, Message) => _HTRR_Refuses("Error", Words, () => _HNO_Held(_HSE_CommitNotepadOwner.Bind(Owner)), Message)
		_HTRR_Refuses("Error", "requires a Critical", _HSE_CommitNotepadOwner.Bind(New()), "outside the edit")
		for Name in ["HSE_RegistryGeneration", "HSE_RuntimeDecisionGeneration", "_PrefixInputContextGeneration", "_PrefixContentGeneration", "_PrefixDeferredGeneration"] {
			Owner := New()
			%Name% += 1
			Fails("original input context", Owner, Name)
			%Name% -= 1
		}
		Owner := New(), _HTT_Set("x ac")
		Fails("original input context", Owner, "another text")
		Owner := New()
		Suspend(true)
		try Fails("original input context", Owner, "paused")
		finally Suspend(false)
		Owner := New(), _HSE_TerminalOwner := 0
		Fails("no current owner", Owner, "another output")
		Owner := New(), Owner["Pending"] := false
		Fails("no current owner", Owner, "finished")
		Owner := New(), Owner["CompletionClaimed"] := true
		Fails("no current owner", Owner, "answered")
		for Current in [_HOR_Throw, () => 0, () => "1"] {
			Owner := New(), Owner["PublicationCurrent"] := Current
			Fails("publication authority", Owner, "no longer allowed")
		}
		Owner := New(), Owner["PublicationCurrent"] := () => 1
		AssertTrue(_HNO_Held(_HSE_CommitNotepadOwner.Bind(Owner)) is Func)
		Owner := New(), Desk.Mirror := _HOR_Throw
		_HTT_Set("x ab", false, false, "x a")
		Fails("busy", Owner, "a listener that fails")
		AssertTrue(_HTT_Shown() == "x ab|0|0|x a" && !Owner["Committed"], "what was known is back")
	}
}
Test("notepad output: an edit no longer wanted is not known as done (notepad-output-owner)", _HNO_CommitRefused)

_HNO_Unknown() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, _PrefixContentGeneration, HSE_Buffer
		_HTRR_Refuses("Error", "requires a Critical", () => _HSE_RecoverNotepadOwner(_HNO_Owner(Desk)), "outside the edit")
		Owner := _HNO_Owner(Desk), Owner["Committed"] := true
		_HNO_Held(() => _HSE_RecoverNotepadOwner(Owner, "why")).Call()
		AssertTrue(Owner["Committed"] == false && Owner["Recovered"] == true && _HTO_Told(Desk) == "ai lost / context 0|0 / last none / finish 5", "nobody knows the text any more")
		; What completing says, by what happened: done, warned, refused, given up for later keys.
		for Row in [[true, "", true, 0, "release 1"], [true, "slow", true, 0, "warn slow / release 1"], [false, "no", true, 0, "error / release 0"], [true, "", false, 0, "error / release 0"],
				["1", "", true, 0, "error / release 0"], [false, "no", false, "c", "warn no / release 0"], [false, "no", true, "c", "error / release 0"]] {
			Owner := _HNO_Owner(Desk), _HSE_TerminalOwner := Owner, Owner["CaptureAdmitted"] := true, Owner["Committed"] := Row[3]
			if Row[4] {
				Owner["TrailingText"] := Row[4]
				_HTT_Set("x abc")
			}
			AssertTrue(_HSE_CompleteNotepadOwner(Owner, Row[1], Row[2]) == (A_Index <= 2), "answer " . A_Index)
			Seen := StrReplace(_HTO_Told(Desk), "suppress 0 / clear 44 / ")
			AssertTrue(Seen == Row[5], "row " . A_Index . ": " . Seen)
			AssertTrue(_HSE_TerminalOwner == 0 && Owner["OutputOwnershipReleased"] && !Owner["Pending"])
		}
		for Fails in [true, false] {
			Owner := _HNO_Owner(Desk), Owner["UndoRestore"] := true, Owner["Committed"] := !Fails
			_HSE_CompleteNotepadOwner(Owner, true)
			AssertTrue(_HTO_Told(Desk) == (Fails ? "error / " : "") . "suppress 0 / clear 44", "an undo has its own word")
		}
	}
}
Test("notepad output: an answer that is no yes is no expansion (notepad-output-owner)", _HNO_Unknown)

_HNO_PendingKey() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, _PrefixContentGeneration, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, _PrefixInputContextGeneration, _PrefixDeferredGeneration, _PrefixBuffer
		AssertTrue(_HSE_RetainNotepadPrefixChar(0, "b") == false && _HSE_RetainNotepadPrefixChar(Map("Pending", true), "b") == false)
		Refused(Change := 0) {
			Owner := _HNO_Owner(Desk), _HSE_TerminalOwner := Owner
			AssertTrue(_HSE_RetainNotepadPrefixChar(Owner, "b") == true && Owner["PendingPrefixChar"] == "b")
			if IsObject(Change)
				Change.Call(Owner)
			_PrefixSetBuffer("old")
			Owner["ContentGeneration"] := _PrefixContentGeneration
			if IsObject(Change)
				Owner["ContentGeneration"] := Owner.Get("Wanted", _PrefixContentGeneration)
			_HSE_CompleteNotepadOwner(Owner, false, "no")
			return _PrefixBuffer . " " . (InStr(_HTO_Told(Desk), "draw") > 0)
		}
		AssertTrue(Refused() == "ab 1", "the letters come back to the bubble: " . Refused())
		AssertTrue(Refused((Owner) => Owner.Delete("PendingPrefixChar")) == "old 0", "nothing was held back")
		AssertTrue(Refused((Owner) => Owner["Committed"] := true) == "old 0")
		AssertTrue(Refused((Owner) => Owner["Recovered"] := true) == "old 0")
		AssertTrue(Refused((Owner) => Owner["Wanted"] := -1) == "old 0", "the bubble has other letters")
		AssertTrue(Refused((Owner) => _HTT_Set("x abc")) == "old 0")
		AssertTrue(Refused((Owner) => (_HTT_Set("x abc"), Owner["TrailingText"] := "c", Owner["Wanted"] := -1)) == "abc 1", "with the letters typed since")
		for Field in ["RegistryGeneration", "DecisionGeneration", "InputGeneration", "LifecycleGeneration"]
			AssertTrue(Refused(((Name, Owner) => Owner[Name] -= 1).Bind(Field)) == "old 0", Field)
		Owner := _HNO_Owner(Desk), Owner["Pending"] := false
		AssertTrue(_HSE_RetainNotepadPrefixChar(Owner, "b") == true && !Owner.Has("PendingPrefixChar"))
	}
}
Test("notepad output: a refused edit gives the letters back to the bubble (notepad-output-owner)", _HNO_PendingKey)

_HNO_Prepared() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner
		_HTT_Set("x ab")
		State := _HSE_CaptureNotepadDispatchState(), Host := Map("Hwnd", 70, "Pid", 80), Asked := 0
		Good(More*) => _HRR_Object("Prepared", true, "Ok", true, "Bs", 1, "Ins", "raw", More*)
		Run(Answer, More*) {
			Spec := _HNO_Spec("SupportsPreparation", true, "Callback", (EndChar, Only) => (AssertTrue(EndChar == "." && Only == true), Answer is Func ? Answer.Call() : Answer), More*)
			Asked := 0, _HSE_TerminalOwner := 0
			Seen := _HSE_DispatchNotepadRawCallback(Spec, ".", Host, State, (Args*) => Asked := Args)
			return (IsObject(Seen) ? "owner" : Seen) . " " . _HTO_Told(Desk)
		}
		AssertTrue(Run(Good()) == "owner suppress 1 / mark hotstring|0 / hold" && Asked[1] == "raw" && Asked[2]["deleted_text"] == "b" && Asked[2]["erase_before"] == 1)
		AssertTrue(Run(Good("Bs", 0), "IsPrivate", true) == "owner suppress 1 / mark hotstring|1 / hold" && Asked[2]["deleted_text"] == "")
		AssertTrue(Run(Good("Ins", "")) == "owner suppress 1 / mark hotstring|0 / hold" && Run(Good("Bs", 4)) == "owner suppress 1 / mark hotstring|0 / hold")
		for Answer in [0, "text", {}, Good("Prepared", false), Good("Prepared", "1"), Good("Ok", false), Good("Ok", "1"), Good("Bs", -1), Good("Bs", "1"), Good("Bs", 5), Good("Ins", 5), Good("Bs", 0, "Ins", "")]
			AssertTrue(Run(Answer) == "0 ", "answer " . A_Index)
		for Field in ["Prepared", "Ok", "Bs", "Ins"] {
			Partial := Good()
			Partial.DeleteProp(Field)
			AssertTrue(Run(Partial) == "0 ", "without " . Field)
		}
		AssertTrue(Run(_HOR_Throw) == "0 error")
		for Wrong in [false, "1", 2]
			AssertTrue(Run(Good(), "SupportsPreparation", Wrong) == "0 ")
		AssertTrue(_HSE_DispatchNotepadRawCallback(_HNO_Spec(), ".", Host, State) == false, "an entry that cannot say first what it types")
		AssertTrue(_HSE_DispatchNotepadRawCallback(_HNO_Spec("SupportsPreparation", true), ".", Host, State) == false)
		AssertTrue(_HSE_DispatchNotepadRawCallback(_HNO_Spec("SupportsPreparation", true, "Callback", 5), ".", Host, State) == false)
		AssertTrue(_HSE_DispatchNotepadRawCallback(_HNO_Spec("SupportsPreparation", true, "Callback", (*) => Good()), ".", Host, 0) == false)
		_HTO_Told(Desk)
		Without := Map("Pid", 80)
		AssertThrows(() => _HSE_DispatchNotepadRawCallback(_HNO_Spec("SupportsPreparation", true, "Callback", (*) => Good()), ".", Without, State))
		AssertTrue(_HTO_Told(Desk) == "suppress 1 / mark hotstring|0 / suppress 0 / clear 44", "a request that cannot be made frees the keys")
	}
}
Test("notepad output: an entry that types by itself says first what it types (notepad-output-owner)", _HNO_Prepared)
