; tests/unit/hotstrings/engine/engine/test_terminal_output_owner.ahk

; ==============================================================================
; MODULE: One Output at a Time in a Terminal
; DESCRIPTION:
; How an expansion is typed in a terminal: the user's keys are held, the text is
; typed key by key, then the edit is known or given up as a whole, and the keys
; held meanwhile come back.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with every part around the terminal output noted in Calls.
_HTO_With(Desk, Body) {
	global _HSE_TerminalOwner, _HSE_TerminalReplayPending, _HSE_TerminalReplaying, _PrefixPrivateResidue, TypedWordWithheld, _SendHook
	Saved := [_HSE_TerminalOwner, _HSE_TerminalReplayPending, _HSE_TerminalReplaying, _PrefixPrivateResidue, TypedWordWithheld, _SendHook]
	Note(Name, Answer := "") => (Args*) => (Desk.Calls.Push(Name . (Args.Length ? " " . _HUI_Join(Args) : "")), Answer)
	_HSE_TerminalOwner := 0, _HSE_TerminalReplayPending := 0, _HSE_TerminalReplaying := false, _PrefixPrivateResidue := false, TypedWordWithheld := false, _SendHook := 0
	try return _HTT_With(() => _HUI_With([[OutputHostResolve, (*) => Map("Valid", Desk.Valid, "Hwnd", Desk.Window, "Pid", Desk.Pid)],
		[PrefixWatcherSuppress, Note("suppress")], [KL_ClearSynthetic, Note("clear")], [KL_MarkSynthetic, (Kind, Private) => (Desk.Calls.Push("mark " . Kind . "|" . Private), 44)],
		[LLM_NavEventOwner_BeginTerminalCapture, (Id, Port) => (Desk.Calls.Push("hold"), Desk.Hold)],
		[LLM_NavEventOwner_ReleaseTerminalCapture, (Id, Committed, Port) => (Desk.Calls.Push("release " . Committed), Desk.Release.Call())],
		[_OnPrefixChar, Note("typed")], [_PrefixCommitPostFireEffect, (Effect) => Desk.Calls.Push("effect")], [_HSE_QueueFireLog, Note("row")],
		[UpdateLastSentCharacter, Note("last")], [_LSCResetFrom, (List) => Desk.Calls.Push("last none")], [_HSE_MirrorCanonicalEffectToLlm, (Effect) => Desk.Mirror.Call(Effect)],
		[_HSE_SendWithAltGrUp, (Send) => Send.Call()], [_HSE_RememberUndoRecord, (Args*) => Desk.Calls.Push("undo " . _HUI_Join([Args[1], Args[2], Args[3], Args[5], Args[6], Args[7]]))],
		[HSE_LongerNote, (Args*) => Desk.Calls.Push("longer " . _HUI_Join([Args[1], Args[2], Args[3], Args[4], Args[6]]))], [LoggerError, (Args*) => Desk.Calls.Push("error")]], Body))
	finally {
		_HSE_TerminalOwner := Saved[1], _HSE_TerminalReplayPending := Saved[2], _HSE_TerminalReplaying := Saved[3]
		_PrefixPrivateResidue := Saved[4], TypedWordWithheld := Saved[5], _SendHook := Saved[6]
	}
}

_HTO_Desk() => { Calls: [], Valid: true, Window: 70, Pid: 80, Hold: true, Release: () => true, Mirror: (Effect) => 0, Sent: [] }

; An output that replaces « ab » by « out », with More changed.
_HTO_Owner(Desk, More*) {
	global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, _PrefixInputContextGeneration, _PrefixDeferredGeneration, HSE_Buffer
	Owner := Map("Id", 900, "Pending", true, "Backspaces", 2, "EraseUnits", 2, "PlainInsertedText", "out", "SendPayload", "{Left}", "EndCharPart", "", "OnlyText", true,
		"DelayMs", 3, "EmitFn", (Keys) => (Desk.Sent.Push(Keys), Desk.HasOwnProp("Emit") ? Desk.Emit.Call() : true), "DelayFn", (Args*) => true, "BufferSnapshot", HSE_Buffer,
		"Hwnd", 70, "Pid", 80, "RegistryGeneration", HSE_RegistryGeneration, "DecisionGeneration", HSE_RuntimeDecisionGeneration, "InputGeneration", _PrefixInputContextGeneration,
		"LifecycleGeneration", _PrefixDeferredGeneration, "Trigger", "ab", "ReplacementForLog", "out", "HType", "star", "Category", "c", "Section", "s", "IsPrivate", false,
		"SyntheticOwner", 44, "Port", 0)
	loop More.Length // 2
		Owner[More[2 * A_Index - 1]] := More[2 * A_Index]
	return Owner
}

_HTO_Told(Desk) {
	Text := _HUI_Join(Desk.Calls, " / ")
	Desk.Calls.Length := 0
	return Text
}

; Types the output of an owner at once; what was sent, done, and is known after.
_HTO_Play(Desk, Meanwhile := 0, More*) {
	_HTO_With(Desk, Body)
	Body() {
		global HSE_Buffer
		_HTT_Set("x ab", true)
		Owner := _HTO_Owner(Desk, More*)
		Answer := _HSE_BeginOwnedTerminalTransaction(Owner, (Run, Wait) => (Desk.Calls.Push("wait " . Wait), IsObject(Meanwhile) ? Meanwhile.Call(Owner) : 0, Run.Call(), true))
		Desk.Answer := (IsObject(Answer) ? "owner" : Answer) . " " . Owner["FinalSucceeded"]
		Desk.Known := _HTT_Shown()
		Desk.Told := _HTO_Told(Desk)
		Desk.Text := _HUI_Join(Desk.Sent, " / ")
		Desk.Free := !HSE_TerminalTransactionPending()
	}
	return Desk
}





; ==================================
; ==================================
; ======= 1/ An output typed =======
; ==================================
; ==================================

_HTO_Typed() {
	Free := " / suppress 0 / clear 44 / release 1"
	for Row in [
			[[], "{BackSpace}{BackSpace}{Text}out", "x out|1|0|", "hold / wait 3 / last t / effect / row ab|out|star|c|s|0" . Free],
			[["PlainInsertedText", "out ", "EndCharPart", " ", "EraseUnits", 2], "{BackSpace}{BackSpace}{Text}out ", "x out |1|0|", "hold / wait 3 / last   / effect / row ab|out|star|c|s|0" . Free],
			[["OnlyText", false], "{BackSpace}{BackSpace}{Left}", "|0|0|", "hold / wait 3 / last none / effect / row ab|out|star|c|s|0" . Free],
			[["IsPrivate", true], "{BackSpace}{BackSpace}{Text}out", "x out|1|0|x out", "hold / wait 3 / last t / effect / row ab|out|star|c|s|1" . Free],
			[["OutputIsFinal", true], "{BackSpace}{BackSpace}{Text}out", "|0|0|", "hold / wait 3 / last t / effect / row ab|out|star|c|s|0" . Free],
			[["OutputIsFinal", true, "OpensWord", true], "{BackSpace}{BackSpace}{Text}out", "|1|0|", "hold / wait 3 / last t / effect / row ab|out|star|c|s|0" . Free],
			[["EraseUnits", 9], "{BackSpace}{BackSpace}{Text}out", "out|1|0|", "hold / wait 3 / last t / effect / row ab|out|star|c|s|0" . Free],
			[["UndoTriggerUnits", 2], "{BackSpace}{BackSpace}{Text}out", "x out|1|0|", "hold / wait 3 / undo 2|x ab|1|70|terminal| / last t / effect / row ab|out|star|c|s|0" . Free],
			[["UndoTriggerUnits", 2, "UndoRoute", "keys", "Longer", { Spec: "S", Covered: 4, Letters: "ab" }], "{BackSpace}{BackSpace}{Text}out", "x out|1|0|",
				"hold / wait 3 / longer S|4|x ab|1|ab / undo 2|x ab|1|70|keys|ab / last t / effect / row ab|out|star|c|s|0" . Free],
			[["RawEffect", { Ins: "raw" }], "{BackSpace}{BackSpace}{Text}out", "x raw|1|0|", "hold / wait 3 / last w / effect / row ab|out|star|c|s|0" . Free],
			[["CommitFn", (Owner, Trailing) => 0], "{BackSpace}{BackSpace}{Text}out", "x ab|1|0|", "hold / wait 3" . Free]] {
		Desk := _HTO_Play(_HTO_Desk(), 0, Row[1]*)
		AssertTrue(Desk.Text == Row[2], "typed " . A_Index . ": " . Desk.Text)
		AssertTrue(Desk.Known == Row[3], "known " . A_Index . ": " . Desk.Known)
		AssertTrue(Desk.Told == Row[4], "done " . A_Index . ": " . Desk.Told)
		AssertTrue(Desk.Answer == "owner 1" && Desk.Free, "answer " . A_Index)
	}
}
Test("terminal output: one text replaces the trigger as a whole (terminal-output-owner)", _HTO_Typed)

_HTO_Effects() {
	Seen := []
	Keep(Effect) => Seen.Push(_HUI_Join([Effect.IsPrivate, Effect.ClearAll, Effect.DeleteFromEnd, Effect.InsertedText, Effect.EndCharEmitted, Effect.HasOwnProp("EndCharText") ? Effect.EndCharText : "-", Effect.KnownBoundaryAfter]))
	for More in [[], ["PlainInsertedText", "out.", "EndCharPart", "."], ["OnlyText", false, "EndCharPart", "."], ["PlainInsertedText", "", "OpensWord", true], ["OpensWord", true, "IsPrivate", true],
			["RawEffect", { Ins: "raw." }, "IsPrivate", true], ["RawEffect", { Ins: "" }, "EraseUnits", 9]] {
		Desk := _HTO_Desk()
		Desk.Mirror := Keep
		_HTO_Play(Desk, 0, More*)
	}
	AssertTrue(_HUI_Join(Seen, " / ") == "0|0|2|out|0||0 / 0|0|2|out.|1|.|1 / 0|1|2||1||0 / 0|0|2||0||0 / 1|0|2|out|0||1 / 1|0|2|raw.|0|-|1 / 0|0|4||0|-|0", _HUI_Join(Seen, " / "))
}
Test("terminal output: the AI and the bubble are told the same edit (terminal-output-owner)", _HTO_Effects)

_HTO_KeysMeanwhile() {
	Typing(Text, Known := Text) => (Owner) => (HSE_FeedChar(Text, true), Owner["TrailingText"] := Known, Owner["TrailingChars"].Push(Known))
	Desk := _HTO_Play(_HTO_Desk(), Typing("c"), "UndoTriggerUnits", 2, "Longer", { Spec: "S", Covered: 4, Letters: "ab" })
	AssertTrue(Desk.Text == "{BackSpace}{BackSpace}{BackSpace}{Text}outc", "a letter typed meanwhile is erased and typed after: " . Desk.Text)
	AssertTrue(Desk.Known == "x out|1|0|", Desk.Known)
	AssertTrue(Desk.Told == "hold / wait 3 / last c / effect / row ab|out|star|c|s|0 / suppress 0 / clear 44 / release 1 / typed 0|c", "then read as typed: " . Desk.Told)
	Desk := _HTO_Play(_HTO_Desk(), Typing("c"), "OnlyText", false)
	AssertTrue(Desk.Text == "{BackSpace}{BackSpace}{BackSpace}{Left}{Text}c", Desk.Text)
	Desk := _HTO_Play(_HTO_Desk(), Typing("c"), "RawEffect", { Ins: "raw" })
	AssertTrue(Desk.Known == "x raw|1|0|" && InStr(Desk.Told, "last c / ") > 0, Desk.Known . Desk.Told)
	Desk := _HTO_Play(_HTO_Desk(), Typing("c", "d"))
	AssertTrue(Desk.Text == "" && Desk.Known == "x abc|1|0|" && Desk.Answer == "owner 0", "a key nobody held stops it")
	AssertTrue(Desk.Told == "hold / wait 3 / suppress 0 / clear 44 / release 0", Desk.Told)
	Played := []
	Desk := _HUI_With([[HSE_InsertionPlay, (Owner, Erase, Trailing) => (Played.Push(Erase . Trailing), true)]], () => _HTO_Play(_HTO_Desk(), Typing("c"), "InsertionSteps", []))
	AssertTrue(_HUI_Join(Played) == "3c" && Desk.Text == "" && Desk.Known == "x out|1|0|", "an output in steps is played instead")
}
Test("terminal output: the letters typed meanwhile come after it (terminal-output-owner)", _HTO_KeysMeanwhile)





; =====================================
; =====================================
; ======= 2/ An output given up =======
; =====================================
; =====================================

_HTO_Refused() {
	Lost := "x ab|1|0|"
	for Row in [["Emit", () => false, "hold / wait 3 / error / suppress 0 / clear 44 / release 0"], ["Emit", _HOR_Throw, "hold / wait 3 / error / suppress 0 / clear 44 / release 0"],
			["Mirror", _HOR_Throw, "hold / wait 3 / error / suppress 0 / clear 44 / release 0"]]
		for More in [[], ["RawEffect", { Ins: "raw" }, "IsPrivate", true], ["OnlyText", false]] {
			Desk := _HTO_Desk()
			Desk.%Row[1]% := Row[2]
			_HTO_Play(Desk, 0, More*)
			AssertTrue(Desk.Known == Lost && Desk.Answer == "owner 0" && Desk.Free, Row[1] . ": what was known stays: " . Desk.Known)
			AssertTrue(Desk.Told == Row[3], Desk.Told)
		}
	Desk := _HTO_Desk()
	Desk.Hold := false
	_HTO_Play(Desk)
	AssertTrue(Desk.Answer == "0 0" && Desk.Told == "hold / suppress 0 / clear 44" && Desk.Free && Desk.Text == "", "keys that cannot be held: " . Desk.Told)
	Desk := _HTO_Desk()
	Desk.Emit := () => false
	_HTO_Play(Desk, 0, "UndoRestore", true)
	AssertTrue(Desk.Told == "hold / wait 3 / error / error / suppress 0 / clear 44 / release 0", "a failed undo says so: " . Desk.Told)
}
Test("terminal output: a refused send leaves what is known as it was (terminal-output-owner)", _HTO_Refused)

_HTO_Current() {
	Desk := _HTO_Desk()
	_HTO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, _PrefixInputContextGeneration, _PrefixDeferredGeneration
		_HTT_Set("x ab")
		Owner := _HTO_Owner(Desk)
		AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == false, "not begun")
		_HSE_TerminalOwner := Owner
		AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == true)
		AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner.Clone()) == false, "another output")
		for Name in ["HSE_RegistryGeneration", "HSE_RuntimeDecisionGeneration", "_PrefixInputContextGeneration", "_PrefixDeferredGeneration"] {
			%Name% += 1
			AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == false, Name)
			%Name% -= 1
		}
		for Field, Value in Map("Valid", false, "Window", 71, "Pid", 81) {
			Kept := Desk.%Field%, Desk.%Field% := Value
			AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == false, Field)
			Desk.%Field% := Kept
		}
		_HTT_Set("x abc")
		AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == true, "more letters")
		for Text in ["x a", "x aB", "y abc", ""] {
			_HTT_Set(Text)
			AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == false, "another text: " . Text)
		}
		_HTT_Set("x ab")
		Suspend(true)
		try AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == false, "paused")
		finally Suspend(false)
		for Row in [[() => 1, 1], [() => 0, 0], [() => "1", 0], [_HOR_Throw, 0], [() => 2, 0]] {
			Owner["PublicationCurrent"] := Row[1]
			AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == Row[2], "its own condition " . A_Index)
			AssertTrue(_HSE_PublicationGuardCurrent({ PublicationCurrent: Row[1] }) == Row[2])
		}
		AssertTrue(_HSE_PublicationGuardCurrent({}) == true)
		Owner.Delete("PublicationCurrent"), Owner["Pending"] := false
		AssertTrue(_HSE_TerminalOwnerIsCurrent(Owner) == false, "finished")
		AssertTrue(HSE_TerminalTransactionPending() == false)
		Owner["Pending"] := true
		AssertTrue(HSE_TerminalTransactionPending() == true)
		Owner["EmitFn"] := (Keys) => (Desk.Sent.Push(Keys . (A_IsCritical ? " held" : "")), "0")
		AssertTrue(_HSE_EmitOwnedTerminalBurst(Owner, "k") == true && Desk.Sent[1] == "k held")
		Owner["EmitFn"] := (Keys) => false
		AssertTrue(_HSE_EmitOwnedTerminalBurst(Owner, "k") == false)
		_HTT_Set("other")
		AssertTrue(_HSE_EmitOwnedTerminalBurst(Owner, "k") == false && Desk.Sent.Length == 1, "a text that changed gets no key")
		_HTT_Set("x ab"), Owner["EmitFn"] := 0
		AssertTrue(_HUI_With([[SendEvent, (Keys) => Desk.Sent.Push("event " . Keys)]], () => _HSE_EmitOwnedTerminalBurst(Owner, "k")) == true && Desk.Sent[2] == "event k")
	}
}
Test("terminal output: it stops as soon as anything it rests on changed (terminal-output-owner)", _HTO_Current)

_HTO_Scheduling() {
	Desk := _HTO_Desk()
	_HTO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, _HSE_TerminalReplayPending
		_HTT_Set("x ab")
		Owner := _HTO_Owner(Desk)
		Turned := []
		AssertTrue(_HUI_With([[SetTimer, (Fn, Delay) => Turned.Push(Delay)]], () => _HSE_BeginOwnedTerminalTransaction(Owner)) == Owner)
		AssertTrue(_HUI_Join(Turned) == "-3" && Owner["Pending"] && Owner["CaptureAdmitted"] && _HSE_TerminalOwner == Owner)
		AssertTrue(_HUI_With([[SetTimer, (Fn, Delay) => Turned.Push(Delay)]], () => _HSE_DefaultTerminalScheduler(0, 0.4)) == true && Turned[2] == -1)
		_HTO_Told(Desk)
		Second := _HTO_Owner(Desk)
		AssertTrue(_HSE_BeginOwnedTerminalTransaction(Second) == false && _HTO_Told(Desk) == "suppress 0 / clear 44" && _HSE_TerminalOwner == Owner, "a second waits for nobody")
		AssertTrue(_HSE_RejectTerminalOwner(Owner) == true && _HTO_Told(Desk) == "suppress 0 / clear 44 / release 0" && _HSE_TerminalOwner == 0 && !Owner["Pending"])
		AssertTrue(_HSE_RejectTerminalOwner(0) == false)
		for Row in [[() => false, "0"], [() => "", "owner"]] {
			Owner := _HTO_Owner(Desk)
			Answer := _HSE_BeginOwnedTerminalTransaction(Owner, ((Give, Args*) => Give()).Bind(Row[1]))
			AssertTrue((IsObject(Answer) ? "owner" : Answer) == Row[2])
			if !IsObject(Answer)
				AssertTrue(_HTO_Told(Desk) == "hold / suppress 0 / clear 44 / release 0" && _HSE_TerminalOwner == 0)
			_HSE_RejectTerminalOwner(Owner), _HTO_Told(Desk)
		}
		Owner := _HTO_Owner(Desk)
		_HTRR_Refuses("Error", "busy", _HSE_BeginOwnedTerminalTransaction.Bind(Owner, _HOR_Throw), "a timer that fails")
		AssertTrue(_HTO_Told(Desk) == "hold / suppress 0 / clear 44 / release 0" && _HSE_TerminalOwner == 0)
		for Then in [() => false, _HOR_Throw] {
			_HTT_Set("x ab"), Owner := _HTO_Owner(Desk)
			AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, ((After, Run, Wait) => (Run.Call(), After())).Bind(Then)) == Owner && Owner["FinalSucceeded"], "an output already typed stays typed")
			_HTO_Told(Desk)
		}
		_HTT_Set("x ab"), Owner := _HTO_Owner(Desk)
		_HSE_BeginOwnedTerminalTransaction(Owner, (*) => true), Desk.Sent.Length := 0
		AssertTrue(_HSE_RunOwnedTerminalTransaction(Owner) == true && _HSE_RunOwnedTerminalTransaction(Owner) == true && Desk.Sent.Length == 1, "typed once")
	}
}
Test("terminal output: one waits its turn, and a refused one frees the keys (terminal-output-owner)", _HTO_Scheduling)

_HTO_Replays() {
	Desk := _HTO_Desk()
	_HTO_With(Desk, Body)
	Body() {
		global _HSE_TerminalReplayPending, _HSE_TerminalReplaying
		Seen := []
		Owner := _HTO_Owner(Desk, "TrailingText", "cd", "TrailingChars", ["c", "d"], "ReplayVisibleFn", (Char) => Seen.Push(Char))
		AssertTrue(_HSE_RetryTerminalReplay() == true && _HSE_RetainTerminalReplayChar("z") == false && Desk.Calls.Length == 0, "nothing to give back")
		Desk.Release := () => (_HSE_RetainTerminalReplayChar("e"), AssertTrue(_HSE_TerminalReplaying && A_IsCritical), true)
		AssertTrue(_HSE_ReleaseTerminalCapture(Owner, true) == true)
		AssertTrue(_HUI_Join(Seen) == "c|d|e" && _HSE_TerminalReplayPending == 0 && !_HSE_TerminalReplaying && !A_IsCritical, "in their order: " . _HUI_Join(Seen))
		for Row in [[false, false, "e"], [true, true, "e"]] {
			Seen.Length := 0, Owner["NativeLiteral"] := Row[2]
			_HSE_ReleaseTerminalCapture(Owner, Row[1])
			AssertTrue(_HUI_Join(Seen) == Row[3], "the letters of another output are not its own")
		}
		Owner["NativeLiteral"] := false, Owner["UserCodeOwned"] := true, Seen.Length := 0
		Desk.Release := () => false
		AssertTrue(_HSE_ReleaseTerminalCapture(Owner, true) == false)
		AssertTrue(_HSE_TerminalReplayPending["Token"] == 900 && _HSE_TerminalReplayPending["Committed"] == true && _HSE_TerminalReplayPending["TrailingText"] == "cd" && _HSE_TerminalReplayPending["UserCodeOwned"] == true)
		AssertTrue(HSE_TerminalTransactionPending() == true && Seen.Length == 0, "kept until they can be given back")
		AssertTrue(_HSE_RetainTerminalReplayChar("f") == true && _HSE_RetryTerminalReplay() == false && !_HSE_TerminalReplaying)
		_HSE_TerminalReplaying := true, _HTO_Told(Desk)
		AssertTrue(_HSE_RetryTerminalReplay() == true && _HTO_Told(Desk) == "", "not twice at once")
		_HSE_TerminalReplaying := false, Desk.Release := () => true
		AssertTrue(_HSE_RetryTerminalReplay() == true && _HUI_Join(Seen) == "c|d|f" && _HSE_TerminalReplayPending == 0 && _HTO_Told(Desk) == "release 1", _HUI_Join(Seen))
		AssertTrue(_HSE_ReplayVisibleTerminalChars(5) == true && _HSE_ReplayVisibleTerminalChars([]) == true && _HSE_ReplayVisibleTerminalChars(["g"]) == true && _HTO_Told(Desk) == "typed 0|g")
	}
	for Name in ["PrefixWatcherSuppress", "KL_ClearSynthetic"] {
		Desk := _HTO_Desk()
		_HTO_With(Desk, ((Which) => _HUI_With([[%Which%, _HOR_Throw]], () => AssertTrue(_HSE_ClearTerminalOutputOwnership(Map("SyntheticOwner", 44)) == true))).Bind(Name))
		AssertTrue(_HTO_Told(Desk) == (A_Index == 1 ? "error / clear 44" : "suppress 0 / error"), "one that fails does not keep the other")
	}
}
Test("terminal output: the held keys come back once, in their order (terminal-output-owner)", _HTO_Replays)

_HTO_Publications() {
	; The text is on the screen: a listener that fails takes nothing back.
	for Name in ["UpdateLastSentCharacter", "_PrefixCommitPostFireEffect", "_HSE_QueueFireLog"]
		for More in [[], ["RawEffect", { Ins: "out" }]] {
			Desk := _HTO_Desk()
			_HTO_PlayWithFailing(Desk, Name, More)
			AssertTrue(Desk.Known == "x out|1|0|" && Desk.Answer == "owner 1", Name)
			AssertTrue(InStr(Desk.Told, "error") > 0 && InStr(Desk.Told, "release 1") > 0, Desk.Told)
		}
	Desk := _HTO_Desk()
	_HTO_With(Desk, Private)
	Private() {
		global _PrefixPrivateResidue, TypedWordWithheld
		for More in [["IsPrivate", true], ["IsPrivate", true, "RawEffect", { Ins: "raw" }], []] {
			_PrefixPrivateResidue := false, TypedWordWithheld := false
			_HTT_Set("x ab")
			_HSE_CommitTerminalOwner(_HTO_Owner(Desk, More*), "")
			AssertTrue(_PrefixPrivateResidue == (A_Index != 3) && (A_Index != 2 || TypedWordWithheld), "what a private text leaves is private")
		}
	}
}
Test("terminal output: a listener that fails takes nothing back from the screen (terminal-output-owner)", _HTO_Publications)

_HTO_PlayWithFailing(Desk, Name, More) {
	Desk.Mirror := (Effect) => %Name%.DefineProp("Call", { Call: _HOR_Throw })
	_HTO_Play(Desk, 0, More*)
}
