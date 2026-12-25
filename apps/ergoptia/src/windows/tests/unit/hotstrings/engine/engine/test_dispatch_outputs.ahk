; tests/unit/hotstrings/engine/engine/test_dispatch_outputs.ahk

; ==============================================================================
; MODULE: Outputs of the Dispatch
; DESCRIPTION:
; Which way an entry goes out when it types by itself, when nothing records the
; keys, when a longer hotstring may still come and when its text is typed in
; steps, what the logs say of it, and what a claimed output gives back.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body as _HDR_With does, with no recorder of the keys and the senders noted.
_HDO_Really(Desk, Body) {
	Unhooked() {
		global _SendHook
		_SendHook := 0
		return Body.Call()
	}
	return _HDR_With(Desk, () => _HUI_With([[_HSE_SendBurstUnpaced, (Burst) => Desk.Calls.Push("burst " . Burst . (A_IsCritical ? "" : " open"))]], Unhooked))
}

; Fires Spec after « x ab » and tells the answer, what is known and what was done.
_HDO_Fire(Desk, Spec, EndChar := "", More*) {
	global TypedWordWithheld
	_HTT_Set("x ab" . EndChar, true)
	Verdict := HSE_DispatchMatch(Spec, EndChar, &Effect, More*)
	Desk.Effect := Effect
	Desk.Withheld := TypedWordWithheld
	return (IsObject(Verdict) ? "pending" : Verdict) . " «" . _HTT_Shown() . "» " . _HTO_Told(Desk)
}

; An entry whose own code types: it answers Edit, or runs it.
_HDO_Raw(Edit, More*) => _HNO_Spec("RawCallback", true, "SupportsPreparation", true, "Callback", (EndChar, Only := false) => Edit is Func ? Edit.Call(EndChar, Only) : Edit, More*)

_HDO_FireRaw(Desk, Edit, More*) => _HDR_With(Desk, () => _HDO_Fire(Desk, _HDO_Raw(Edit, More*)))

_HDO_Edit(More*) => _HRR_Object("Prepared", true, "Ok", true, "Bs", 1, "Ins", "raw", More*)





; ======================================
; ======================================
; ======= 1/ An entry that types =======
; ======================================
; ======================================

_HDO_RawSends() {
	Later := " / bubble 1 / later -60 / later -60"
	Known(Effect) => IsObject(Effect) ? _HUI_Join([Effect.IsPrivate, Effect.ClearAll, Effect.DeleteFromEnd, Effect.InsertedText, Effect.EndCharEmitted, Effect.KnownBoundaryAfter]) : Effect
	for Row in [[_HDO_Edit(), [], "1 «x araw|1|0|» noted / suppress 1 / mark hotstring|0" . Later, "0|0|1|raw|0|0"],
			[_HDO_Edit("Ins", "raw."), ["IsPrivate", true], "1 «x araw.|1|0|» noted / suppress 1 / mark hotstring|1" . Later, "1|0|1|raw.|0|1"],
			[_HDO_Edit("Bs", 0), [], "1 «x abraw|1|0|» noted / suppress 1 / mark hotstring|0" . Later, "0|0|0|raw|0|0"],
			[_HDO_Edit("Ins", ""), [], "1 «x a|1|0|» noted / suppress 1 / mark hotstring|0" . Later, "0|0|1||0|0"],
			[{ Ok: 1, Bs: 1 }, [], "1 «x a|1|0|» noted / suppress 1 / mark hotstring|0" . Later, "0|0|1||0|0"],
			[_HDO_Edit("Bs", 9), [], "1 «raw|1|0|» noted / suppress 1 / mark hotstring|0 / warn 4" . Later, "0|0|4|raw|0|0"],
			[_HDO_Edit("Bs", 0, "Ins", ""), [], "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / suppress 0 / clear 44", 0],
			[_HDO_Edit("Ok", false), [], "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / suppress 0 / clear 44", 0],
			[_HDO_Edit("Ok", "1"), [], "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / suppress 0 / clear 44", 0],
			["", [], "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / suppress 0 / clear 44", 0]] {
		Desk := _HTO_Desk()
		Seen := _HDO_FireRaw(Desk, Row[1], Row[2]*) . "|" . Desk.Withheld
		AssertExact(Row[3] . "|" . (Row[2].Length > 0), Seen, "answer " . A_Index)
		AssertExact(String(Row[4]), String(Known(Desk.Effect)), "edit " . A_Index)
	}
	for Spec in [_HNO_Spec("RawCallback", true), _HNO_Spec("RawCallback", true, "Callback", 0)] {
		Desk := _HTO_Desk(), Desk.Entry := Spec
		AssertExact("0 «x ab|1|0|» noted", _HDR_Fire(Desk), "an entry with no code to run")
	}
	Desk := _HTO_Desk(), Desk.Valid := false
	AssertExact("0 «x ab|1|0|» noted", _HDR_With(Desk, () => _HDO_Fire(Desk, _HDO_Raw(_HDO_Edit()))), "nowhere to type")
}
Test("dispatch outputs: an entry that types says what it changed (dispatch-outputs)", _HDO_RawSends)

_HDO_RawLongText() {
	global HSE_MAX_BUFFER_LEN
	Long := _HTT_Repeat("y", HSE_MAX_BUFFER_LEN)
	Desk := _HTO_Desk()
	Kept := 0
	_HDR_With(Desk, () => (_HDO_Fire(Desk, _HDO_Raw(_HDO_Edit("Ins", Long))), Kept := HSE_Buffer))
	AssertExact(Long, Kept, "only the end of a long text is known")
}
Test("dispatch outputs: a long text of an entry is not kept whole (dispatch-outputs)", _HDO_RawLongText)

_HTT_Repeat(Char, Count) {
	Text := ""
	loop Count
		Text .= Char
	return Text
}

_HDO_RawInTerminal() {
	Delay := TimingsGet("debounce", "terminal_hotstring_key_delay_ms")
	Head := "noted / suppress 1 / mark hotstring|"
	Terminal(More*) {
		Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe"
		loop More.Length // 2
			Desk.%More[2 * A_Index - 1]% := More[2 * A_Index]
		return Desk
	}
	Desk := Terminal(), Edit := _HDO_Edit()
	_HDR_With(Desk, Typed)
	Typed() {
		global _HSE_TerminalOwner, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, _PrefixInputContextGeneration, _PrefixDeferredGeneration, _HSE_TerminalOwnerSerial
		Before := _HSE_TerminalOwnerSerial
		AssertExact("pending «x ab|1|0|» " . Head . "1 / hold / later -" . Delay, _HDO_Fire(Desk, _HDO_Raw(Edit, "Section", "s", "IsPrivate", true)))
		Owner := _HSE_TerminalOwner
		for Field, Value in Map("Id", Before + 1, "Pending", true, "Backspaces", 1, "EraseUnits", 1, "PlainInsertedText", "raw", "OnlyText", true, "RawEffect", Edit, "DelayMs", Delay, "BufferSnapshot", "x ab",
				"Hwnd", 70, "Pid", 80, "RegistryGeneration", HSE_RegistryGeneration, "DecisionGeneration", HSE_RuntimeDecisionGeneration, "InputGeneration", _PrefixInputContextGeneration,
				"LifecycleGeneration", _PrefixDeferredGeneration, "Trigger", "ab", "ReplacementForLog", "raw", "HType", "kind", "Category", "cat", "Section", "s", "IsPrivate", true, "SyntheticOwner", 44)
			AssertTrue(Owner[Field] == Value, Field)
		Desk.Later.Call()
		AssertExact("SendTerminalResult|{BackSpace}{Text}raw|0 open / last w / effect / row ab|raw|kind|cat|s|1 / suppress 0 / clear 44 / release 1", _HTO_Told(Desk))
		AssertExact("x araw|1|0|", _HTT_Shown())
		Bare := _HDO_Raw(Edit), Bare.DeleteProp("Trigger")
		_HSE_DispatchTerminalRawCallback(Bare, "", Map("Hwnd", 70, "Pid", 80))
		AssertTrue(_HSE_TerminalOwner["Trigger"] == "" && _HSE_TerminalOwner["Section"] == "" && _HSE_TerminalOwner["IsPrivate"] == false)
	}
	; Asked for the text first, it is told the key that completed it.
	Desk := Terminal(), Asked := []
	_HDR_With(Desk, () => _HDO_Fire(Desk, _HDO_Raw((Args*) => (Asked.Push(_HUI_Join(Args)), Edit)), "."))
	AssertExact(".|1", _HUI_Join(Asked, "/"))
	Desk := Terminal()
	Seen := _HDR_With(Desk, () => (_HTT_Set("x ab"), _HSE_DispatchTerminalRawCallback(_HDO_Raw(Edit), "", Map("Hwnd", 70, "Pid", 80), (Run, Wait) => (Run.Call(), true), (Keys) => (Desk.Calls.Push("own " . Keys), true))))
	AssertTrue(Seen == true && InStr(_HTO_Told(Desk), "own {BackSpace}{Text}raw") > 0, "answered once it is typed")
	for Row in [[_HOR_Throw, "0 «x ab|1|0|» noted / error"], [_HDO_Edit("Ok", false), "0 «x ab|1|0|» noted"], [_HDO_Edit("Bs", 0, "Ins", ""), "0 «x ab|1|0|» noted"], ["", "0 «x ab|1|0|» noted"]] {
		Desk := Terminal()
		AssertExact(Row[2], _HDO_FireRaw(Desk, Row[1]), "refusal " . A_Index)
	}
	Desk := Terminal("Hold", false)
	AssertExact("0 «x ab|1|0|» " . Head . "0 / hold / suppress 0 / clear 44", _HDR_With(Desk, () => _HDO_Fire(Desk, _HDO_Raw(Edit))))
	Desk := Terminal()
	Seen := _HDR_With(Desk, () => (_HTT_Set("x ab"), _HSE_DispatchTerminalRawCallback(_HDO_Raw(Edit), "", Map("Hwnd", 70, "Pid", 80), _HOR_Throw)))
	AssertTrue(Seen == false && SubStr(_HTO_Told(Desk), -StrLen("release 0 / error")) == "release 0 / error", "a timer that fails")
	Desk := _HTO_Desk(), Desk.Exe := "notepad.exe", Given := 0
	Seen := _HDR_With(Desk, () => _HDO_Fire(Desk, _HDO_Raw(Edit), "", false, (Args*) => Given := Args))
	AssertExact("pending «x ab|1|0|» " . Head . "0 / hold", Seen)
	AssertTrue(Given[1] == "raw" && Given[2]["deleted_text"] == "b", "in Notepad, one edit")
}
Test("dispatch outputs: an entry that types does it as a terminal and Notepad need (dispatch-outputs)", _HDO_RawInTerminal)





; ===================================
; ===================================
; ======= 2/ With no recorder =======
; ===================================
; ===================================

_HDO_RealKeys() {
	global _HSE_TerminalOwner
	Desk := _HTO_Desk()
	Seen := _HDO_Really(Desk, () => _HDO_Fire(Desk, _HNO_Spec()))
	AssertTrue(InStr(Seen, "1 «x out|1|0|» noted / suppress 1 / mark hotstring|0 / burst {BackSpace 2}{Text}out / last t") == 1, Seen)
	Desk := _HTO_Desk(), Desk.Inline := true
	_HDO_Really(Desk, InBrowser)
	InBrowser() {
		_HUI_With([[HSE_InlineCompletionSchedule, (Owner, Host, Run, Wait) => (Desk.Calls.Push("asked " . Host["Hwnd"]), Desk.Later := Run, true)]], () => _HDO_Fire(Desk, _HNO_Spec()))
		Desk.Later.Call()
		Seen := _HTO_Told(Desk)
		AssertTrue(InStr(Seen, "burst {BackSpace}{BackSpace}{Text}out open / undo 2|x ab|1|70|atomic") == 0 && InStr(Seen, "burst {BackSpace}{BackSpace}{Text}out") == 1, "in an address bar: " . Seen)
	}
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe"
	_HDO_Really(Desk, () => _HUI_With([[SendEvent, (Keys) => Desk.Calls.Push("keys " . Keys)]], InTerminal))
	InTerminal() {
		_HDO_Fire(Desk, _HNO_Spec())
		Desk.Later.Call()
		AssertTrue(InStr(_HTO_Told(Desk), "keys {BackSpace}{BackSpace}{Text}out / ") == 1, "in a terminal")
	}
	Desk := _HTO_Desk()
	_HDO_Really(Desk, Edits)
	Edits() {
		AssertTrue(_HSE_SendOwnedBurst("{BackSpace}", true, "Undo") == true)
		AssertExact("suppress 1 / mark hotstring|1 / burst {BackSpace} / later -60 / later -60", _HTO_Told(Desk))
	}
}
Test("dispatch outputs: the keys go to the application (dispatch-outputs)", _HDO_RealKeys)

_HDO_OwnEdit() {
	Said := []
	Desk := _HTO_Desk()
	_HDR_With(Desk, () => _HUI_With([[LoggerError, (Module, Words, Args*) => Said.Push(Format(Words, Args*))]], Body))
	Body() {
		AssertTrue(_HSE_SendOwnedBurst("k", false, "Undo") == true && Said.Length == 0)
		AssertExact("suppress 1 / mark hotstring|0 / SendFinalResult|k|0 / later -60 / later -60", _HTO_Told(Desk))
		Desk.Send := (*) => false
		AssertTrue(_HSE_SendOwnedBurst("k", false, "Undo") == false)
		Desk.Send := _HOR_Throw
		AssertTrue(_HSE_SendOwnedBurst("k", false, "Erase") == false)
		AssertExact("Undo: the edit was not sent (send refused); the context is reset.|Erase: the edit was not sent (Error); the context is reset.", _HUI_Join(Said))
	}
}
Test("dispatch outputs: an edit that is not sent says why (dispatch-outputs)", _HDO_OwnEdit)

_HDO_Claims() {
	Desk := _HTO_Desk(), Timers := []
	_HTO_With(Desk, () => _HUI_With([[SetTimer, (Fn, Delay) => (Timers.Push(Fn), Desk.Calls.Push("later " . Delay))]], Body))
	Body() {
		AssertEqual(44, _HSE_ClaimOutput(true))
		AssertExact("suppress 1 / mark hotstring|1", _HTO_Told(Desk))
		AssertTrue(_HUI_With([[KL_MarkSynthetic, _HOR_Throw]], () => _HSE_ClaimOutput(false)) == 0, "metrics that fail do not stop the text")
		_HTO_Told(Desk)
		_HSE_ReleaseOutput(44, false)
		AssertExact("suppress 0 / clear 44", _HTO_Told(Desk))
		_HSE_ReleaseOutput(45, true)
		AssertExact("later -" . HSE_SUPPRESS_RELEASE_DELAY_MS . " / later -" . HSE_SUPPRESS_RELEASE_DELAY_MS, _HTO_Told(Desk))
		for Turn in Timers
			Turn.Call()
		AssertExact("suppress 0 / clear 45", _HTO_Told(Desk), "once the keys have passed")
	}
}
Test("dispatch outputs: what is typed is claimed, then given back (dispatch-outputs)", _HDO_Claims)





; =====================================
; =====================================
; ======= 3/ What the logs hold =======
; =====================================
; =====================================

_HDO_Logs() {
	Noted := [], Desk := _HTO_Desk()
	_HUI_With([[HotPath_RecordLatency, (Args*) => Noted.Push(_HUI_Join(Args))]], () => _HSE_NoteRefusal("preflight"))
	AssertExact("HSE.Refused.preflight|0|5", _HUI_Join(Noted, " "))
	Noted.Length := 0
	Slow := [HotPath_LogIfSlow, (Name, Started, Detail := "") => Noted.Push(Name . (Started > 0 ? " " : " never ") . Detail)]
	_HDR_With(Desk, () => _HUI_With([Slow], () => (_HDO_Fire(Desk, _HNO_Spec()), _HDO_Fire(Desk, _HDO_Raw(_HDO_Edit())))))
	AssertExact("HSE.Preflight |HSE.OutputHost raw=false|HSE.NativeSend branch=atomic|HSE.OutputHost raw=true", _HUI_Join(Noted))
	Noted.Length := 0
	Trace := [LoggerDebug, (Module, Words, Args*) => Noted.Push(Module . ": " . Format(Words, Args*))]
	for On in [false, true] {
		Desk.Traced := On
		_HDR_With(Desk, () => _HUI_With([Trace, [LoggerIsDebugEnabled, () => Desk.Traced]], () => _HDO_Fire(Desk, _HNO_Spec("CaseConform", true), "!")))
	}
	AssertExact("HSEFire: FIRE trigger=2 char(s) end=1 char(s) bs=3 conform=1 burst=23 char(s).", _HUI_Join(Noted))
}
Test("dispatch outputs: the logs tell how long and how many, never the text (dispatch-outputs)", _HDO_Logs)

_HDO_Failures() {
	Said := [], Desk := _HTO_Desk()
	Tell := [LoggerError, (Module, Words, Args*) => Said.Push(Format(Words, Args*))]
	Within(Exe, Send, Body) {
		Desk.Exe := Exe, Desk.Send := Send
		_HDR_With(Desk, () => _HUI_With([Tell], Body))
		Text := _HUI_Join(Said)
		Said.Length := 0
		return Text
	}
	Typed := () => _HDO_Fire(Desk, _HNO_Spec())
	AssertExact("Atomic expansion injection failed: busy", Within("app.exe", _HOR_Throw, Typed))
	AssertExact("Terminal expansion scheduling failed: busy", Within("WindowsTerminal.exe", (*) => true, () => _HUI_With([[SetTimer, _HOR_Throw]], Typed)))
	AssertExact("Terminal raw callback preparation failed: busy.", Within("WindowsTerminal.exe", (*) => true, () => _HDO_Fire(Desk, _HDO_Raw(_HOR_Throw))))
	AssertExact("Terminal raw callback scheduling failed: busy.", Within("WindowsTerminal.exe", (*) => true, () => _HUI_With([[SetTimer, _HOR_Throw]], () => _HDO_Fire(Desk, _HDO_Raw(_HDO_Edit())))))
}
Test("dispatch outputs: a failure names its step (dispatch-outputs)", _HDO_Failures)





; ========================================
; ========================================
; ======= 4/ Longer, steps, action =======
; ========================================
; ========================================

; What HSE_LongerTake answers for « ab » typed over a shorter hotstring.
_HDO_Longer(Desk, Kept, Body) {
	Win := { Record: { Raw: "x ab", Boundary: true } }
	Plan(Won, Replacement, EndChar, Nbsp, Chain) => (Desk.Calls.Push("over " . Replacement . "|" . EndChar . "|" . Nbsp . "|" . (IsObject(Chain) ? "chain" : Chain)),
		{ Kept: Kept, Letters: { Raw: "x ab" }, ExtraCodepoints: 2, ExtraUnits: 2, FinalResult: false, Replacement: Kept . Replacement })
	return _HDR_With(Desk, () => _HUI_With([[HSE_LongerTake, (Spec) => Win], [HSE_LongerPlan, Plan], [HSE_LongerWait, (*) => Desk.Calls.Push("wait")], [_HSE_PlanCascade, (*) => ""], [HSE_LongerNote, (Args*) => 0],
		[_HSE_RememberUndoRecord, (Args*) => 0], [HsTplDispatch, (Spec, Args*) => (Desk.Calls.Push("template " . _HUI_Join(Args)), "begun")]], Body))
}

_HDO_OverShorter() {
	Run := Map("action", "copy", "erase_trigger", true)
	for Row in [["", [], "1 «out|1|0|» noted / over out|.|0| / suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 5}{Text}out.|0"],
			["k", [], "1 «kout|1|0|» noted / over out|.|0| / suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 5}{Text}kout.|0"],
			["", ["EntryAction", Run], "1 «|0|0|» noted / over out|.|0| / suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 5}{Text}out.|0"],
			["", ["EntryAction", Map("action", "copy", "erase_trigger", false)], "1 «|0|0|» noted / over out|.|0| / suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 0}{Text}out|0"],
			["k", ["EntryAction", Run], "0 «x ab.|1|0|» noted / over out|.|0|"], ["k", ["OnlyText", false], "0 «x ab.|1|0|» noted / over out|.|0|"],
			["", ["OnlyText", false], "1 «|0|0|» noted / over out|.|0| / suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 5}out.|0"],
			["", ["EntryTemplate", { a: 1 }], "begun «x ab.|1|0|» noted / over |.|0| / template .|0|1|2"], ["k", ["EntryTemplate", { a: 1 }], "0 «x ab.|1|0|» noted / over |.|0|"]] {
		Desk := _HTO_Desk()
		Seen := _HDO_FireLonger(Desk, Row[1], Row[2]*)
		AssertTrue(InStr(StrReplace(Seen, "out.|1|0|»", "out|1|0|»"), Row[3], true) == 1, "over " . A_Index . ": " . Seen)
	}
}
_HDO_FireLonger(Desk, Kept, More*) => _HDO_Longer(Desk, Kept, () => _HDO_Fire(Desk, _HNO_Spec(More*), "."))
Test("dispatch outputs: a longer hotstring takes the place of a shorter one (dispatch-outputs)", _HDO_OverShorter)

_HDO_Waits() {
	Told := []
	Wait(Spec, Text, EndChar, Nbsp, Back) => (Told.Push(_HUI_Join([Text, EndChar, Nbsp, Back])), true)
	Fire(EndChar, Consumed, More*) {
		Desk := _HTO_Desk(), Told.Length := 0
		Seen := _HDR_With(Desk, () => _HUI_With([[HSE_LongerWait, Wait], [HsTplDispatch, (*) => "begun"]], () => _HDO_Fire(Desk, _HNO_Spec(More*), EndChar, Consumed)))
		return SubStr(Seen, 1, InStr(Seen, " ") - 1) . " " . _HUI_Join(Told, "/")
	}
	AssertExact("1 ", Fire(".", false), "a text can be taken back")
	AssertExact("0 out|.|0|.", Fire(".", false, "OnlyText", false))
	AssertExact("0 out|.|0|", Fire(".", true, "OnlyText", false), "a key not typed back is not waited with")
	AssertExact("0 out||0|", Fire("", false, "EntryAction", Map("action", "copy", "erase_trigger", true)))
	AssertExact("0 out||0|", Fire("", false, "EntryTemplate", { a: 1 }))
	AssertExact("1 ", Fire("", false, "EntryAction", 0, "EntryTemplate", ""), "no action and no template")
	Desk := _HTO_Desk(), Given := 0
	Seen := _HDR_With(Desk, () => _HUI_With([[HsTplDispatch, (Args*) => (Given := Args, "begun")]], () => _HDO_Fire(Desk, _HNO_Spec("EntryTemplate", { a: 1 }), ".", true, , , false)))
	AssertTrue(InStr(Seen, "begun ") == 1 && Given[2] == "." && Given[3] == true && Given[4] == false && Given[5] == 0, "a template runs on its own turn")
}
Test("dispatch outputs: what cannot be taken back waits for the next key (dispatch-outputs)", _HDO_Waits)

_HDO_Steps() {
	global _HSE_TerminalOwner
	Steps := [Map("text", "a"), Map("text", "b")], Rule := 0
	Desk := _HTO_Desk()
	Stepped(Body) => _HDR_With(Desk, () => _HUI_With([[HSE_InsertionSteps, (Given, Text, Only) => (Rule := Given, Desk.Calls.Push("steps " . Text . "|" . Only), Steps)], [InsertionPolicyTypedKeys, (Given) => (Given == Steps ? "{typed}" : "")]], Body))
	Stepped(Text)
	Text() {
		AssertExact("pending «x ab.|1|0|» noted / suppress 1 / mark hotstring|0 / steps out|1 / hold / later -1", _HDO_Fire(Desk, _HNO_Spec(), "."))
		Owner := _HSE_TerminalOwner
		AssertTrue(Owner["InsertionRule"] == Rule && Owner["InsertionSteps"] == Steps && Owner["InsertionTail"] == "." && Owner["UndoRoute"] == "atomic", "typed in steps by its owner")
	}
	Seen := Stepped(() => _HDO_Fire(Desk, _HNO_Spec("EntryAction", Map("action", "copy", "erase_trigger", true)), "!"))
	AssertTrue(InStr(Seen, "SendFinalResult|{BackSpace 3}{typed}{!}|0") > 0, "the text before an action stays one burst: " . Seen)
	for Exe in ["WindowsTerminal.exe", "notepad.exe"] {
		Desk := _HTO_Desk(), Desk.Exe := Exe
		Stepped(() => (_HDO_Fire(Desk, _HNO_Spec(), "", false, (*) => 0), AssertFalse(_HSE_TerminalOwner.Has("InsertionSteps"), Desk.Exe)))
	}
}
Test("dispatch outputs: a text typed in steps has its own owner (dispatch-outputs)", _HDO_Steps)

_HDO_ActionTurn() {
	global _HSE_EntryActionHook
	Desk := _HTO_Desk(), Ran := []
	_HDR_With(Desk, Body)
	Body() {
		_HSE_EntryActionHook := 0
		_HUI_With([[TimerArmOneShotMs, (Fn, Delay) => (Ran.Push(Delay), Fn.Call())], [WorkflowsRunEntryAction, (Fields) => Ran.Push(Fields["action"])]], () => _HSE_ScheduleEntryAction(Map("action", "copy")))
	}
	AssertExact("1|copy", _HUI_Join(Ran), "once the key is over")
}
Test("dispatch outputs: an action runs after the key that asked it (dispatch-outputs)", _HDO_ActionTurn)
