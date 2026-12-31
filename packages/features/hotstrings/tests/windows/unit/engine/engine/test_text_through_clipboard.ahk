; tests/unit/hotstrings/engine/engine/test_text_through_clipboard.ahk

; ==============================================================================
; MODULE: Text Typed Through the Clipboard
; DESCRIPTION:
; How a text reaches an application by paste, when it is typed instead, and
; what is given back to the user's clipboard after each step that can fail.
; ==============================================================================

#Requires AutoHotkey v2.0

; A clipboard and a window in front of it, whose every step is noted in Calls.
_HTX_Desk() {
	return { Calls: [], Owner: 7, Busy: false, Image: false, Window: 70, Control: 80, Pid: 90, Saved: "old", Sequence: 5, Written: true, Owned: 5,
		Readers: true, Debt: false, Send: (Keys) => 0 }
}

_HTX_With(Desk, Body) {
	global _SendHook
	Note(Name, Answer) => (Args*) => (Desk.Calls.Push(Name . (Args.Length ? " " . _HUI_Join(Args) : "")), Answer is Func ? Answer.Call(Args*) : Answer)
	; These two write in their caller's variable, which only a function that declares
	; it can: they replace the call itself.
	Save(Self, Token, &Captured) {
		Desk.Calls.Push("save " . Token)
		if Desk.Saved == ""
			return false
		Captured := Map("saved", Desk.Saved)
		return true
	}
	Write(Self, Captured, Text, &Sequence) {
		Desk.Calls.Push("write " . Captured["saved"] . "|" . Text)
		Sequence := Desk.Owned
		return Desk.Written
	}
	Saved := _SendHook
	_SendHook := 0
	CB_SavePlainSnapshot.DefineProp("Call", { Call: Save }), CB_WritePlainSnapshot.DefineProp("Call", { Call: Write })
	try return _HUI_With([[WIGetForegroundHwnd, () => Desk.Window], [WIGetFocusedControlToken, () => Desk.Control], [WinGetPID, (Which) => Desk.Pid],
		[CB_TryBeginPasteTransaction, (Name) => (Desk.Calls.Push("begin " . Name), Desk.Owner)], [CB_IsBusy, () => Desk.Busy], [CB_HasImage, () => Desk.Image],
		[CB_EndOwnedTransaction, Note("end", true)], [CB_Read, Note("read", "")], [CB_AwaitPasteReaders, () => (Desk.Calls.Push("readers " . (A_IsCritical ? 1 : 0)), Desk.Readers)], [CB_GetSequenceNumber, () => Desk.Sequence],
		[CB_DescribeClipboardHolder, () => Map("summary", "someone", "process", "")], [CB_HasRestoreDebtForOwner, (Token) => Desk.Debt],
		[CB_RestorePlainSnapshotEventually, Note("restore", true)], [CapsWordAutoOffObserveOutput, Note("shown", 0)],
		[TextSender_SendBatch, (Keys) => (Desk.Calls.Push("send " . Keys . " " . (A_IsCritical ? 1 : 0)), Desk.Send.Call(Keys))],
		[SetTimer, (Fn, Delay) => (Desk.Timer := Fn, Desk.Calls.Push("timer " . Delay))], [LoggerWarn, Note("warned", 0)], [LoggerError, Note("error", 0)]], Body)
	finally {
		_SendHook := Saved
		CB_SavePlainSnapshot.DeleteProp("Call"), CB_WritePlainSnapshot.DeleteProp("Call")
	}
}

; What one SendInstant answers and does, with the wording of a log left out.
_HTX_Run(Desk, Args*) {
	Answer := _HTX_With(Desk, () => SendInstant(Args*))
	Text := Answer
	for Call in Desk.Calls
		Text .= " / " . (Call ~= "^(warned|error)" ? RegExReplace(Call, " .*") : Call)
	Desk.Calls := []
	return Text
}





; ==========================
; ==========================
; ======= 1/ A paste =======
; ==========================
; ==========================

_HTX_Pastes() {
	global SEND_INSTANT_PASTE_DELAY_MS
	Desk := _HTX_Desk(), Wait := "timer -" . SEND_INSTANT_PASTE_DELAY_MS
	Before := "begin hotstring_send_instant / read / save 7 / write old|text / "
	Seen := _HTX_Run(Desk, "text", "{BackSpace 2}")
	AssertTrue(Seen == "1 / " . Before . Wait . " / readers 1 / send {BackSpace 2}^v 1 / " . Wait . " / shown text",
		"the clipboard goes back a whole delay after the paste was sent: " . Seen)
	Desk.Timer.Call()
	AssertTrue(_HTX_With(Desk, () => (Desk.Timer.Call(), _HUI_Join(Desk.Calls))) == "restore old|5|7|hotstring_send_instant", _HUI_Join(Desk.Calls))
	Desk := _HTX_Desk()
	AssertTrue(InStr(_HTX_Run(Desk, "text"), "send ^v 1") > 0, "without anything to erase")
}
Test("text by paste: the clipboard is taken, pasted from and given back (text-through-clipboard)", _HTX_Pastes)

_HTX_Typed() {
	for Name in ["Owner", "Busy", "Image"] {
		Ends := Name == "Owner" ? "" : "end 7 / "
		Seen := _HTX_Run(_HTX_Closed(Name), "text", "{BackSpace}")
		AssertTrue(Seen == "1 / begin hotstring_send_instant / " . Ends . "send {BackSpace}{Text}text 1 / shown text", Name . ": " . Seen)
		Seen := _HTX_Run(_HTX_Closed(Name), "text", "", unset, false)
		AssertTrue(Seen == "0 / begin hotstring_send_instant" . (Ends == "" ? "" : " / end 7"), "a caller that forbids typing: " . Seen)
		Desk := _HTX_Closed(Name)
		Desk.Send := _HOR_Throw
		Seen := _HTX_Run(Desk, "text")
		AssertTrue(Seen == "0 / begin hotstring_send_instant / " . Ends . "send {Text}text 1 / error", Name . " and a send that fails: " . Seen)
	}
}
Test("text by paste: a clipboard in use is left alone and the text typed (text-through-clipboard)", _HTX_Typed)

; A desk whose clipboard cannot be taken, for the reason Name.
_HTX_Closed(Name) {
	Desk := _HTX_Desk()
	Desk.%Name% := Name == "Owner" ? 0 : true
	return Desk
}

_HTX_Hooked() {
	global _SendHook
	Saved := _SendHook, Calls := []
	try {
		for Row in [["", "1 | SendInstant|a|b / shown a"], [true, "1 | SendInstant|a|b / shown a"], [false, "0 | SendInstant|a|b"]] {
			Calls.Length := 0
			_SendHook := ((Answer, Args*) => (Calls.Push(_HUI_Join(Args)), Answer)).Bind(Row[1])
			Answer := _HUI_With([[CapsWordAutoOffObserveOutput, (Text) => Calls.Push("shown " . Text)]], () => SendInstant("a", "b"))
			AssertTrue(Answer . " | " . _HUI_Join(Calls, " / ") == Row[2], Answer . " | " . _HUI_Join(Calls, " / "))
		}
		_SendHook := _HOR_Throw
		AssertTrue(SendInstant("a") == false, "a send that fails is no send")
	} finally _SendHook := Saved
}
Test("text by paste: a refused send says so (text-through-clipboard)", _HTX_Hooked)





; ====================================
; ====================================
; ======= 2/ A step that fails =======
; ====================================
; ====================================

_HTX_Failures() {
	Begin := "0 / begin hotstring_send_instant / read", Timer := " / write old|text / timer -200 / readers 1", Undo := " / timer 0 / restore old|5|7|hotstring_send_instant_rollback / error"
	for Row in [["Saved", "", Begin . " / save 7 / end 7 / warned"], ["Written", false, Begin . " / save 7 / write old|text / warned / end 7"],
			["Readers", false, Begin . " / save 7" . Timer . Undo . " / end 7"], ["Sequence", 6, Begin . " / save 7" . Timer . Undo . " / end 7"],
			["Send", _HOR_Throw, Begin . " / save 7" . Timer . " / send ^v 1" . Undo . " / end 7"],
			["Owned", 0, Begin . " / save 7 / write old|text / error / end 7"]] {
		Desk := _HTX_Desk()
		Desk.%Row[1]% := Row[2]
		Seen := _HTX_Run(Desk, "text")
		AssertTrue(Seen == Row[3], Row[1] . ": " . Seen)
	}
	Desk := _HTX_Desk()
	Desk.Readers := false, Desk.Debt := true
	Seen := _HTX_Run(Desk, "text")
	AssertTrue(Seen == Begin . " / save 7" . Timer . Undo, "a clipboard still owed keeps its owner: " . Seen)
}
Test("text by paste: a step that fails pastes nothing and gives the clipboard back (text-through-clipboard)", _HTX_Failures)

; The window changes when the step Name runs.
_HTX_Leaving() {
	Begin := "0 / begin hotstring_send_instant"
	for Row in [["read ", Begin . " / read / end 7"], ["save 7", Begin . " / read / save 7 / end 7"],
			["readers 1", Begin . " / read / save 7 / write old|text / timer -200 / readers 1 / timer 0 / restore old|5|7|hotstring_send_instant_rollback / error / end 7"]]
		for Field in ["Window", "Control", "Pid"] {
			Desk := _HTX_Desk()
			Desk.Calls.DefineProp("Push", { Call: _HTX_LeaveAt.Bind(Desk, Trim(Row[1]), Field) })
			Seen := _HTX_Run(Desk, "text")
			AssertTrue(Seen == Row[2], Field . " at " . Row[1] . ": " . Seen)
		}
	for Name in ["Owner", "Busy"] {
		Desk := _HTX_Closed(Name)
		Desk.Calls.DefineProp("Push", { Call: _HTX_LeaveAt.Bind(Desk, "begin hotstring_send_instant", "Window") })
		Seen := _HTX_Run(Desk, "text")
		AssertTrue(Seen == Begin . (Name == "Owner" ? "" : " / end 7"), "typed in no other window: " . Seen)
	}
}
Test("text by paste: a window left meanwhile receives nothing (text-through-clipboard)", _HTX_Leaving)

_HTX_LeaveAt(Desk, Step, Field, This, Call) {
	Array.Prototype.Push.Call(This, Call)
	if Call == Step
		Desk.%Field% += 1
}

_HTX_Targets() {
	Desk := _HTX_Desk()
	_HTX_With(Desk, Body)
	Body() {
		Target := _SendInstantCaptureTarget()
		AssertTrue(Target.Count == 3 && Target["hwnd"] == 70 && Target["control"] == 80 && Target["pid"] == 90)
		AssertTrue(_SendInstantTargetCurrent(Target) == true)
		AssertTrue(_SendInstantTargetCurrent(0) == false)
		for Field in ["Window", "Control", "Pid"] {
			Kept := Desk.%Field%
			Desk.%Field% := Kept + 1
			AssertTrue(_SendInstantTargetCurrent(Target) == false, "another " . Field)
			AssertTrue(SendInstant("text", "", Target) == false, "an older target is never replaced by the window in front")
			Desk.%Field% := 0
			AssertFalse(IsObject(_SendInstantCaptureTarget()), "no " . Field)
			AssertTrue(_SendInstantTargetCurrent(Target) == false)
			AssertTrue(SendInstant("text") == false)
			Desk.%Field% := Kept
		}
		AssertEqual(0, Desk.Calls.Length, "nothing was touched")
		for Row in [[() => true, 1], [() => false, 0], [5, 0]] {
			Target["admission"] := Row[1]
			AssertTrue(_SendInstantTargetCurrent(Target) == Row[2])
		}
		Generation := KS_GetPhysicalInputGeneration()
		_HUI_With([[KS_GetPhysicalInputGeneration, () => Generation]], Admitted)
		Admitted() {
			Waiting := _SendInstantCaptureAdmittedTarget()
			AssertTrue(_SendInstantTargetCurrent(Waiting) == true)
			Generation += 1
			AssertTrue(_SendInstantTargetCurrent(Waiting) == false, "a key pressed meanwhile")
			Generation -= 1
			Suspend(true)
			try {
				AssertTrue(_SendInstantTargetCurrent(Waiting) == false, "a pause meanwhile")
				AssertTrue(_SendInstantCaptureAdmittedTarget() == 0)
			} finally Suspend(false)
			Desk.Window := 0
			AssertTrue(_SendInstantCaptureAdmittedTarget() == 0)
		}
	}
	_HTX_With(_HTX_Desk(), () => _HUI_With([[WinGetPID, _HOR_Throw]], () => AssertTrue(_SendInstantCaptureTarget() == 0, "a window already closed")))
	Turn := 0
	_HTX_With(_HTX_Desk(), () => _HUI_With([[WIGetForegroundHwnd, () => (Turn += 1) == 1 ? 70 : 71]], () => AssertTrue(_SendInstantCaptureTarget() == 0, "left while it was read")))
}
Test("text by paste: the target is one window, field and program (text-through-clipboard)", _HTX_Targets)
