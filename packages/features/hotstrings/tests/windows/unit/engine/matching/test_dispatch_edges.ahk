; tests/unit/hotstrings/engine/matching/test_dispatch_edges.ahk

; ==============================================================================
; MODULE: Edges of the Dispatch
; DESCRIPTION:
; What an output keeps to its limits: a text longer than the engine remembers, an
; output that another one replaced, what the logs name, and what an undo brings
; back when the application is typed in through its own way.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the lines of the log noted whole in Desk.Calls.
_HDE_Told(Desk, Body) {
	Say(Kind) => (Module, Words, Values*) => Desk.Calls.Push(Kind . " " . Module . ": " . Format(Words, Values*))
	return _HUI_With([[LoggerError, Say("error")], [LoggerWarn, Say("warn")], [LoggerDebug, Say("debug")]], Body)
}

_HDE_Lines(Desk) {
	Lines := []
	for Call in Desk.Calls
		if RegExMatch(Call, "^(error|warn|debug) ")
			Lines.Push(Call)
	Desk.Calls.Length := 0
	return _HUI_Join(Lines, " / ")
}





; ==============================
; ==============================
; ======= 1/ A long text =======
; ==============================
; ==============================

_HDE_LongTexts() {
	global HSE_MAX_BUFFER_LEN, HSE_StartIsWordBoundary, _PrefixPrivateResidue, TypedWordWithheld
	Desk := _HTO_Desk(), Limit := HSE_MAX_BUFFER_LEN, Long := _HAL_Repeat("y", Limit - 4) . " ab"
	New(More*) => (_HTT_Set(Long, true, false, "before"), _HTO_Owner(Desk, "PlainInsertedText", "0123456789", More*))
	Notepad() {
		global _HSE_TerminalOwner
		_HTT_Set(Long, true, false, "before")
		_HSE_TerminalOwner := _HSE_NewNotepadOwner(_HNO_Spec(), "0123456789", "", 2, 2, Map("Hwnd", 70, "Pid", 80), 44, _HSE_CaptureNotepadDispatchState())
		return _HNO_Held(_HSE_CommitNotepadOwner.Bind(_HSE_TerminalOwner))
	}
	Commits := [() => _HSE_CommitTerminalOwner(New(), ""), () => _HSE_CommitTerminalOwner(New("RawEffect", { Ins: "0123456789" }), ""), Notepad]
	Body() {
		for Commit in Commits {
			Commit()
			AssertExact(Limit . " 0123456789", StrLen(HSE_Buffer) . " " . SubStr(HSE_Buffer, -10), "only the end is kept " . A_Index)
			AssertTrue(HSE_StartIsWordBoundary == false, "and what it starts with is the middle of a word " . A_Index)
		}
		Desk.Mirror := _HOR_Throw
		for Commit in Commits {
			AssertThrows(Commit)
			AssertExact(Long . "|1|0|before", _HTT_Shown(), "a listener that fails takes the text back whole " . A_Index)
		}
		Desk.Mirror := (Effect) => 0, _PrefixPrivateResidue := false, TypedWordWithheld := false
		Told := []
		_HTT_Set("x ab")
		_HUI_With([[UpdateLastSentCharacter, (Char) => Told.Push(Char)]], () => _HSE_CommitTerminalRawOwner(_HTO_Owner(Desk, "RawEffect", { Ins: "raw" })))
		AssertExact("w 0 0", Told[1] . " " . _PrefixPrivateResidue . " " . TypedWordWithheld, "a text that is not private leaves nothing private")
	}
	_HNO_With(Desk, Body)
}
Test("dispatch edges: a long text keeps its end, and comes back whole when refused (dispatch-edges)", _HDE_LongTexts)

; Keys other than text, or an action: the word typed before is gone.
_HDE_WordGone() {
	Desk := _HTO_Desk(), Left := []
	Body() {
		_HTT_Set("x ab")
		_HSE_CommitTerminalOwner(_HTO_Owner(Desk, "OnlyText", false), "")
		_HSE_ApplyActionEntryEffect(_HNO_Spec(), Map("text", "out", "tail", ""))
	}
	_HTO_With(Desk, () => _HUI_With([[TypedWord_Leave, (Caret) => Left.Push(Caret)]], Body))
	AssertExact("gone gone", _HUI_Join(Left, " "))
}
Test("dispatch edges: after other keys no word is under the caret (dispatch-edges)", _HDE_WordGone)





; =================================
; =================================
; ======= 2/ Another output =======
; =================================
; =================================

_HDE_Successor() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, _HSE_TerminalReplayPending
		Other := Map("Pending", false)
		; Refused keys: the output leaves its place, or finds another one there.
		Asked := []
		Refuse(Next) => (Id, Port) => (Asked.Push(Port), IsObject(Next) ? _HDE_Own(Next) : 0, false)
		for Next in [0, Other] {
			Kept := Next, Desk.Hold := false
			for Begin in [() => _HSE_BeginOwnedTerminalTransaction(_HTO_Owner(Desk, "Port", "my port")), () => (Owner := _HNO_Owner(Desk), Owner["Port"] := "my port", _HSE_BeginOwnedNotepadTransaction(Owner, (*) => 0))] {
				Run := Begin, _HDE_Own(0)
				AssertExact(0, _HUI_With([[LLM_NavEventOwner_BeginTerminalCapture, Refuse(Kept)]], Run))
				AssertTrue(_HSE_TerminalOwner == Kept, "the place is free, or stays the other's")
			}
		}
		AssertExact("my port|my port|my port|my port", _HUI_Join(Asked))
		Desk.Hold := true
		for End in [(Owner) => _HSE_FinishTerminalOwner(Owner, false), _HSE_RejectTerminalOwner] {
			_HTT_Set("x ab"), _HDE_Own(Other)
			End(_HTO_Owner(Desk))
			AssertTrue(_HSE_TerminalOwner == Other)
			Own := _HTO_Owner(Desk), _HDE_Own(Own), End(Own)
			AssertExact(0, _HSE_TerminalOwner)
		}
		Released := []
		_HUI_With([[LLM_NavEventOwner_ReleaseTerminalCapture, (Id, Committed, Port) => (Released.Push(Port), false)]], () => _HSE_ReleaseTerminalCapture(_HTO_Owner(Desk, "Port", "my port", "TrailingText", "cd"), false))
		AssertExact("my port||0", Released[1] . "|" . _HSE_TerminalReplayPending["TrailingText"] . "|" . _HSE_TerminalReplayPending["UserCodeOwned"], "an output given up has no letters to give back")
		_HSE_TerminalReplayPending := 0
	}
}
_HDE_Own(Owner) {
	global _HSE_TerminalOwner := Owner
}
Test("dispatch edges: an output never takes the place of the next one (dispatch-edges)", _HDE_Successor)

_HDE_StillCurrent() {
	Desk := _HTO_Desk()
	_HTO_With(Desk, Body)
	Body() {
		_HTT_Set("x ab"), Owner := _HTO_Owner(Desk), _HDE_Own(Owner), _HTT_Set("other")
		AssertExact("0 0", _HSE_EmitOwnedTerminalBurst(Owner, "k") . " " . Desk.Sent.Length, "a key is not sent to a text that changed")
	}
	Waits := []
	_HTO_Play(_HTO_Desk(), 0, "DelayFn", (Wait, Length) => Waits.Push(Wait))
	AssertTrue(Waits.Length > 0 && Waits[1] == 3, "the keys go at the pace of this output")
}
Test("dispatch edges: each key is sent at its pace, while its text is there (dispatch-edges)", _HDE_StillCurrent)





; =============================
; =============================
; ======= 3/ In Notepad =======
; =============================
; =============================

_HDE_NotepadLog() {
	Desk := _HTO_Desk(), Failed := "error HSE: Notepad expansion did not complete its canonical commit: "
	Body() {
		AssertThrows(() => _HSE_BeginOwnedNotepadTransaction(_HNO_Owner(Desk), 5))
		AssertExact(Failed . "the native text sender is not callable.", _HDE_Lines(Desk))
		_HSE_BeginOwnedNotepadTransaction(_HNO_Owner(Desk), (*) => 0), Desk.Calls.Length := 0
		_HSE_BeginOwnedNotepadTransaction(_HNO_Owner(Desk), (*) => 0)
		AssertExact(Failed . "another hotstring output owns completion.", _HDE_Lines(Desk))
		_HDE_Own(0)
		End(Undo, Done, Reason*) {
			Owner := _HNO_Owner(Desk), Owner["Committed"] := Done
			if Undo
				Owner["UndoRestore"] := true
			_HSE_CompleteNotepadOwner(Owner, Done, Reason*)
			return _HDE_Lines(Desk)
		}
		AssertExact("", End(false, true), "a done edit has nothing to say")
		AssertExact("", End(true, true))
		AssertExact("error HSE: Undo: restoring the trigger in Notepad failed (closed); the context is reset.", End(true, false, "closed"))
		AssertExact("error HSE: Undo: restoring the trigger in Notepad failed (not committed); the context is reset.", End(true, false))
	}
	_HNO_With(Desk, () => _HDE_Told(Desk, Body))
}
Test("dispatch edges: the log says why Notepad was not changed (dispatch-edges)", _HDE_NotepadLog)

; An empty output opens no word, even for an entry whose text would.
_HDE_NotepadEmpty() {
	Desk := _HTO_Desk(), Known := []
	Desk.Mirror := (Effect) => Known.Push(Effect.KnownBoundaryAfter)
	Body() {
		for Text in ["", "out"] {
			Owner := _HNO_Owner(Desk), Owner["OpensWord"] := true, Owner["PlainInsertedText"] := Text
			_HDE_Own(Owner)
			_HNO_Held(_HSE_CommitNotepadOwner.Bind(Owner))
		}
	}
	_HNO_With(Desk, Body)
	AssertExact("0 1", _HUI_Join(Known, " "))
}
Test("dispatch edges: an empty output in Notepad opens no word (dispatch-edges)", _HDE_NotepadEmpty)





; ==================================
; ==================================
; ======= 4/ What is decided =======
; ==================================
; ==================================

_HDE_Plans() {
	Show(Request) {
		Text := ""
		for Name, Value in Request
			Text .= Name . "=" . (Value is Map ? "{" . Show(Value) . "}" : Value) . " "
		return Text
	}
	Body() {
		Plan := (Spec, End, Nbsp, Force, Cascade, OnScreen*) => _HSE_ExpansionPlan(Spec, "out", End, Nbsp, Force, Cascade, OnScreen*)
		AssertExact("consume_terminator=0 event_len=1 event_on_screen=1 final_result=1 nbsp_stripped=1 path=terminator replacement=out terminator=. trigger_len=2 ", Plan(_HNO_Spec("FinalResult", true), ".", 1, false, ""))
		AssertExact("cascade={final_result=1 replacement=far tail= trigger_len=5 } consume_terminator=0 event_len=0 event_on_screen=1 final_result=0 nbsp_stripped=0 path=auto replacement=out terminator= trigger_len=2 ",
			Plan(_HNO_Spec(), "", 0, false, { Replacement: "far", ExtraCodepoints: 3, FinalResult: true }))
		Act(End, OnScreen) => _HSE_ActionEntryExpansionPlan(_HNO_Spec("EntryAction", Map("erase_trigger", true)), "out", End, 1, true, OnScreen)
		AssertExact("consume_terminator=1 erase_trigger=1 event_len=1 event_on_screen=0 event_text=. nbsp_stripped=1 output=out path=terminator terminator=. trigger_len=2 ", Act(".", false))
		AssertExact("consume_terminator=1 erase_trigger=1 event_len=0 event_on_screen=1 event_text= nbsp_stripped=1 output=out path=auto terminator= trigger_len=2 ", Act("", true))
	}
	_HUI_With([[HSE_PlanBuild, Show], [HSE_ActionEntryPlan, Show]], Body)
}
Test("dispatch edges: the edit is asked with all that decides it (dispatch-edges)", _HDE_Plans)

_HDE_Cases() {
	Say(Trigger, Typed, More*) {
		Answer := _HSE_PrepareDispatchDecision(_HRR_Object("Trigger", Trigger, "Length", StrLen(Trigger), "Replacement", "out", "PreviewOutput", "seen", "CaseConform", true, More*), Typed, "")
		return IsObject(Answer) ? Answer.Replacement . " " . Answer.PreviewOutput : "none"
	}
	AssertExact("OUT SEEN", Say("ab", "xAB"), "the last letters are the trigger")
	AssertExact("none", Say("ab", "b"), "less than the trigger was typed")
	AssertExact("OUT SEEN", Say("1a", "1A"))
	AssertExact("Out Seen", Say("1a", "1A", "ConformOneChar", true), "one letter alone is a capital, not a word in capitals")
}
Test("dispatch edges: the text follows the case of what was typed (dispatch-edges)", _HDE_Cases)

_HDE_Outputs() {
	global HSE_Undoable
	Desk := _HTO_Desk(), Told := [], Owners := []
	Desk.Mirror := (Effect) => Told.Push(Effect.InsertedText)
	_HDR_With(Desk, () => (_HDO_Fire(Desk, _HNO_Spec()), _HDO_Fire(Desk, _HDO_Raw(_HDO_Edit()))))
	AssertExact("out raw", _HUI_Join(Told, " "), "the predictions follow each edit")
	Cleared := ""
	_HDR_With(Desk, () => (HSE_Undoable := "old", HSE_DispatchMatch("", ""), Cleared := HSE_Undoable))
	AssertExact("", Cleared, "the undo of the one before ends")
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe"
	Take(More*) => (_HDR_With(Desk, () => _HUI_With([[_HSE_BeginOwnedTerminalTransaction, (Owner, *) => (Owners.Push(Owner), false)]], () => _HDO_Fire(Desk, _HNO_Spec(More*)))), Owners[Owners.Length])
	Owner := Take()
	AssertExact("ab||0", Owner["Trigger"] . "|" . Owner["Section"] . "|" . Owner.Has("UserCodeOwned"))
	Owner := Take("Waited", { Trigger: "zz" }, "Section", "s", "UserCodeGeneration", 3)
	AssertExact("zz|s|1", Owner["Trigger"] . "|" . Owner["Section"] . "|" . Owner["UserCodeOwned"])
}
Test("dispatch edges: the predictions, the undo and the terminal are told of each output (dispatch-edges)", _HDE_Outputs)

_HDE_Withheld() {
	global _HSE_SecureFieldProbe, _ALTGR_KANA_FIXUP
	Saved := [_HSE_SecureFieldProbe, IsSet(_ALTGR_KANA_FIXUP) ? _ALTGR_KANA_FIXUP : 0], Calls := []
	_HSE_SecureFieldProbe := 0
	try {
		for Answer in ["withheld", false]
			AssertExact(Answer, _HUI_With([[SFD_WithholdsExpansion, ((Given) => Given).Bind(Answer)]], HSE_ExpansionWithheld), "the field in front says")
		Fakes := [[KS_AltGrKeyName, () => "AltGr"], [TapHoldSendWithOwnedKeyUp, _HUI_Note(Calls, "own", "sent")], [TapHoldSendWithKeyUp, _HUI_Note(Calls, "lift", "sent")]]
		for Kana in [true, false] {
			_ALTGR_KANA_FIXUP := Kana
			AssertExact("sent", _HUI_With(Fakes, () => _HSE_SendWithAltGrUp("send")))
		}
		AssertExact("lift:AltGr|send;own:AltGr|send", _HUI_Join(Calls, ";"), "only a layout whose AltGr changes every letter has it lifted")
	} finally _HSE_SecureFieldProbe := Saved[1], _ALTGR_KANA_FIXUP := Saved[2]
}
Test("dispatch edges: a password field and a held AltGr are asked about first (dispatch-edges)", _HDE_Withheld)

_HDE_Captures() {
	global _AHK_SendEvent, _AHK_InputHookFactory, _HSE_BurstInputHook
	Saved := [_AHK_SendEvent, _AHK_InputHookFactory, _HSE_BurstInputHook], Typed := [], Options := []
	Capture := { Input: "ab", EndReason: "" }
	Capture.DefineProp("Stop", { Call: (This) => This.Input .= "c" })
	Make(Given) {
		Options.Push(Given)
		Hook := {}
		Hook.DefineProp("KeyOpt", { Call: (*) => 0 })
		return Hook
	}
	_AHK_SendEvent := (Keys) => Typed.Push(Keys), _AHK_InputHookFactory := Make, _HSE_BurstInputHook := 0
	try {
		_HSE_ReleaseBurstCapture(Capture)
		AssertExact("{Text}ab {Text}c", _HUI_Join(Typed, " "), "a key struck as the capture stops is typed too")
		_HSE_BurstCaptures()
		AssertTrue(Options[1] ~= "^I\d+ L1023 B0$", "every length, and a Backspace is a key of its own: " . Options[1])
	} finally _AHK_SendEvent := Saved[1], _AHK_InputHookFactory := Saved[2], _HSE_BurstInputHook := Saved[3]
}
Test("dispatch edges: what is typed during a burst comes after it (dispatch-edges)", _HDE_Captures)





; =======================
; =======================
; ======= 5/ Undo =======
; =======================
; =======================

_HDE_Restored() {
	global HSE_MAX_BUFFER_LEN, HSE_StartIsLineStart, HSE_FinalNoOpPending
	Sent := [], Layer := [], Seen := ""
	Body() {
		global HSE_StartIsLineStart, HSE_FinalNoOpPending
		HSE_StartIsLineStart := true, HSE_FinalNoOpPending := true
		_HSE_ApplyRestoredBuffer({ BufferBeforeTrigger: _HAL_Repeat("y", HSE_MAX_BUFFER_LEN), Restored: "abcdef", BoundaryBefore: true })
		Seen := StrLen(HSE_Buffer) . " " . SubStr(HSE_Buffer, -7) . " " . HSE_StartIsLineStart . " " . HSE_FinalNoOpPending
	}
	_HTT_With(() => _HUI_With([[UpdateLastSentCharacter, (Char) => Sent.Push(Char)], [TypographyLayer_Undone, (Text) => Layer.Push(Text)], [_PrefixSetBuffer, (*) => 0]], Body))
	AssertExact(HSE_MAX_BUFFER_LEN . " yabcdef 0 0", Seen)
	AssertExact("cdef", _HUI_Join(Sent, ""), "as many characters as a delay looks back at")
	AssertExact("abcdef", _HUI_Join(Layer))
	_HTT_With(() => (_HTT_Set("x out"), _HSE_RememberUndoRecord(1, "x b", true, { ClearAll: false, InsertedText: "out", DeleteFromEnd: 1, EndCharText: "", IsPrivate: false }, 70, "atomic"),
		Seen := IsObject(HSE_Undoable) ? HSE_Undoable.Trigger : ""))
	AssertExact("b", Seen, "a trigger of one letter comes back too")
}
Test("dispatch edges: the line reads as before after an undo (dispatch-edges)", _HDE_Restored)

_HDE_UndoLog() {
	Try_(Now, More*) {
		Desk := _HTO_Desk(), Lines := ""
		Body() {
			global HSE_BackspaceRestoreWindowMs
			_HTT_Set("x out")
			HSE_UndoExpansion(_HUB_Undo(More*), , , , Now)
			Lines := _HDE_Lines(Desk)
		}
		_HUB_With(Desk, () => _HDE_Told(Desk, () => _HUI_With([[_HSE_SendOwnedBurst, (Burst, Private, What) => Desk.Calls.Push("debug sent " . Burst . " " . What)]], Body)))
		return Lines
	}
	Late := "debug HSE: Undo: the Backspace came after the undo window; it deletes a character."
	AssertExact(Late, Try_(1501))
	AssertExact("debug HSE: Undo: 2 Backspace step(s) in a other host. / debug sent {BackSpace 2}{Text}ab Undo", Try_(1500), "a text erased by hand has its own window")
	Why := []
	_HUI_With([[TypedWord_Restored, () => 0], [_PrefixInvalidateInputContext, (*) => 0], [_LSCResetFrom, (*) => 0], [LLM_Bridge_OnUnknownEdit, (Text) => Why.Push(Text)]], () => _HSE_ResetUndoContext(true))
	AssertExact("Backspace undo", Why[1])
}
Test("dispatch edges: the log says what an undo erased, or that it came late (dispatch-edges)", _HDE_UndoLog)

; Notepad replaces the text itself; a terminal erases it key by key.
_HDE_UndoRoutes() {
	Owners := []
	Take := (Owner, *) => (Owners.Push(Owner), true)
	Desk := _HTO_Desk()
	Body() {
		for Route in ["notepad", "terminal"]
			_HSE_UndoThroughOwner(_HUB_Undo("Route", Route), 7, "ou", Map("Hwnd", 70, "Pid", 80))
	}
	_HUB_With(Desk, () => _HUI_With([[_HSE_BeginOwnedNotepadTransaction, Take], [_HSE_BeginOwnedTerminalTransaction, Take]], Body))
	AssertExact("2 1|7 1", Owners[1]["Backspaces"] . " " . Owners[1]["UndoRestore"] . "|" . Owners[2]["Backspaces"] . " " . Owners[2]["UndoRestore"])
	; Each owner carries the privacy of the text it restores, as an expansion owner does.
	Private() {
		for Route in ["notepad", "terminal"]
			_HSE_UndoThroughOwner(_HUB_Undo("Route", Route, "IsPrivate", true), 7, "ou", Map("Hwnd", 70, "Pid", 80))
	}
	_HUB_With(_HTO_Desk(), () => _HUI_With([[_HSE_BeginOwnedNotepadTransaction, Take], [_HSE_BeginOwnedTerminalTransaction, Take]], Private))
	AssertExact("0 0 1 1", Owners[1].Get("IsPrivate", "none") . " " . Owners[2].Get("IsPrivate", "none") . " "
		. Owners[3].Get("IsPrivate", "none") . " " . Owners[4].Get("IsPrivate", "none"), "the privacy of the undo record")
}
Test("dispatch edges: an undo erases as its application needs (dispatch-edges)", _HDE_UndoRoutes)
