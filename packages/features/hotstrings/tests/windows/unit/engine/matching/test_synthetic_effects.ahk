; tests/unit/hotstrings/engine/matching/test_synthetic_effects.ahk

; ==============================================================================
; MODULE: What A Sent Key Does To The Word In Progress
; DESCRIPTION:
; The driver sends keys the application obeys but the watcher never sees. What
; each one tells the two buffers, the preview and the AI, in which order, and
; what is told when the sending fails.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Sent keys =======
; ============================
; ============================

; Runs Body with every owner noted: Body(Calls, State). State says whether a
; setting is on, a character is half received and the tap-hold sent the key.
_SYE_With(Body) {
	Calls := [], State := { Reset: true, Half: false, TapHold: false }
	Note(Name, Answer := 0) => (Args*) => (Calls.Push(Name . "(" . _HUI_Join(Args, ",") . ")" . (A_IsCritical ? "!" : "")), Answer)
	_HUI_With([[_PrefixCommitBackspace, Note("back", "B")], [_PrefixFinishBackspace, Note("back done")],
		[_PrefixCommitInputContext, Note("forget", "C")], [_PrefixFinishInputContext, Note("forget done")],
		[_PrefixInvalidateInputContext, Note("new word")], [_PrefixRevokeIncompleteFragments, Note("drop half")],
		[_PrefixHasIncompleteFragment, (*) => State.Half], [HotstringReminder_CaretMoved, Note("caret")], [TypographyLayer_Forget, Note("typography")],
		[TapHoldOwnsShortcut, (*) => State.TapHold], [LLM_Bridge_OnUnknownEdit, Note("ai")],
		[HSE_WordResetFlagCurrent, (Key) => (Calls.Push("ask " . Key), State.Reset)],
		[LoggerDebug, (Tag, Text, Values*) => Calls.Push(Tag . ": " . Format(Text, Values*))]], () => Body.Call(Calls, State))
}

_SYE_Told(Calls) {
	Text := _HUI_Join(Calls, " | "), Calls.Length := 0
	return Text
}

_SYE_Keys() {
	Body(Calls, State) {
		Send(Payload) {
			AssertExact("sent", HS_RunSyntheticInputTransaction(Payload, () => (Calls.Push("send" . (A_IsCritical ? "!" : "")), "sent")))
			AssertEqual(0, A_IsCritical, "the keyboard is free again")
			return _SYE_Told(Calls)
		}
		Log := "HotstringBuffers: Synthetic "
		AssertExact("send! | " . Log . "payload '{Volume_Up 2}' is text-neutral — buffers untouched.", Send("{Volume_Up 2}"))
		AssertExact("back()! | send! | back done(B) | " . Log . "backspace ×1 fed to both buffers.", Send("{BackSpace}"))
		AssertExact("back()! | back()! | back()! | send! | back done(B) | " . Log . "backspace ×3 fed to both buffers.", Send("{BackSpace 3}"))
		Moved(Payload, Args, Asked := "", Ai := true) => AssertExact(Asked . "forget(" . Args . ")! | send! | "
			. (Ai ? "ai(Synthetic " . Payload . ") | " : "") . "forget done(C) | " . Log . "payload '" . Payload . "' moved the caret — both buffers reset.", Send(Payload))
		Moved("{Home}", "0,1,unset,unsure")
		Moved("^{BackSpace}", "0,1,unset,word_deleted")
		Moved("^{BS}", "0,1,unset,word_deleted")
		Moved("!{BackSpace}", "0,0,unset,gone")
		Moved("<^>!{BS}", "0,0,unset,gone")
		Moved("{Left}", "0,1,unset,unsure", "ask arrow_resets_word | ", false)
		Moved("^{v}", "0,1,unset,unsure", "ask shortcut_resets_word | ")
		State.TapHold := true
		Moved("^{v}", "0,1,unset,unsure", "ask tap_hold_resets_word | ")
		State.TapHold := false, State.Reset := false
		AssertExact("ask arrow_resets_word | typography()! | send! | " . Log . "payload '{Left}': hotstrings.arrow_resets_word is off — the word stays open.", Send("{Left}"))
		State.Half := true
		Moved("{Left}", "0,0,unset,unsure", "ask arrow_resets_word | ", false)
	}
	_SYE_With(Body)
}
Test("sent keys: each one tells the buffers, the preview and the AI once (sent-key-effects)", _SYE_Keys)

; A sending that failed may have typed a part: nothing before the caret is known.
_SYE_Failures() {
	Body(Calls, State) {
		Fails(*) {
			throw Error("no window")
		}
		Forgot := "forget(0,0,unset,gone)! | ai(Synthetic {1}) | forget done(C) | HotstringBuffers: Synthetic payload '{1}' moved the caret — both buffers reset."
		State.Reset := false
		for Payload, Before in Map("{BackSpace}", "back()! | ", "{Left}", "ask arrow_resets_word | typography()! | ") {
			AssertExact("Error: no window", _EXP_Answer(HS_RunSyntheticInputTransaction.Bind(Payload, Fails)))
			AssertExact(Before . Format(Forgot, Payload), _SYE_Told(Calls))
			AssertExact(0, HS_RunSyntheticInputTransaction(Payload, () => 0))
			AssertExact(Before . Format(Forgot, Payload), _SYE_Told(Calls), "refused without an error")
		}
		AssertExact("Error: HS_CommitSyntheticEffect requires a Critical send transaction.", _EXP_Answer(HS_CommitSyntheticEffect.Bind("{Left}")))
	}
	_SYE_With(Body)
}
Test("sent keys: after a failed one nothing before the caret is trusted (sent-key-effects)", _SYE_Failures)





; =========================
; =========================
; ======= 2/ Events =======
; =========================
; =========================

_SYE_Events() {
	global _PrefixFocusedControlToken
	Saved := _PrefixFocusedControlToken
	Body(Calls, State) {
		_PrefixFocusedControlToken := 7
		AssertTrue(HS_ApplyEventWordReset("arrow_resets_word", "Left") == true)
		AssertExact("drop half() | ask arrow_resets_word | new word(7,1,0) | HotstringBuffers: Left: new word (hotstrings.arrow_resets_word).", _SYE_Told(Calls))
		AssertTrue(HS_ApplyEventWordReset("shortcut_resets_word", "Ctrl+A", true) == true)
		AssertExact("drop half() | ask shortcut_resets_word | new word(7,1,1) | HotstringBuffers: Ctrl+A: new word (hotstrings.shortcut_resets_word).", _SYE_Told(Calls), "the field is empty")
		State.Reset := false
		AssertTrue(HS_ApplyEventWordReset("arrow_resets_word", "Left") == false)
		AssertExact("drop half() | ask arrow_resets_word | caret() | typography() | HotstringBuffers: Left: hotstrings.arrow_resets_word is off — the word stays open.", _SYE_Told(Calls))
	}
	try _SYE_With(Body)
	finally _PrefixFocusedControlToken := Saved
}
Test("sent keys: an arrow or a shortcut starts a word unless the user keeps it open (sent-key-effects)", _SYE_Events)
