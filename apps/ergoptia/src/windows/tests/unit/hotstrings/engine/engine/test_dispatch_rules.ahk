; tests/unit/hotstrings/engine/engine/test_dispatch_rules.ahk

; ==============================================================================
; MODULE: Rules of the Dispatch
; DESCRIPTION:
; When a matched hotstring is allowed to type, what exactly it sends in each kind
; of application, what is known and remembered after it, and how its own parts
; that fail leave the screen and the text alone.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the parts around the dispatch noted in Desk.Calls.
_HDR_With(Desk, Body) {
	global _HSE_SecureFieldProbe, HSE_Undoable, HSE_LongerRecord, HSE_LongerWin, HSE_LongerWaiting, HSE_TypoNbspStripped, _HSE_EntryActionHook, HSE_CascadeMaxArrows
	Saved := [_HSE_SecureFieldProbe, HSE_Undoable, HSE_LongerRecord, HSE_LongerWin, HSE_LongerWaiting, HSE_TypoNbspStripped, _HSE_EntryActionHook, HSE_CascadeMaxArrows]
	_HSE_SecureFieldProbe := () => Desk.HasOwnProp("Secure") && Desk.Secure, HSE_TypoNbspStripped := false, HSE_CascadeMaxArrows := 1
	_HSE_EntryActionHook := (Fields) => Desk.Calls.Push("action " . Fields["action"])
	Desk.Exe := Desk.HasOwnProp("Exe") ? Desk.Exe : "app.exe", Desk.Title := Desk.HasOwnProp("Title") ? Desk.Title : ""
	Desk.Send := Desk.HasOwnProp("Send") ? Desk.Send : (*) => true
	try return _HNO_With(Desk, () => _HUI_With([[OutputHostResolve, (*) => Map("Valid", Desk.Valid, "Hwnd", Desk.Window, "Pid", Desk.Pid, "Exe", Desk.Exe, "Class", "Main", "Title", Desk.Title)],
		[SetTimer, (Fn, Delay) => (Desk.Calls.Push("later " . Delay), Desk.Later := Fn)], [_ResetPrefixBuffer, (Keep := false) => Desk.Calls.Push("bubble " . Keep)],
		[HotPath_RecordLatency, (Name, Args*) => Desk.Calls.Push(Name)], [HotPath_LogIfSlow, (*) => 0], [LanguageConflicts_NoteFired, (Spec) => Desk.Calls.Push("noted")],
		[HSE_InlineCompletionWanted, (Host, Count) => Desk.HasOwnProp("Inline")], [HSE_InsertionSteps, (*) => 0], [HotstringPrefixWatcherClaimVisibleDecision, (*) => Desk.HasOwnProp("Visible") ? Desk.Visible : 0]],
		Run.Bind(Body)))
	finally {
		_HSE_SecureFieldProbe := Saved[1], HSE_Undoable := Saved[2], HSE_LongerRecord := Saved[3], HSE_LongerWin := Saved[4], HSE_LongerWaiting := Saved[5]
		HSE_TypoNbspStripped := Saved[6], _HSE_EntryActionHook := Saved[7], HSE_CascadeMaxArrows := Saved[8]
	}
	Run(Inner) {
		global _SendHook
		_SendHook := (Args*) => (Desk.Calls.Push(_HUI_Join(Args) . (A_IsCritical ? "" : " open")), Desk.Send.Call(Args*))
		return Inner.Call()
	}
}

; Fires an entry that replaces « ab » after « x »; the answer and what was done.
_HDR_Fire(Desk, EndChar := "", More*) {
	Text := ""
	_HDR_With(Desk, Body)
	Body() {
		_HTT_Set("x ab" . EndChar, true)
		Verdict := HSE_DispatchMatch(Desk.HasOwnProp("Entry") ? Desk.Entry : _HNO_Spec(More*), EndChar, &Effect)
		Text := (IsObject(Verdict) ? "pending" : Verdict) . " «" . _HTT_Shown() . "» " . _HTO_Told(Desk)
		Desk.Effect := Effect
	}
	return Text
}





; ============================
; ============================
; ======= 1/ The delay =======
; ============================
; ============================

_HDR_Delays() {
	global LastSentCharacterKeyTime, LastSentCharacterKeyComplex, HSE_ComplexKeyOverride
	Saved := [LastSentCharacterKeyTime, LastSentCharacterKeyComplex, HSE_ComplexKeyOverride]
	Wider := TimingsGet("hotstrings", "complex_key_delay_multiplier"), Carry := TimingsGet("hotstrings", "complex_key_carry_ms")
	LastSentCharacterKeyTime := Map("a", 1000, "B", 5000), LastSentCharacterKeyComplex := Map("a", false, "B", true), HSE_ComplexKeyOverride := false
	Read(Now, More*) {
		Spec := _HRR_Object("Length", 2, "Trigger", "ab", "TimeActivationSeconds", 1, "PrevCharKey", "a", More*)
		Allowed := _HSE_EvaluateTimeGate(Spec, "x ab", "", false, &Origin, &Duration, &Left, Now)
		AssertTrue(HSE_TimeGateExpired(Spec, "x ab", "", false, Now) == !Allowed)
		return Allowed . "|" . Origin . "|" . Duration . "|" . Left
	}
	try {
		AssertTrue(Read(1000) == "1|1000|1000|1000" && Read(1999) == "1|1000|1000|1" && Read(2000) == "1|1000|1000|0" && Read(2001) == "0|1000|1000|0", "to the millisecond")
		AssertTrue(Read(9000, "TimeActivationSeconds", 0) == "1|0|0|0" && Read(9000, "TimeActivationSeconds", -1) == "1|0|0|0", "no delay asked")
		AssertTrue(Read(1000, "TimeActivationSeconds", 1.0e300) == "0|0|0|0" && Read(1000, "PrevCharKey", "z") == "0|0|1000|0", "a delay or a time nobody knows")
		Without := { Length: 2, Trigger: "ab", TimeActivationSeconds: 1 }
		AssertTrue(HSE_TimeGateExpired(Without, "x ab", "", false, 1000) == true && HSE_TimeGateExpired({}, "", "", false, 1) == false && HSE_TimeGateExpired("", "", "") == false)
		HSE_ComplexKeyOverride := true
		AssertTrue(Read(1000 + 1000 * Wider) == "1|1000|" . 1000 * Wider . "|" . Read_Left(1000 * Wider, 1000 * Wider), "a key under Shift takes longer: " . Read(1000 + 1000 * Wider))
		AssertTrue(SubStr(Read(1501, "Category", "autocorrection"), 1, 1) == 1 && SubStr(Read(2001, "Category", "autocorrection"), 1, 1) == 0, "but not in autocorrection")
		HSE_ComplexKeyOverride := false
		; The letter as typed gives the time of an entry in any capitals.
		Conform(Text, EndChar, Nbsp, More*) {
			Spec := _HRR_Object("Length", 2, "Trigger", "ab", "TimeActivationSeconds", 1, "PrevCharKey", "a", "CaseConform", true, More*)
			_HSE_EvaluateTimeGate(Spec, Text, EndChar, Nbsp, &Origin, &Duration, &Left, 5000)
			return Origin
		}
		AssertTrue(Conform("x aB", "", false) == 5000 && Conform("x aB.", ".", false) == 5000 && Conform("x aB" . Chr(0xA0) . ":", ":", true) == 5000, "the last letter typed before the key")
		AssertTrue(Conform("Bx", "", false, "Star", true) == 5000 && Conform("B", "", false) == 1000, "or the entry's own when it is out of sight")
		LastSentCharacterKeyTime := 0
		AssertTrue(Read(1000) == "0|0|1000|0")
	} finally LastSentCharacterKeyTime := Saved[1], LastSentCharacterKeyComplex := Saved[2], HSE_ComplexKeyOverride := Saved[3]
	for Row in [[true, false, 9000, true, Wider], [true, false, 0, false, 1], [false, true, Carry, true, Wider], [false, true, Carry + 1, true, 1], [false, true, 0, false, 1], [false, false, 0, true, 1]]
		AssertTrue(HSE_ComplexDelayMultiplier(Row[1], Row[2], Row[3], Row[4]) == Row[5], "row " . A_Index)
	for Wrong in [[0.5, 0], [1, -1]]
		_HUI_With([[TimingsGet, ((Values, Group, Name) => Values[InStr(Name, "carry") ? 2 : 1]).Bind(Wrong)]],
			() => _HTRR_Refuses("ValueError", "out of range", HSE_ComplexDelayMultiplier.Bind(true, true, 0, true), "a wrong setting"))
	AssertTrue(_HUI_With([[TimingsGet, (Group, Name) => InStr(Name, "carry") ? 0 : 1]], HSE_ComplexDelayMultiplier.Bind(true, true, 0, true)) == 1)
}
Read_Left(Whole, Elapsed) => Whole - Elapsed
Test("dispatch delay: an entry typed too slowly does not fire (dispatch-rules)", _HDR_Delays)

_HDR_Decisions() {
	Logged := []
	_HUI_With([[LoggerError, (*) => Logged.Push(1)]], Body)
	Body() {
		Read(Spec, Text := "x ab", EndChar := "", Nbsp := false, Frozen*) {
			Decision := _HSE_PrepareDispatchDecision(Spec, Text, EndChar, Nbsp, Frozen*)
			return IsObject(Decision) ? _HUI_Join([Decision.ResolvedBase, Decision.Replacement, Decision.PreviewOutput, Decision.OnlyText, Decision.IsConform, Decision.GateOriginTick, Decision.GateDurationMs, Decision.RemainingMs]) : ""
		}
		Plain := _HNO_Spec()
		AssertTrue(_HSE_PrepareDispatchDecision(Plain, "x ab", "").Spec == Plain && Read(Plain) == "out|out||1|0|0|0|0", Read(Plain))
		AssertTrue(Read(_HNO_Spec("OnlyText", false, "PreviewOutput", "shown")) == "out|out|shown|0|0|0|0|0")
		Turns := []
		Dynamic := _HNO_Spec("Replacement", () => (Turns.Push(1), "now"))
		AssertTrue(Read(Dynamic) == "now|now||1|0|0|0|0" && Turns.Length == 1)
		AssertTrue(Read(Dynamic, , , , "shown before") == "shown before|shown before||1|0|0|0|0" && Turns.Length == 1, "what the bubble showed is typed")
		AssertTrue(Read(_HNO_Spec("Replacement", _HOR_Throw)) == "" && Read(_HNO_Spec("Replacement", () => 5)) == "" && Logged.Length == 2)
		AssertTrue(Read(0) == "" && Read({}) == "" && Read(_HNO_Spec("RawCallback", true)) == "" && Read(_HNO_Spec("RawCallback", false)) != "")
		AssertTrue(Read(_HNO_Spec("TimeActivationSeconds", 1, "PrevCharKey", "nobody typed it")) == "")
		Any := _HNO_Spec("CaseConform", true, "PreviewOutput", "shown")
		for Row in [["x ab", "", false, "out|out|shown"], ["x AB", "", false, "out|OUT|SHOWN"], ["x Ab.", ".", false, "out|Out|Shown"], ["x AB" . Chr(0xA0) . ":", ":", true, "out|OUT|SHOWN"], ["ab", "", false, "out|out|shown"]]
			AssertTrue(InStr(Read(Any, Row[1], Row[2], Row[3]), Row[4] . "|1|1|") == 1, Row[1] . ": " . Read(Any, Row[1], Row[2], Row[3]))
		AssertTrue(Read(Any, "x aB") == "" && Read(Any, "b") == "", "capitals nobody writes")
		AssertTrue(InStr(Read(_HNO_Spec("CaseConform", true, "ConformOneChar", true, "Trigger", "a★"), "x A★"), "out|Out||") == 1, "one letter has one capital")
		AssertTrue(InStr(Read(_HNO_Spec("CaseConform", true, "ConformOneChar", false), "x AB"), "out|OUT||") == 1)
	}
}
Test("dispatch decision: what will be typed is settled before anything is sent (dispatch-rules)", _HDR_Decisions)





; ===============================
; ===============================
; ======= 2/ What is sent =======
; ===============================
; ===============================

_HDR_Sends() {
	; What a longer hotstring and a Backspace may need again, then the keys freed.
	Later(Text, Erased) => " / longer <Object>|" . Erased . "|" . Text . "|1| / undo 2|" . Text . "|1|70|atomic| / bubble 1 / later -60 / later -60"
	Head := "noted / suppress 1 / mark hotstring|0 / "
	for Row in [["", [], "1 «x out|1|0|» " . Head . "SendFinalResult|{BackSpace 2}{Text}out|0 / last t" . Later("x ab", 2)],
			[" ", [], "1 «x out |1|0|» " . Head . "SendFinalResult|{BackSpace 3}{Text}out |0 / last  " . Later("x ab ", 3)],
			["", ["OnlyText", false, "Replacement", "{Left}"], "1 «|0|0|» " . Head . "SendFinalResult|{BackSpace 2}{Left}|0 / last none" . Later("x ab", 2)],
			["!", ["OnlyText", false, "Replacement", "{Left}"], "1 «|0|0|» " . Head . "SendFinalResult|{BackSpace 3}{Left}{!}|0 / last none" . Later("x ab!", 3)],
			["", ["FinalResult", true], "1 «|0|0|» " . Head . "SendFinalResult|{BackSpace 2}{Text}out|0 / last t" . Later("x ab", 2)],
			["", ["IsPrivate", true], "1 «x out|1|0|x out» noted / suppress 1 / mark hotstring|1 / SendFinalResult|{BackSpace 2}{Text}out|0 / last t" . Later("x ab", 2)]] {
		Seen := _HDR_Fire(_HTO_Desk(), Row[1], Row[2]*)
		AssertTrue(Seen == Row[3], "send " . A_Index . ": " . Seen)
	}
	Desk := _HTO_Desk()
	_HDR_Fire(Desk, " ")
	AssertTrue(Desk.Effect.InsertedText == "out " && Desk.Effect.DeleteFromEnd == 3 && Desk.Effect.EndCharText == " ", "the caller knows the edit")
	Desk := _HTO_Desk()
	Seen := _HDR_Fire(Desk, "", "PublicationCurrent", () => 0)
	AssertTrue(Seen == "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / suppress 0 / clear 44", "an entry no longer allowed sends nothing: " . Seen)
}
Test("dispatch: one burst erases the trigger and types the text (dispatch-rules)", _HDR_Sends)

_HDR_Refuses() {
	for Row in [["Secure", true, "0 «x ab|1|0|» HSE.Refused.secure_field"], ["Valid", false, "0 «x ab|1|0|» noted / HSE.Refused.output_host"],
			["Send", (*) => false, "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 2}{Text}out|0 / suppress 0 / clear 44"],
			["Send", _HOR_Throw, "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / SendFinalResult|{BackSpace 2}{Text}out|0 / error / suppress 0 / clear 44"],
			["Entry", "", "0 «x ab|1|0|» "], ["Entry", _HNO_Spec("TimeActivationSeconds", 1, "PrevCharKey", "nobody typed it"), "0 «x ab|1|0|» noted / HSE.Refused.preflight"],
			["Entry", { Trigger: "ab" }, "0 «x ab|1|0|» noted"]] {
		Desk := _HTO_Desk()
		Desk.%Row[1]% := Row[2]
		Seen := _HDR_Fire(Desk)
		AssertTrue(Seen == Row[3], "refusal " . A_Index . ": " . Seen)
		AssertTrue(Desk.Effect == 0, "and no edit is told")
	}
	for Row in [[() => "", 1], [() => false, 0], [_HOR_Throw, 0]] {
		Desk := _HTO_Desk()
		Desk.Entry := { Trigger: "ab", Callback: ((Answer, EndChar) => Answer()).Bind(Row[1]) }
		AssertTrue(SubStr(_HDR_Fire(Desk), 1, 1) == Row[2], "an entry that only calls")
	}
	for Verdict, Outcome in Map(1, "fired", 0, "declined")
		AssertTrue(HotstringDispatchOutcome(Verdict) == Outcome)
	AssertTrue(HotstringDispatchOutcome(Map("Pending", false)) == "pending" && HotstringDispatchOutcome(Map("a", 1)) == "fired")
}
Test("dispatch: a refused one leaves the text as it was (dispatch-rules)", _HDR_Refuses)

_HDR_Hosts() {
	Delay := TimingsGet("debounce", "terminal_hotstring_key_delay_ms")
	Desk := _HTO_Desk()
	Desk.Exe := "WindowsTerminal.exe"
	Seen := _HDR_Fire(Desk, "!", "Section", "s")
	AssertTrue(Seen == "pending «x ab!|1|0|» noted / suppress 1 / mark hotstring|0 / hold / later -" . Delay, "a terminal types it key by key: " . Seen)
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe"
	_HDR_With(Desk, InTerminal)
	InTerminal() {
		global _HSE_TerminalOwner
		_HTT_Set("x ab!", true)
		Current := () => 1
		Owner := HSE_DispatchMatch(_HNO_Spec("Section", "s", "OpensWord", true, "FinalResult", true, "PublicationCurrent", Current, "UserCodeGeneration", 2), "!")
		for Field, Value in Map("Pending", true, "Backspaces", 3, "EraseUnits", 3, "PlainInsertedText", "out!", "SendPayload", "{Text}out!", "EndCharPart", "!", "OnlyText", true, "OutputIsFinal", true,
				"OpensWord", true, "UndoTriggerUnits", 0, "DelayMs", Delay, "BufferSnapshot", "x ab!", "Hwnd", 70, "Pid", 80, "Trigger", "ab", "ReplacementForLog", "out", "HType", "kind", "Category", "cat",
				"Section", "s", "IsPrivate", false, "SyntheticOwner", 44, "PublicationCurrent", Current, "UserCodeOwned", true)
			AssertTrue(Owner[Field] == Value, Field)
		AssertTrue(Owner["Longer"].Covered == 3 && Owner["Longer"].Letters == "" && !Owner.Has("UndoRoute") && !Owner.Has("InsertionSteps"))
		_HTO_Told(Desk), Desk.Later.Call()
		Seen := _HTO_Told(Desk)
		AssertTrue(InStr(Seen, "SendTerminalResult|{BackSpace}{BackSpace}{BackSpace}{Text}out!|0 / ") == 1 && InStr(Seen, "release 1") > 0, Seen)
	}
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe", Desk.Hold := false
	Seen := _HDR_Fire(Desk)
	AssertTrue(Seen == "0 «x ab|1|0|» noted / suppress 1 / mark hotstring|0 / hold / suppress 0 / clear 44 / HSE.Refused.terminal_admission", Seen)
	Desk := _HTO_Desk(), Desk.Inline := true
	_HDR_With(Desk, InBrowser)
	InBrowser() {
		_HTT_Set("x ab", true)
		Owner := _HUI_With([[HSE_InlineCompletionSchedule, (Owner, Host, Run, Wait) => (Desk.Calls.Push("asked " . Wait), true)]], () => HSE_DispatchMatch(_HNO_Spec(), ""))
		AssertTrue(Owner["UndoRoute"] == "atomic" && Owner["DelayMs"] == 1 && InStr(_HTO_Told(Desk), "hold / asked 1") > 0)
		Owner["EmitFn"].Call("k")
		AssertTrue(_HTO_Told(Desk) == "SendInlineCompletionResult|k|0 open")
	}
	Desk := _HTO_Desk(), Desk.Exe := "notepad.exe"
	_HDR_With(Desk, InNotepad)
	InNotepad() {
		_HTT_Set("x ab.", true)
		Asked := 0
		Owner := HSE_DispatchMatch(_HNO_Spec("OpensWord", true), ".", , , (Args*) => Asked := Args)
		AssertTrue(Asked[1] == "out." && Asked[2]["deleted_text"] == "ab." && Owner["OutputIsFinal"] == false && Owner["OpensWord"] == true && Owner["UndoTriggerUnits"] == 2 && Owner["Longer"].Covered == 3)
		AssertTrue(_HTO_Told(Desk) == "noted / suppress 1 / mark hotstring|0 / hold")
	}
	Desk := _HTO_Desk(), Desk.Exe := "notepad.exe"
	AssertTrue(InStr(_HDR_Fire(Desk, "", "OnlyText", false, "Replacement", "{Left}"), "SendFinalResult|{BackSpace 2}{Left}|0") > 0, "keys are pressed there too")
	for Row in [["WindowsTerminal.exe", "", 1], ["WINDOWSTERMINAL.EXE ", "", 1], ["app.exe", "My FreeBuff", 1], ["app.exe", "codebuff - x", 1], ["app.exe", "Doc", 0]]
		AssertTrue(_HSE_IsTerminalInputHost(Row[1], Row[2]) == Row[3], Row[1] . Row[2])
	AssertTrue(_HSE_OutputHostNeedsTitle("app.exe") == true && _HSE_OutputHostNeedsTitle("WindowsTerminal.exe") == false)
}
Test("dispatch: each kind of application gets the text its own way (dispatch-rules)", _HDR_Hosts)

_HDR_Actions() {
	Run := Map("action", "copy", "erase_trigger", true)
	Seen := _HDR_Fire(_HTO_Desk(), ".", "EntryAction", Run)
	AssertTrue(InStr(Seen, "1 «|0|0|» ") == 1 && InStr(Seen, "SendFinalResult|{BackSpace 3}{Text}out.|0") > 0 && SubStr(Seen, -StrLen("action copy")) == "action copy", "its text, then its action: " . Seen)
	Seen := _HDR_Fire(_HTO_Desk(), ".", "EntryAction", Map("action", "copy", "erase_trigger", false), "Replacement", "")
	AssertTrue(InStr(Seen, "SendFinalResult|{BackSpace 0}{Text}|0") > 0, "a trigger kept is not erased: " . Seen)
	Desk := _HTO_Desk(), Desk.Exe := "notepad.exe"
	AssertTrue(InStr(_HDR_Fire(Desk, "", "EntryAction", Run), "action copy") > 0)
	Desk := _HTO_Desk(), Desk.Send := (*) => false
	AssertFalse(InStr(_HDR_Fire(Desk, "", "EntryAction", Run), "action copy"), "no action after a text that was not typed")
	Effect := _HTT_With(() => (_HTT_Set("x ab", true, false, "x"), _HSE_ApplyActionEntryEffect({ IsPrivate: true }, Map("text", "t", "tail", "."))))
	AssertTrue(_HUI_Join([Effect.IsPrivate, Effect.ClearAll, Effect.DeleteFromEnd, Effect.InsertedText, Effect.EndCharEmitted, Effect.EndCharText, Effect.KnownBoundaryAfter]) == "1|1|0|t.|1||0")
	AssertTrue(_HTT_With(() => _HSE_ApplyActionEntryEffect({}, Map("text", "t", "tail", ""))).EndCharEmitted == false)
}
Test("dispatch: an entry runs its action after its text (dispatch-rules)", _HDR_Actions)
