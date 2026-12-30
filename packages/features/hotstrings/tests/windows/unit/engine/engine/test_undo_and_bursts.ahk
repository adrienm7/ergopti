; tests/unit/hotstrings/engine/engine/test_undo_and_bursts.ahk

; ==============================================================================
; MODULE: The Backspace That Undoes, and the Keys Held During a Burst
; DESCRIPTION:
; When a Backspace right after an expansion brings the trigger back, what it
; types in each kind of application, and how the keys pressed while a text is
; being sent are typed after it.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with an expansion of « ab » into « out » just typed after « x ».
_HUB_With(Desk, Body) {
	_HDR_With(Desk, () => _HUI_With([[_PrefixEnsureInputContext, (*) => !Desk.HasOwnProp("Moved")], [HSE_BackspaceFamilyOfFocus, (Token, Class) => "other"], [TypedWord_Restored, () => Desk.Calls.Push("word back")],
		[_PrefixInvalidateInputContext, (Token, Word, Line := false, Caret := "") => (Desk.Calls.Push("context " . Word . "|" . Caret), _HTT_Set("", Word))],
		[LLM_Bridge_OnUnknownEdit, (Why) => Desk.Calls.Push("ai unsure")], [LoggerInfo, (Source, Text, Args*) => Desk.Calls.Push("info " . _HUI_Join(Args))], [LoggerDebug, (*) => 0],
		[HSE_BackspaceRestoreEnabledCurrent, () => !Desk.HasOwnProp("Off")], [_PrefixSetBuffer, (Text) => (Desk.Calls.Push("bubble " . Text), 0)]], Body))
}

_HUB_Undo(More*) {
	global _PrefixInputContextGeneration, _PrefixFocusedControlToken
	Undo := { Trigger: "ab", Restored: "ab", CommittedTick: 1000, BufferBeforeTrigger: "x ", BoundaryBefore: true, Typed: "out", IsPrivate: false, BufferAfter: "x out",
		InputGeneration: _PrefixInputContextGeneration, FocusToken: _PrefixFocusedControlToken, Hwnd: 70, Route: "atomic", WindowMs: 500 }
	loop More.Length // 2
		Undo.%More[2 * A_Index - 1]% := More[2 * A_Index]
	return Undo
}

; Undoes at Now; the answer, what is known after, and what was done.
_HUB_Try(Desk, Now, More*) {
	Text := ""
	_HUB_With(Desk, Body)
	Body() {
		_HTT_Set("x out", false)
		Undo := _HUB_Undo(More*)
		if Desk.HasOwnProp("Change")
			Desk.Change.Call(Undo)
		Text := HSE_UndoExpansion(Undo, , (Args*) => Desk.Asked := Args, Desk.HasOwnProp("Scheduler") ? Desk.Scheduler : 0, Now) . " «" . _HTT_Shown() . "» " . _HTO_Told(Desk)
	}
	return Text
}





; =============================
; =============================
; ======= 1/ The record =======
; =============================
; =============================

_HUB_Remembers() {
	_HTT_With(Body)
	Body() {
		global HSE_Undoable, HSE_BackspaceRestoreEnabled, _PrefixInputContextGeneration, _PrefixFocusedControlToken
		Kept := HSE_BackspaceRestoreEnabled, HSE_BackspaceRestoreEnabled := true
		Effect(More*) => _HRR_Object("ClearAll", false, "InsertedText", "out", "DeleteFromEnd", 2, "EndCharText", "", "IsPrivate", false, More*)
		Read(Units, Before, Told, Letters := "") {
			_HTT_Set("x out"), HSE_Undoable := "old"
			_HSE_RememberUndoRecord(Units, Before, true, Told, 70, "atomic", Letters)
			return IsObject(HSE_Undoable) ? _HUI_Join([HSE_Undoable.Trigger, HSE_Undoable.Restored, HSE_Undoable.BufferBeforeTrigger, HSE_Undoable.BoundaryBefore, HSE_Undoable.Typed, HSE_Undoable.IsPrivate]) : HSE_Undoable
		}
		try {
			Began := A_TickCount
			AssertTrue(Read(2, "x ab", Effect()) == "ab|ab|x |1|out|0", Read(2, "x ab", Effect()))
			AssertTrue(HSE_Undoable.BufferAfter == "x out" && HSE_Undoable.InputGeneration == _PrefixInputContextGeneration && HSE_Undoable.FocusToken == _PrefixFocusedControlToken
				&& HSE_Undoable.Hwnd == 70 && HSE_Undoable.Route == "atomic" && HSE_Undoable.CommittedTick >= Began && HSE_Undoable.CommittedTick <= A_TickCount)
			AssertTrue(Read(3, "x ct★", Effect("DeleteFromEnd", 3)) == "ct★|ct|x |1|out|0", "the magic key is no text")
			AssertTrue(Read(2, "x ab.", Effect("DeleteFromEnd", 3, "EndCharText", ".", "IsPrivate", true)) == "ab|ab.|x |1|out|1", "the punctuation comes back too")
			AssertTrue(Read(2, "zz", Effect("DeleteFromEnd", 2), { Raw: "yabc", Boundary: false, TriggerUnits: 3, Delete: 3 }) == "abc|abc|y|0|out|0", "the letters a longer one had")
			AssertTrue(Read(2, "ab", Effect()) == "ab|ab||1|out|0")
			for Row in [[0, "x ab", Effect()], [2, "x ab", Effect("ClearAll", true)], [2, "x ab", Effect("InsertedText", "")], [2, "a", Effect()], [3, "x ab", Effect()]]
				AssertTrue(Read(Row[1], Row[2], Row[3]) == "", "nothing to undo " . A_Index)
			HSE_BackspaceRestoreEnabled := false
			AssertTrue(Read(2, "x ab", Effect()) == "", "turned off")
		} finally HSE_BackspaceRestoreEnabled := Kept, HSE_Undoable := ""
		_HTRR_Refuses("Error", "which terminator", () => _HSE_RememberUndoRecord(2, "x ab", true, {}, 70, "atomic"), "an edit that does not say")
		for Row in [[{ Replacement: "out", Length: 2 }, 1, 3], [{ Replacement: () => "now", Length: 2 }, 0, 0], [{ Replacement: "out", Length: 2, UserCodeGeneration: 1 }, 0, 0],
				[{ Replacement: "out", Length: 2, KeepsUndo: false }, 0, 0], [{ Replacement: "out", Length: 2, KeepsUndo: true }, 0, 2]]
			AssertTrue(_HSE_UndoTriggerUnits(Row[1], Row[2]) == Row[3], "units " . A_Index)
	}
	for Row in [["notepad.exe", "notepad"], ["WindowsTerminal.exe", "terminal"], ["app.exe", "atomic"]]
		AssertTrue(_HSE_UndoRoute(Map("Valid", true, "Exe", Row[1], "Title", "")) == Row[2])
}
Test("backspace undo: what an expansion replaced is remembered (undo-and-bursts)", _HUB_Remembers)





; ===========================
; ===========================
; ======= 2/ The undo =======
; ===========================
; ===========================

_HUB_Undoes() {
	Back := " / word back / context 1|undone / last none / ai unsure / bubble ab / last x / last   / last a / last b / info 2"
	Sends := "suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 2}{Text}ab|0 / later -60 / later -60"
	Seen := _HUB_Try(_HTO_Desk(), 1200)
	AssertTrue(Seen == "1 «x ab|1|0|» " . Sends . Back, "the first Backspace took one letter already: " . Seen)
	Seen := _HUB_Try(_HTO_Desk(), 1500, "Typed", "o", "Restored", "", "BoundaryBefore", false)
	AssertTrue(Seen == "1 «x |0|0|» word back / context 1|undone / last none / ai unsure / bubble  / last x / last   / info 0", "nothing to send: " . Seen)
	Seen := _HUB_Try(_HTO_Desk(), 1000, "Typed", "o")
	AssertTrue(InStr(Seen, "SendFinalResult|{Text}ab|0") > 0, Seen)
	Seen := _HUB_Try(_HTO_Desk(), 1000, "Restored", "")
	AssertTrue(InStr(Seen, "SendFinalResult|{BackSpace 2}|0") > 0, Seen)
	Undone := []
	Seen := _HUB_Try(_HTO_Desk(), 1000, "IsPrivate", true, "OnUndone", () => Undone.Push(1))
	AssertTrue(Undone.Length == 1 && InStr(Seen, "mark hotstring|1") > 0 && SubStr(Seen, -5) == "info ", "a private one is not described: " . Seen)
	Seen := _HUB_Try(_HTO_Desk(), 1000, "Restored", "a😀")
	AssertTrue(InStr(Seen, "last a / last 😀 / info 2") > 0, "a character of two units is one: " . Seen)
	for Answer in [(*) => false, _HOR_Throw] {
		Desk := _HTO_Desk(), Desk.Send := Answer
		Seen := _HUB_Try(Desk, 1000)
		AssertTrue(Seen == "1 «|0|0|» " . Sends . " / error / word back / context 0|gone / last none / ai unsure", "a refused one leaves an unknown text: " . Seen)
	}
}
Test("backspace undo: the trigger comes back in place of the text (undo-and-bursts)", _HUB_Undoes)

_HUB_NotUndone() {
	global _PrefixInputContextGeneration, _PrefixFocusedControlToken
	for Row in [["late", 1501, [], 0], ["before", 999, [], 0], ["other text", 1000, ["BufferAfter", "x other"], 0], ["other capitals", 1000, ["BufferAfter", "x OUT"], 0], ["other window", 1000, ["Hwnd", 71], 0],
			["other kind", 1000, ["Route", "terminal"], 0], ["other field", 1000, ["FocusToken", "elsewhere"], 0], ["moved", 1000, ["InputGeneration", -5], 0], ["nothing typed", 1000, ["Typed", ""], 0]] {
		Seen := _HUB_Try(_HTO_Desk(), Row[2], Row[3]*)
		AssertTrue(Seen == "0 «x out|0|0|» ", Row[1] . ": " . Seen)
	}
	for Name in ["Off", "Moved"] {
		Desk := _HTO_Desk(), Desk.%Name% := true
		AssertTrue(_HUB_Try(Desk, 1000) == "0 «x out|0|0|» ", Name)
	}
	Desk := _HTO_Desk(), Desk.Valid := false
	AssertTrue(_HUB_Try(Desk, 1000) == "0 «x out|0|0|» ")
	Suspend(true)
	try AssertTrue(_HUB_Try(_HTO_Desk(), 1000) == "0 «x out|0|0|» ", "paused")
	finally Suspend(false)
	AssertTrue(HSE_UndoExpansion("") == false)
	Whole := _HUI_With([[HSE_BackspaceRestoreWindowMsCurrent, () => 100]], () => _HUB_TryWithout())
	AssertTrue(Whole == "10", "the user's own time unless the undo has one: " . Whole)
}
Test("backspace undo: too late or elsewhere, it deletes one character (undo-and-bursts)", _HUB_NotUndone)

_HUB_TryWithout() {
	Drop := (Undo) => Undo.DeleteProp("WindowMs")
	First := _HTO_Desk(), First.Change := Drop
	Second := _HTO_Desk(), Second.Change := Drop
	return SubStr(_HUB_Try(First, 1100), 1, 1) . SubStr(_HUB_Try(Second, 1101), 1, 1)
}

_HUB_Owned() {
	Delay := TimingsGet("debounce", "terminal_hotstring_key_delay_ms")
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe", Desk.Scheduler := (Run, Wait) => (Desk.Calls.Push("wait " . Wait), Run.Call(), true)
	Seen := _HUB_Try(Desk, 1000, "Route", "terminal")
	AssertTrue(Seen == "1 «x ab|1|0|» suppress 1 / mark hotstring|0 / word back / context 1|undone / last none / ai unsure / hold / wait " . Delay
		. " / SendTerminalResult|{BackSpace}{BackSpace}{Text}ab|0 open / bubble ab / last x / last   / last a / last b / info 2 / suppress 0 / clear 44 / release 1", "in a terminal: " . Seen)
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe", Desk.Hold := false
	Seen := _HUB_Try(Desk, 1000, "Route", "terminal")
	AssertTrue(SubStr(Seen, 1, 1) == 1 && SubStr(Seen, -StrLen("suppress 0 / clear 44 / error")) == "suppress 0 / clear 44 / error", "refused: " . Seen)
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe", Desk.Scheduler := _HOR_Throw
	AssertTrue(InStr(_HUB_Try(Desk, 1000, "Route", "terminal"), " / error") > 0)
	Desk := _HTO_Desk(), Desk.Exe := "notepad.exe"
	Seen := _HUB_Try(Desk, 1000, "Route", "notepad", "Typed", "o😀t")
	AssertTrue(Desk.Asked[1] == "ab" && Desk.Asked[2]["deleted_text"] == "o😀" && Desk.Asked[2]["erase_before"] == 2 && SubStr(Seen, -4) == "hold", "in Notepad, one edit: " . Seen)
}
Test("backspace undo: a terminal and Notepad get it their own way (undo-and-bursts)", _HUB_Owned)

_HUB_NotepadAnswers() {
	Desk := _HTO_Desk()
	_HUB_With(Desk, Body)
	Body() {
		global _HSE_TerminalOwner, _PrefixInputContextGeneration
		Settle := TimingsGet("debounce", "notepad_undo_settle_ms"), Retry := TimingsGet("debounce", "notepad_undo_retry_ms")
		Answered := [], Done := (Args*) => Answered.Push(_HUI_Join(Args)), Asked := []
		Send := (Text, Opts, Then) => Asked.Push([Text, Opts, Then])
		Owner := Map("Pending", true, "Committed", false)
		_HSE_UndoNativeSend(Send, Owner, A_TickCount, "ab", "opts", Done)
		AssertTrue(Asked[1][1] == "ab" && Asked[1][2] == "opts")
		Asked[1][3].Call(false, "busy")
		AssertTrue(_HTO_Told(Desk) == "later -" . Retry && Answered.Length == 0, "Notepad may be busy: asked again")
		Desk.Later.Call()
		AssertTrue(Asked.Length == 2)
		Asked[2][3].Call(true)
		AssertTrue(_HUI_Join(Answered, ";") == "1|" && _HTO_Told(Desk) == "")
		for Change in [Map("Pending", false), Map("Committed", true), Map("Recovered", true)] {
			Given := Owner.Clone()
			for Field, Value in Change
				Given[Field] := Value
			_HSE_UndoNativeSettled(Send, Given, A_TickCount, "ab", "opts", Done, false, "no")
			AssertTrue(_HTO_Told(Desk) == "" && Answered[Answered.Length] == "0|no", "a last word")
		}
		_HSE_UndoNativeSettled(Send, Owner, A_TickCount - Settle, "ab", "opts", Done, false, "late")
		AssertTrue(Answered[Answered.Length] == "0|late")
		; The edit once done.
		Fresh(Text := "x out") {
			_HTT_Set(Text)
			Made := _HSE_NewNotepadOwner(_HNO_Spec(), "out", "", 2, 2, Map("Hwnd", 70, "Pid", 80), 44, _HSE_CaptureNotepadDispatchState())
			_HSE_TerminalOwner := Made
			return Made
		}
		_HTRR_Refuses("Error", "requires a Critical", () => _HSE_CommitUndoNotepadOwner(Fresh(), _HUB_Undo()), "outside the edit")
		for Field in ["CompletionClaimed", "Committed"] {
			Made := Fresh(), Made[Field] := true
			_HTRR_Refuses("Error", "lost its owner", _HNO_Held.Bind(_HSE_CommitUndoNotepadOwner.Bind(Made, _HUB_Undo())), Field)
		}
		Made := Fresh(), _HTT_Set("x outz")
		_HTRR_Refuses("Error", "lost its owner", () => _HNO_Held(_HSE_CommitUndoNotepadOwner.Bind(Made, _HUB_Undo())), "one more letter")
		Made := Fresh(), _HTO_Told(Desk)
		Finish := _HNO_Held(_HSE_CommitUndoNotepadOwner.Bind(Made, _HUB_Undo()))
		AssertTrue(Made["Committed"] == true && _HTT_Shown() == "x ab|1|0|")
		_HTO_Told(Desk), Finish.Call()
		AssertTrue(_HTO_Told(Desk) == "info 2")
		for Row in [["x out", 0, "x ab|1|0|"], ["x ouT!", 0, "x ouT!|0|0|"], ["x out", 1, "x out|0|0|"]] {
			_HTT_Set(Row[1], false)
			_HSE_CommitUndoTerminalOwner(_HUB_Undo(), Map("InputGeneration", _PrefixInputContextGeneration - Row[2], "BufferSnapshot", "x out"), "")
			AssertTrue(_HTT_Shown() == Row[3], "what was typed since is kept: " . _HTT_Shown())
		}
	}
}
Test("backspace undo: Notepad is asked again while it is busy (undo-and-bursts)", _HUB_NotepadAnswers)





; =================================
; =================================
; ======= 3/ Keys meanwhile =======
; =================================
; =================================

; A held-key catcher that has Text, then More for each time it is read again.
_HUB_Catcher(Calls, Name, Text, More*) {
	Catcher := { Reads: 0, InProgress: false, EndReason: "Stopped", EndKey: "", EndMods: "" }
	Catcher.DefineProp("Input", { Get: (This) => (This.Reads += 1, _HUB_Joined(Text, More, This.Reads - 1)) })
	Catcher.DefineProp("Stop", { Call: (This) => Calls.Push("stop " . Name) })
	Catcher.DefineProp("Start", { Call: (This) => Calls.Push("start " . Name) })
	return Catcher
}

_HUB_Joined(Text, More, Turns) {
	loop Min(Turns, More.Length)
		Text .= More[A_Index]
	return Text
}

_HUB_Bursts() {
	global _HSE_BurstInputHook, _AHK_SendBatch, _AHK_SendEvent, _AHK_InputHookFactory, TAPHOLD_ROLL_REPLAY_SEND_LEVEL
	Saved := [_HSE_BurstInputHook, _AHK_SendBatch, _AHK_SendEvent, _AHK_InputHookFactory], Calls := []
	try {
		_AHK_SendBatch := (Keys) => (Calls.Push("send " . Keys . " " . A_KeyDelay . "|" . A_KeyDuration), "sent")
		_AHK_SendEvent := (Keys) => Calls.Push("key " . Keys . " " . (A_SendLevel == TAPHOLD_ROLL_REPLAY_SEND_LEVEL))
		One := _HUB_Catcher(Calls, "one", "ab", "c"), Two := _HUB_Catcher(Calls, "two", "")
		One.EndReason := "EndKey", One.EndKey := "Left", One.EndMods := ">^<!+#"
		_HSE_BurstInputHook := [One, Two]
		SetKeyDelay(7, 8)
		AssertTrue(_HSE_SendBurstUnpaced("out") == "sent" && A_KeyDelay == 7 && A_KeyDuration == 8, "the user's own delays are back")
		AssertTrue(_HUI_Join(Calls, " / ") == "start two / start one / send out -1|-1 / key {Text}ab 1 / key {Text}c 1 / stop one / key ^!+#{Left} 1 / stop two / stop one / stop two", _HUI_Join(Calls, " / "))
		Calls.Length := 0, Two.InProgress := true
		_HSE_SendBurstUnpaced("out")
		AssertTrue(_HUI_Join(Calls) == "send out -1|-1", "one burst inside another keeps the first's keys")
		AssertTrue(_HSE_BurstCaptureRunning([]) == false && _HSE_BurstCaptureRunning([One]) == false && _HSE_BurstCaptureRunning([One, Two]) == true)
		Two.InProgress := false, Calls.Length := 0, One := _HUB_Catcher(Calls, "one", "z"), _HSE_BurstInputHook := [One]
		_AHK_SendBatch := _HOR_Throw
		_HTRR_Refuses("Error", "busy", _HSE_SendBurstUnpaced.Bind("out"), "a send that fails")
		AssertTrue(_HUI_Join(Calls, " / ") == "start one / key {Text}z 1 / stop one / stop one" && A_KeyDelay == 7, "still gives the keys back: " . _HUI_Join(Calls, " / "))
		_AHK_SendBatch := (Keys) => 0
		AssertTrue(_HSE_SendInlineBurst("out") == true)
		Calls.Length := 0, _AHK_SendEvent := _HOR_Throw, SendLevel(1)
		try {
			_HTRR_Refuses("Error", "busy", _HSE_TypeHeldText.Bind("a"), "a key that fails")
			_HTRR_Refuses("Error", "busy", _HSE_TypeHeldKey.Bind("Left", ""), "a key that fails")
			AssertEqual(1, A_SendLevel, "the level is given back")
		} finally SendLevel(0)
		_HSE_TypeHeldText("")
		AssertEqual(0, Calls.Length)
		Made := []
		_HSE_BurstInputHook := 0
		_AHK_InputHookFactory := (Options) => (Made.Push(Options), _HUB_Optioned(Made))
		First := _HSE_BurstCaptures()
		AssertTrue(First.Length == HSE_BURST_CAPTURE_STAGES && _HSE_BurstCaptures() == First, "made once")
		AssertTrue(Made[1] == "I" . (TAPHOLD_ROLL_REPLAY_SEND_LEVEL + 1) . " " . HSE_BURST_CAPTURE_OPTIONS && Made[2] == HSE_BURST_HELD_NON_TEXT_KEYS . " +E +S", _HUI_Join(Made))
	} finally {
		_HSE_BurstInputHook := Saved[1], _AHK_SendBatch := Saved[2], _AHK_SendEvent := Saved[3], _AHK_InputHookFactory := Saved[4]
		SetKeyDelay(10, -1)
	}
}
Test("keys during a burst: they are typed after it, in their order (undo-and-bursts)", _HUB_Bursts)

_HUB_Optioned(Made) {
	Catcher := {}
	Catcher.DefineProp("KeyOpt", { Call: (This, Keys, Options) => Made.Push(Keys . " " . Options) })
	return Catcher
}

_HUB_Paced() {
	Calls := []
	Delays := (Delay, Duration) => Calls.Push("delay " . Delay . "|" . Duration)
	SetKeyDelay(7, 8)
	SendLevel(1)
	try _HUI_With([[_HSE_SendWithAltGrUp, (Send) => Send.Call()]], Body)
	finally SendLevel(0), SetKeyDelay(10, -1)
	Body() {
		AssertTrue(_HSE_SendTerminalPaced(2, "t", 3.7, (Keys) => (Calls.Push("send " . Keys . " " . A_SendLevel), "0"), Delays) == true)
		AssertTrue(_HUI_Join(Calls, " / ") == "delay 3|0 / send {BackSpace}{BackSpace}t 0 / delay 7|8" && A_SendLevel == 1, _HUI_Join(Calls, " / "))
		AssertTrue(_HSE_SendTerminalPaced(0, "t", 0, (Keys) => false, Delays) == false && Calls[4] == "delay 1|0")
		_HTRR_Refuses("Error", "busy", _HSE_SendTerminalPaced.Bind(0, "t", 1, _HOR_Throw, Delays), "a send that fails")
		AssertTrue(Calls[Calls.Length] == "delay 7|8" && A_SendLevel == 1)
		Seen := ""
		AssertTrue(_HUI_With([[SendEvent, (Keys) => Seen := Keys . " " . A_KeyDelay . "|" . A_KeyDuration]], () => _HSE_SendTerminalPaced(1, "t", 4)) == true && Seen == "{BackSpace}t 4|0", Seen)
		AssertTrue(A_KeyDelay == 7 && A_KeyDuration == 8)
	}
	for Row in [[2, "{BackSpace}{BackSpace}t"], [0, "t"], [-1, "t"], [1.9, "{BackSpace}t"]]
		AssertTrue(_HSE_BuildTerminalBurst(Row[1], "t") == Row[2])
}
Test("keys during a burst: a terminal gets them one by one (undo-and-bursts)", _HUB_Paced)

_HUB_MirrorsEffect() {
	global _LLM_Bridge_Active
	Saved := _LLM_Bridge_Active, Told := []
	Note(Name) => (Args*) => Told.Push(Name . " " . _HUI_Join(Args))
	Effect(More*) => _HRR_Object("DeleteFromEnd", 2, "InsertedText", "out", "IsPrivate", false, More*)
	try _HUI_With([[_LLM_Bridge_ApplyBufferEdit, Note("edit")], [LLM_Bridge_ReissueLiveAfterExpansion, Note("again")], [LLM_Bridge_MirrorAgentEdit, Note("agent")], [CapsWordAutoOffObserveOutput, Note("shown")]], Body)
	finally _LLM_Bridge_Active := Saved
	Body() {
		_HTRR_Refuses("Error", "requires a Critical", _HSE_MirrorCanonicalEffectToLlm.Bind(Effect()), "outside the edit")
		for Row in [[true, Effect(), "shown out/edit 2|out/again "], [true, Effect("IsPrivate", true), "shown out/edit /again "], [true, Effect("ClearAll", true), "shown out/edit /again "], [true, Effect("ClearAll", false), "shown out/edit 2|out/again "],
				[false, Effect(), "shown out/agent 2|out|0"], [false, Effect("IsPrivate", true), "shown out/agent 2|out|1"], [false, Effect("ClearAll", true), "shown out/agent 2|out|1"]] {
			Told.Length := 0, _LLM_Bridge_Active := Row[1]
			_HNO_Held(_HSE_MirrorCanonicalEffectToLlm.Bind(Row[2]))
			AssertTrue(_HUI_Join(Told, "/") == Row[3], "effect " . A_Index . ": " . _HUI_Join(Told, "/"))
		}
		for Wrong in [0, Effect("IsPrivate", "1"), Effect("IsPrivate", 2), { InsertedText: "", IsPrivate: 0 }, { DeleteFromEnd: 1, IsPrivate: 0 }, { DeleteFromEnd: 1, InsertedText: "" }]
			_HTRR_Refuses("Error", "requires DeleteFromEnd", _HNO_Held.Bind(_HSE_MirrorCanonicalEffectToLlm.Bind(Wrong)), "an incomplete edit")
	}
}
Test("expansion: the AI follows the edit, and forgets after a private one (undo-and-bursts)", _HUB_MirrorsEffect)
