; tests/unit/hotstrings/engine/engine/test_send_primitives.ahk

; ==============================================================================
; MODULE: Send Primitives and the Commit Before a Punctuation Key
; DESCRIPTION:
; What each sender puts on the screen, what the driver then remembers of it, and
; how a punctuation key of the layout first completes the hotstring before it.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with every sender noted in Desk.Calls; Desk.Send answers for them.
_HSP_With(Desk, Body) {
	global _SendHook, _AHK_SendBatch
	Saved := [_SendHook, _AHK_SendBatch], Desk.Calls := []
	Send_(Name) => (Args*) => (Desk.Calls.Push(Name . " " . _HUI_Join(Args) . (A_SendLevel ? " level " . A_SendLevel : "")), Desk.Send.Call())
	_SendHook := 0, _AHK_SendBatch := Send_("batch")
	try return _HUI_With([[SendEvent, Send_("event")], [TextSender_SendBatch, Send_("input")], [CapsWordAutoOffObserveOutput, Send_("shown")],
		[LoggerError, (*) => Desk.Calls.Push("error")]], Body)
	finally _SendHook := Saved[1], _AHK_SendBatch := Saved[2], _LSCResetFrom([])
}

_HSP_Desk() => { Send: () => "" }

; What one send answers and does, and the last character remembered after it.
_HSP_Sent(Desk, Send) {
	Answer := _HSP_With(Desk, Run)
	Run() {
		_LSCResetFrom(["old"])
		return Send.Call() . " [" . GetLastSentCharacterAt(-1) . "]"
	}
	return Answer . " " . _HUI_Join(Desk.Calls, " / ")
}





; =============================
; =============================
; ======= 1/ One sender =======
; =============================
; =============================

_HSP_NewResult() {
	global TEXT_SENDER_SEND_LEVEL, _EmitReachedScreen
	for Row in [[["ab"], "1 [b] event {Text}ab / shown ab"], [["ab", false], "1 [b] event ab"], [["ab", true, false], "1 [old] event {Text}ab"],
			[["{Left}", false, false], "1 [old] event {Left}"], [["ab", true, true, true], "1 [b] batch {Text}ab / shown ab"],
			[["ab", false, true, true], "1 [b] batch ab"], [["a😀"], "1 [😀] event {Text}a😀 / shown a😀"]] {
		Seen := _HSP_Sent(_HSP_Desk(), SendNewResult.Bind(Row[1]*))
		AssertTrue(Seen == Row[2], "send " . A_Index . ": " . Seen)
	}
	Failing := _HSP_Desk()
	Failing.Send := _HOR_Throw
	AssertTrue(_HSP_Sent(Failing, SendNewResult.Bind("ab")) == "0 [old] event {Text}ab / error", "a send that fails is not remembered")
	SendLevel(2)
	try {
		AssertTrue(_HSP_Sent(_HSP_Desk(), SendNewResult.Bind("a")) == "1 [a] event {Text}a level 2 / shown a level 2", "typed at the level of its key")
		Atomic := _HSP_Sent(_HSP_Desk(), SendNewResult.Bind("a", true, true, true))
		AssertTrue(InStr(Atomic, "batch {Text}a" . (TEXT_SENDER_SEND_LEVEL ? " level " . TEXT_SENDER_SEND_LEVEL : "") . " / ") > 0, "the output of a hotstring at its own: " . Atomic)
		AssertEqual(2, A_SendLevel, "the level is given back")
	} finally SendLevel(0)
	; The layout, which answers this, is not loaded by the suite.
	_EmitReachedScreen := () => false
	try Seen := _HSP_Sent(_HSP_Desk(), SendNewResult.Bind("ab"))
	finally _EmitReachedScreen := unset
	AssertTrue(Seen == "1 [old] event {Text}ab", "a character a dead key kept is not on the screen: " . Seen)
}
Test("send primitives: a typed text is remembered by its last character (send-primitives)", _HSP_NewResult)

_HSP_FinalResult() {
	for Row in [[["ab", true], "1 [old] input {Text}ab / shown ab"], [["{Left}"], "1 [old] input {Left}"], [["{Left}", false, true], "1 [old] input {Left}"]] {
		Seen := _HSP_Sent(_HSP_Desk(), SendFinalResult.Bind(Row[1]*))
		AssertTrue(Seen == Row[2], "send " . A_Index . ": " . Seen)
	}
	Failing := _HSP_Desk()
	Failing.Send := _HOR_Throw
	for Declared in [false, true]
		AssertTrue(_HSP_Sent(Failing, SendFinalResult.Bind("{Left}", false, Declared)) == "0 [old] input {Left} / error")
	Told := []
	_HSP_With(_HSP_Desk(), () => _HUI_With([[HS_RunSyntheticInputTransaction, (Text, Send) => (Told.Push(Text), Send.Call())]], Declare))
	Declare() {
		global _SendHook
		AssertTrue(SendFinalResult("{Left}", false, true) == true)
		AssertTrue(SendFinalResult("{Up}") == true)
		AssertTrue(_HUI_Join(Told) == "{Left}", "a key that moves the caret is declared when asked")
		_SendHook := (Args*) => (Told.Push(_HUI_Join(Args)), false)
		AssertTrue(SendFinalResult("ab", true) == false && SendFinalResult("{Up}", false, true) == false, "a refused send says so")
		AssertTrue(_HUI_Join(Told) == "{Left}|SendFinalResult|ab|1|{Up}|SendFinalResult|{Up}|0", _HUI_Join(Told))
	}
}
Test("send primitives: a final text completes nothing else (send-primitives)", _HSP_FinalResult)

_HSP_KeyTimes() {
	global LastSentCharacterKeyTime, LastSentCharacterKeyComplex, HSE_ComplexKeyOverride, LAST_SENT_KEY_TIME_MAX_AGE_MS, LAST_SENT_KEY_TIME_PRUNE_AT
	Saved := [LastSentCharacterKeyTime, LastSentCharacterKeyComplex, HSE_ComplexKeyOverride]
	LastSentCharacterKeyTime := Map(), LastSentCharacterKeyComplex := Map()
	try {
		HSE_ComplexKeyOverride := true
		AppState_TouchLastSentKey("A", 1000)
		HSE_ComplexKeyOverride := false
		AppState_TouchLastSentKey("b", 1000)
		AssertTrue(LastSentCharacterKeyTime["A"] == 1000 && LastSentCharacterKeyComplex["A"] == true && LastSentCharacterKeyComplex["b"] == false)
		Began := A_TickCount
		AppState_TouchLastSentKey("c")
		AssertTrue(LastSentCharacterKeyTime["c"] >= Began && LastSentCharacterKeyTime["c"] <= A_TickCount, "now unless it is given")
		LastSentCharacterKeyTime := Map(), LastSentCharacterKeyComplex := Map()
		loop LAST_SENT_KEY_TIME_PRUNE_AT
			AppState_TouchLastSentKey("k" . A_Index, 1000 + (A_Index > 2))
		AssertEqual(LAST_SENT_KEY_TIME_PRUNE_AT, LastSentCharacterKeyTime.Count, "kept while there are few")
		LastSentCharacterKeyComplex.Delete("k1")
		AppState_TouchLastSentKey("last", 1000 + LAST_SENT_KEY_TIME_MAX_AGE_MS)
		AssertEqual(LAST_SENT_KEY_TIME_PRUNE_AT - 1, LastSentCharacterKeyTime.Count, "then the ones too old go")
		AssertFalse(LastSentCharacterKeyTime.Has("k1") || LastSentCharacterKeyTime.Has("k2") || LastSentCharacterKeyComplex.Has("k2"))
		AssertTrue(LastSentCharacterKeyTime.Has("k3") && LastSentCharacterKeyComplex.Has("k3") && LastSentCharacterKeyTime.Has("last"))
		HSE_ComplexKeyOverride := ""
		for Key in ["Shift", "LAlt", "RAlt"]
			AssertTrue(_HUI_With([[GetKeyState, ((Held, Name, Mode) => Name == Held && Mode == "P").Bind(Key)]], HSE_KeyIsComplex) == true, Key)
		AssertTrue(_HUI_With([[GetKeyState, (Name, Mode) => false]], HSE_KeyIsComplex) == false)
	} finally LastSentCharacterKeyTime := Saved[1], LastSentCharacterKeyComplex := Saved[2], HSE_ComplexKeyOverride := Saved[3]
}
Test("send primitives: the time of each key is known until it is too old (send-primitives)", _HSP_KeyTimes)





; =====================================
; =====================================
; ======= 2/ Before punctuation =======
; =====================================
; =====================================

; Types Typed, then has a punctuation key commit what precedes it. Returns the
; answer, the sends, and the text the engine holds.
_HSP_Commit(Typed, Desk, Register := 0) {
	Answer := ""
	Seen := []
	_HCP_With(Body)
	Body() {
		if IsObject(Register)
			Register.Call()
		HSE_FeedReset(true)
		loop parse Typed
			HSE_FeedChar(A_LoopField, true)
		Answer := _HUI_With([[SendNewResult, (Args*) => (Seen.Push(_HUI_Join(Args) . (A_SendLevel ? " level" : "") . (A_IsCritical ? "" : " open")), Desk.Send.Call(Args*))],
			[HSE_DispatchMatch, (Spec, EndChar, Effect, Forced) => (Seen.Push("fire " . Spec.Trigger . "|" . EndChar . "|" . Forced), Desk.Fire.Call())],
			[_HSE_QueueFireLog, (Args*) => Seen.Push("row " . _HUI_Join(Args))], [_PrefixCommitPostFireEffect, (Effect) => Seen.Push("effect")],
			[_HSE_MirrorLiteralEditToLlm, (Args*) => Seen.Push("ai " . _HUI_Join(Args))], [_ResetPrefixBuffer, () => Seen.Push("reset")],
			[UpdateLastSentCharacter, (Char) => Seen.Push("last «" . Char . "»")], [LoggerError, (Args*) => Seen.Push("error " . Args[3])]], ActivateHotstrings)
		Answer .= " «" . HSE_Buffer . "» " . A_SendLevel . (A_IsCritical ? " held" : "")
	}
	return Answer . " : " . _HUI_Join(Seen, " / ")
}

; An engine alone, with its state put back.
_HCP_With(Body) {
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, _HotstringRegistrar
	Saved := [HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, _HotstringRegistrar]
	HSE_TestReset()
	HSE_WORD_TERMINATORS := " .", HSE_CONSUMED_DELIMITERS := "", _HotstringRegistrar := 0
	try Body.Call()
	finally {
		HSE_WORD_TERMINATORS := Saved[1], HSE_CONSUMED_DELIMITERS := Saved[2], _HotstringRegistrar := Saved[3]
		HSE_TestReset()
	}
}

_HSP_CommitDesk() => { Send: (*) => true, Fire: () => true }

_HSP_Punctuation() {
	global _PrefixPrivateResidue
	Entry(Options) => () => CreateHotstring("", "btw", "by the way", Options)
	Plain := Entry(Map("Category", "c", "Section", "s"))
	Poke := " |1|0", Clean := "{BackSpace}|0|0"
	AssertTrue(_HSP_Commit("", _HSP_CommitDesk()) == "1 «» 0 : ", "nothing typed, nothing sent")
	Seen := _HSP_Commit("rien", _HSP_CommitDesk(), Plain)
	AssertTrue(Seen == "1 «rien» 0 : " . Poke . " / ai 0| / " . Clean . " / ai 1" || Seen == "1 «rien» 0 : " . Poke . " / ai 0|  / " . Clean . " / ai 1", "the space comes and goes: " . Seen)
	Seen := _HSP_Commit("btw", _HSP_CommitDesk(), Plain)
	AssertTrue(InStr(Seen, "1 «btw » 0 : " . Poke . " / ai 0|") == 1 && InStr(Seen, " / fire btw| |1 / effect / row btw|by the way|endchar|c|s|0") > 0, "the hotstring before it is completed: " . Seen)
	AssertFalse(InStr(Seen, Clean), "and its space is part of it")
	Residue := _PrefixPrivateResidue
	try {
		_PrefixPrivateResidue := false
		Seen := _HSP_Commit("btw", _HSP_CommitDesk(), Entry(Map("IsPrivate", true)))
		AssertTrue(InStr(Seen, "row btw|by the way|endchar|||1") > 0, "a private one is marked: " . Seen)
		AssertTrue(_PrefixPrivateResidue == true)
	} finally _PrefixPrivateResidue := Residue
	Desk := _HSP_CommitDesk()
	Desk.Fire := () => Map("Pending", true)
	Seen := _HSP_Commit("btw", Desk, Plain)
	AssertTrue(SubStr(Seen, -StrLen("fire btw| |1")) == "fire btw| |1" && SubStr(Seen, 1, 1) == "1", "one still being typed is left to finish: " . Seen)
	for Answer in [false, "throws"] {
		Desk := _HSP_CommitDesk()
		Desk.Fire := Answer == "throws" ? _HOR_Throw : () => false
		Seen := _HSP_Commit("btw", Desk, Plain)
		AssertTrue(InStr(Seen, "1 «btw» 0 : ") == 1 && InStr(Seen, " / " . Clean . " / ai 1") > 0 && !InStr(Seen, "row"), "one that did not fire leaves no space: " . Seen)
		AssertEqual(Answer == "throws", InStr(Seen, "error btw") > 0)
	}
	Desk := _HSP_CommitDesk()
	Desk.Fire := _HOR_Throw
	AssertFalse(InStr(_HSP_Commit("btw", Desk, Entry(Map("IsPrivate", true))), "error btw"), "a private one is not named in the log")
}
Test("before punctuation: a layout's punctuation key completes the hotstring before it (send-primitives)", _HSP_Punctuation)

_HSP_PunctuationRefused() {
	Desk := _HSP_CommitDesk()
	Desk.Send := (*) => false
	AssertTrue(_HSP_Commit("ab", Desk) == "0 «ab» 0 :  |1|0", _HSP_Commit("ab", Desk))
	Desk.Send := (Text, *) => Text == " "
	Seen := _HSP_Commit("ab", Desk)
	AssertTrue(InStr(Seen, "0 «ab » 0 : ") == 1 && InStr(Seen, "{BackSpace}|0|0 / reset / last « »") > 0, "a space that stayed is remembered: " . Seen)
	SendLevel(2)
	try AssertTrue(InStr(_HSP_Commit("ab", _HSP_CommitDesk()), "1 «ab» 2 : ") == 1, "the level of the key is given back")
	finally SendLevel(0)
}
Test("before punctuation: a refused space changes nothing (send-primitives)", _HSP_PunctuationRefused)

_HSP_MirrorToAi() {
	global _LLM_Bridge_Active
	Told := [], Saved := _LLM_Bridge_Active
	_HTRR_Refuses("Error", "requires a Critical", () => _HSE_MirrorLiteralEditToLlm(1, "a"), "outside the edit")
	_HUI_With([[_LLM_Bridge_ApplyBufferEdit, (Args*) => Told.Push("bridge " . _HUI_Join(Args))], [LLM_Bridge_MirrorAgentEdit, (Args*) => Told.Push("agent " . _HUI_Join(Args))]], Body)
	Body() {
		PreviousCritical := Critical("On")
		try {
			_LLM_Bridge_Active := true
			_HSE_MirrorLiteralEditToLlm(2, "a")
			_LLM_Bridge_Active := false
			_HSE_MirrorLiteralEditToLlm(3)
		} finally {
			_LLM_Bridge_Active := Saved
			Critical(PreviousCritical)
		}
	}
	AssertTrue(_HUI_Join(Told, ";") == "bridge 2|a;agent 3|", _HUI_Join(Told, ";"))
}
Test("before punctuation: the AI reads the same edit (send-primitives)", _HSP_MirrorToAi)
