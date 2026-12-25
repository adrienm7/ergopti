; tests/unit/hotstrings/engine/sending/test_send_outcomes.ahk

; ==============================================================================
; MODULE: Outcomes of a Send
; DESCRIPTION:
; Why a text sent through the clipboard was not pasted, as the log says it, and
; what a punctuation key of the layout does to a hotstring while another
; expansion still holds the engine.
; ==============================================================================

#Requires AutoHotkey v2.0

; The log lines of one text sent through the clipboard on Desk.
_HSO_Log(Desk, Call) {
	Lines := []
	Say(Level) => (Module, Words, Values*) => Lines.Push(Level . " " . Module . ": " . Format(Words, Values*))
	_HTX_With(Desk, () => _HUI_With([[LoggerDebug, Say("debug")], [LoggerWarn, Say("warn")], [LoggerError, Say("error")]], Call))
	return _HUI_Join(Lines)
}





; ===================================
; ===================================
; ======= 1/ Why it is not so =======
; ===================================
; ===================================

_HSO_Reasons() {
	global _SendHook
	Failed := "error Hotstrings: SendInstant: clipboard injection failed: "
	Send := () => SendInstant("text")
	for Row in [["Owned", 0, "clipboard sequence unavailable"], ["Readers", false, "a clipboard reader kept the lock (someone)"],
			["Sequence", 6, "clipboard ownership changed before paste"]] {
		Desk := _HTX_Desk()
		Desk.%Row[1]% := Row[2]
		AssertExact(Failed . Row[3], _HSO_Log(Desk, Send))
	}
	Desk := _HTX_Desk()
	Desk.Calls.DefineProp("Push", { Call: _HTX_LeaveAt.Bind(Desk, "readers 1", "Window") })
	AssertExact(Failed . "input target changed before paste", _HSO_Log(Desk, Send))
	AssertExact("debug Hotstrings: SendInstant: a restore is still in flight; routing through the clipboard-free path.", _HSO_Log(_HTX_Closed("Owner"), Send))
	AssertExact("debug Hotstrings: SendInstant: clipboard is contended or holds a bitmap; routing through the clipboard-free path.",
		_HSO_Log(_HTX_Closed("Image"), Send))
	Hooked() {
		global _SendHook
		_SendHook := _HOR_Throw
		AssertTrue(SendInstant("text") == false)
	}
	AssertExact("error Hotstrings: SendInstant hook failed: busy", _HSO_Log(_HTX_Desk(), Hooked))
}
Test("send outcomes: the log says why a text was not pasted (send-outcomes)", _HSO_Reasons)





; =====================================
; =====================================
; ======= 2/ Before punctuation =======
; =====================================
; =====================================

; An expansion still being typed holds the engine: the punctuation key must
; complete the next hotstring, or take its own space back, all the same.
_HSO_WhileHeld() {
	global HSE_Suppressed
	Desk := _HSP_CommitDesk()
	Held() {
		global HSE_Suppressed
		HSE_Register("", "btw", 0)
		HSE_Suppressed := 1
	}
	try {
		Seen := _HSP_Commit("btw", Desk, Held)
		AssertTrue(InStr(Seen, " / fire btw| |1 / effect / row btw|btw|endchar|||0") > 0, "a hotstring without a category too: " . Seen)
		Seen := _HSP_Commit("rien", Desk, Held)
		AssertTrue(InStr(Seen, "1 «rien» 0 : ") == 1, "the space is taken back: " . Seen)
	} finally HSE_Suppressed := 0
}
Test("send outcomes: punctuation right after an expansion completes the next one (send-outcomes)", _HSO_WhileHeld)

_HSO_Marks() {
	global _PrefixPrivateResidue
	Saved := _PrefixPrivateResidue, Effects := []
	Desk := _HSP_CommitDesk()
	Register := () => CreateHotstring("", "btw", "by the way", Map())
	Told(Body) => _HUI_With([[_PrefixCommitPostFireEffect, (Effect) => Effects.Push(Effect)]], Body)
	try {
		_PrefixPrivateResidue := false
		SendLevel(2)
		try Seen := _HSP_Commit("btw", Desk, Register)
		finally SendLevel(0)
		AssertTrue(_PrefixPrivateResidue == false, "an ordinary hotstring leaves nothing private")
		AssertFalse(InStr(Seen, " level"), "the engine does not read its own space back: " . Seen)
		_HCP_With(Fire)
	} finally _PrefixPrivateResidue := Saved
	Fire() {
		Register.Call()
		HSE_FeedReset(true)
		loop parse "btw"
			HSE_FeedChar(A_LoopField, true)
		Told(() => _HUI_With([[SendNewResult, (*) => true], [HSE_DispatchMatch, (*) => true], [_HSE_QueueFireLog, (*) => 0], [_HSE_MirrorLiteralEditToLlm, (*) => 0]], ActivateHotstrings))
	}
	AssertExact("0", _HUI_Join(Effects), "an expansion that shows nothing leaves no trace on the screen")
}
Test("send outcomes: an ordinary hotstring leaves nothing private behind (send-outcomes)", _HSO_Marks)

; Few keys are remembered: a check of their age would cost more than it frees.
_HSO_FewKeys() {
	global LastSentCharacterKeyTime, LastSentCharacterKeyComplex, LAST_SENT_KEY_TIME_MAX_AGE_MS, LAST_SENT_KEY_TIME_PRUNE_AT
	Saved := [LastSentCharacterKeyTime, LastSentCharacterKeyComplex]
	LastSentCharacterKeyTime := Map(), LastSentCharacterKeyComplex := Map()
	try {
		AppState_TouchLastSentKey("old", 1000)
		loop LAST_SENT_KEY_TIME_PRUNE_AT - 1
			AppState_TouchLastSentKey("k" . A_Index, 1000 + LAST_SENT_KEY_TIME_MAX_AGE_MS)
		AssertTrue(LastSentCharacterKeyTime.Has("old"), "kept up to the limit")
		AppState_TouchLastSentKey("more", 1000 + LAST_SENT_KEY_TIME_MAX_AGE_MS)
		AssertFalse(LastSentCharacterKeyTime.Has("old"), "then the old one goes")
	} finally LastSentCharacterKeyTime := Saved[1], LastSentCharacterKeyComplex := Saved[2]
}
Test("send outcomes: the time of a key is kept until there are many (send-outcomes)", _HSO_FewKeys)
