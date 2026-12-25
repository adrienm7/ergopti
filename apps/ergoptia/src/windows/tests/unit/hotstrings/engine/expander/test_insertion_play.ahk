; tests/unit/hotstrings/engine/expander/test_insertion_play.ahk

; ==============================================================================
; MODULE: Playing an Insertion
; DESCRIPTION:
; What reaches the application, in what order: the erase first and once, each
; text, the end character last; a paste given up is typed; a window that changed
; receives nothing more; the user's own key delay comes back.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ One piece sent =======
; =================================
; =================================

; Runs Body with the senders of the system noting what they send, at which delays.
_HIP_With(Calls, Body, Send := (*) => 0) {
	global _SendHook, _AHK_SendBatch, _AHK_SendEvent
	Saved := [_SendHook, _AHK_SendBatch, _AHK_SendEvent, A_KeyDelay, A_KeyDuration]
	Note(Name, Keys) {
		Calls.Push(Name . " " . Keys . " " . A_KeyDelay . "/" . A_KeyDuration . " " . A_SendLevel)
		Send()
	}
	_SendHook := 0, _AHK_SendBatch := Note.Bind("batch"), _AHK_SendEvent := Note.Bind("event")
	SetKeyDelay(7, 3)
	try return Body.Call()
	finally {
		_SendHook := Saved[1], _AHK_SendBatch := Saved[2], _AHK_SendEvent := Saved[3]
		SetKeyDelay(Saved[4], Saved[5])
	}
}

_HIP_Sends() {
	global TEXT_SENDER_SEND_LEVEL
	Calls := [], Fast := Map("InsertionRule", _HIS_Rule()), Slow := Map("InsertionRule", _HIS_Rule("key_delay_ms", 12)), Current := true
	Level := " " . TEXT_SENDER_SEND_LEVEL
	_HIP_With(Calls, () => _HUI_With([[_HSE_TerminalOwnerIsCurrent, (Owner) => (Calls.Push(Owner == Fast ? "fast?" : "slow?"), Current)]], Body))
	_HIP_With(Calls, () => _HUI_With([[_HSE_TerminalOwnerIsCurrent, (*) => true]], Fails), _HOR_Throw)
	Body() {
		global _SendHook
		AssertTrue(_HSE_InsertionSend(Fast, "") == true && Calls.Length == 0, "nothing to send")
		AssertTrue(_HSE_InsertionSend(Fast, "ab") == true)
		AssertSameText("fast? / batch ab 7/3" . Level, _HUW_Told({ Calls: Calls }), "one burst")
		AssertTrue(_HSE_InsertionSend(Slow, "ab") == true)
		AssertSameText("slow? / event ab 12/0" . Level, _HUW_Told({ Calls: Calls }), "key by key")
		AssertSameText("7/3", A_KeyDelay . "/" . A_KeyDuration, "the user's own delay comes back")
		Current := false
		AssertTrue(_HSE_InsertionSend(Slow, "ab") == false)
		AssertSameText("slow?", _HUW_Told({ Calls: Calls }), "another window has the focus")
		Current := true
		for Row in [["", true], [true, true], [false, false]] {
			_SendHook := ((Answer, Args*) => (Calls.Push(_HUI_Join(Args)), Answer)).Bind(Row[1])
			AssertTrue(_HSE_InsertionSend(Slow, "ab") == Row[2])
			AssertSameText("slow? / SendInsertionResult|ab|0", _HUW_Told({ Calls: Calls }))
		}
	}
	Fails() {
		_HTRR_Refuses("Error", "busy", _HSE_InsertionSend.Bind(Slow, "ab"), "a send that fails")
		AssertSameText("7/3", A_KeyDelay . "/" . A_KeyDuration, "even then")
	}
}
Test("insertion play: one piece goes out at the application's pace (insertion-play)", _HIP_Sends)

_HIP_Keys() {
	Text := Map("route", "type", "text", "a!"), Slow := Map("route", "paced", "text", "b"), Chord := Map("line_break", "shift_enter"), Key := Map("key", "{Left}"), Typed := SendEscapeLiteral("a!")
	for Row in [[[], "", ""], [[], "x", "{Text}x"], [[Text], "", "{Text}a!"], [[Text, Slow], "", "{Text}a!b"], [[Text, Slow], ".", "{Text}a!b."], [[Text, Chord], "", Typed . "+{Enter}"], [[Text, Key, Slow], ".", Typed . "{Left}b{Text}."], [[Chord], "`n", "+{Enter}{Text}`n"]]
		AssertSameText(Row[3], _HSE_InsertionKeys(Row[1], Row[2]), "row " . A_Index)
	AssertSameText("{Text}a!", _HSE_InsertionKeys([Text]))
}
Test("insertion play: a text beside a key is escaped (insertion-play)", _HIP_Keys)

_HIP_Waits() {
	global _SendHook
	Saved := _SendHook, Slept := []
	try _HUI_With([[Sleep, (Ms) => Slept.Push(Ms)]], Body)
	finally _SendHook := Saved
	Body() {
		global _SendHook
		_SendHook := 0
		_HSE_InsertionWait(30)
		_SendHook := (*) => true
		_HSE_InsertionWait(40)
		AssertSameText("30", _HUI_Join(Slept))
	}
}
Test("insertion play: the application is given its time (insertion-play)", _HIP_Waits)





; ==========================
; ==========================
; ======= 2/ A paste =======
; ==========================
; ==========================

; Pastes « a / b » after Prefix; what was done, then the verdict.
_HIP_PasteOnce(Prefix, Wait, Current := true, Borrowed := true, Sent := true) {
	Calls := [], Owner := Map("InsertionRule", _HIS_Rule("pre_paste_ms", Wait)), Turn := 0
	Step := Map("text", "a`nb", "route", "paste", "typed", [Map("route", "type", "text", "a"), Map("line_break", "shift_enter"), Map("route", "type", "text", "b")])
	Note(Name, Answer) => (Args*) => (Calls.Push(Name . " " . StrReplace(_HUI_Join(Args), "`r`n", "/")), Answer)
	Answer := _HUI_With([[_HSE_InsertionSend, (From, Keys) => (AssertTrue(From == Owner), Calls.Push("send " . Keys), IsObject(Sent) ? Sent.Call() : Sent)], [_HSE_TerminalOwnerIsCurrent, (From) => (AssertTrue(From == Owner), Current)],
		[SendInstant, Note("paste", Borrowed)], [_HSE_InsertionWait, Note("wait", 0)], [LoggerDebug, (*) => Calls.Push("said")]], () => _HSE_InsertionPaste(Owner, Prefix, Step))
	return _HUI_Join(Calls, " / ") . " = " . Answer
}

_HIP_Pastes() {
	Settle := "wait " . TimingsGet("debounce", "clipboard_paste_settle_ms")
	AssertSameText("paste a/b|{BackSpace}|unset|0 / " . Settle . " = 1", _HIP_PasteOnce("{BackSpace}", 0), "the erase goes with the paste")
	AssertSameText("send {BackSpace} / wait 1 / paste a/b||unset|0 / " . Settle . " = 1", _HIP_PasteOnce("{BackSpace}", 1), "a slow field deletes first")
	AssertSameText("paste a/b||unset|0 / " . Settle . " = 1", _HIP_PasteOnce("", 30), "nothing to delete")
	AssertSameText("send {BackSpace} = 0", _HIP_PasteOnce("{BackSpace}", 30, , , false))
	AssertSameText("send {BackSpace} / wait 30 = 0", _HIP_PasteOnce("{BackSpace}", 30, false), "another window took the focus meanwhile")
	AssertSameText(" = 0", _HIP_PasteOnce("{BackSpace}", 0, false))
	AssertSameText("paste a/b|{BackSpace}|unset|0 / said / send {BackSpace}a+{Enter}b = 1", _HIP_PasteOnce("{BackSpace}", 0, , false), "typed when the clipboard cannot be borrowed")
	AssertSameText("send {BackSpace} / wait 30 / paste a/b||unset|0 / said / send a+{Enter}b = 1", _HIP_PasteOnce("{BackSpace}", 30, , false), "erased once")
	AssertSameText("paste a/b||unset|0 / said / send a+{Enter}b = 0", _HIP_PasteOnce("", 0, , false, false))
}
Test("insertion play: a paste, or its keys without a clipboard (insertion-play)", _HIP_Pastes)





; ===================================
; ===================================
; ======= 3/ The whole output =======
; ===================================
; ===================================

; Plays Steps; « ! » fails what holds Failing.
_HIP_Play(Steps, Tail := "", Trailing := "", Failing := "none") {
	Calls := [], Owner := Map("InsertionSteps", Steps, "InsertionTail", Tail)
	Did(Text) => (Calls.Push(Text), !InStr(Text, Failing))
	Answer := _HUI_With([[_HSE_InsertionSend, (From, Keys) => (AssertTrue(From == Owner), Did("send " . Keys))], [_HSE_InsertionPaste, (From, Prefix, Step) => (AssertTrue(From == Owner), Did("paste " . Prefix . Step["text"]))]], () => HSE_InsertionPlay(Owner, 2, Trailing))
	return _HUI_Join(Calls, " / ") . " = " . Answer
}

_HIP_Plays() {
	Typed := (Text) => Map("route", "type", "text", Text), Pasted := (Text) => Map("route", "paste", "text", Text), Key := Map("key", "{Left}"), Erase := "{BackSpace}{BackSpace}"
	AssertSameText("send " . Erase . " = 1", _HIP_Play([]))
	AssertSameText("send " . Erase . "{Text}ab.x = 1", _HIP_Play([Typed("a"), Typed("b")], ".", "x"), "one burst, the end character and the late ones last")
	AssertSameText("paste " . Erase . "A / send  = 1", _HIP_Play([Pasted("A")]))
	AssertSameText("paste " . Erase . "A / paste B / send {Text}. = 1", _HIP_Play([Pasted("A"), Pasted("B")], "."), "erased once")
	AssertSameText("send " . Erase . "a{Left} / paste A / send {Text}b = 1", _HIP_Play([Typed("a"), Key, Pasted("A"), Typed("b")]), "in the order of the output")
	AssertSameText("send " . Erase . "{Text}a / paste A / send {Text}b / paste B / send {Text}. = 1", _HIP_Play([Typed("a"), Pasted("A"), Typed("b"), Pasted("B")], "."))
	AssertSameText("send " . Erase . "{Text}a = 0", _HIP_Play([Typed("a"), Pasted("A")], , , "send"), "nothing follows what did not go out")
	AssertSameText("paste " . Erase . "A = 0", _HIP_Play([Pasted("A"), Typed("b")], , , "paste"))
	AssertSameText("paste " . Erase . "A / send {Text}b = 0", _HIP_Play([Pasted("A"), Typed("b")], , , "send"))
}
Test("insertion play: the erase, the output, then the end character (insertion-play)", _HIP_Plays)
