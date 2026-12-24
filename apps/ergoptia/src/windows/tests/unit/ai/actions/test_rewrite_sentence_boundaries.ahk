; apps/ergoptia/src/windows/tests/unit/ai/actions/test_rewrite_sentence_boundaries.ahk

; ==============================================================================
; MODULE: Rewrite Sentence Boundaries (Windows)
; DESCRIPTION:
; The edges of the sentence a rewrite prompt replaces: every spacing character
; and terminator that opens one, what a buffer holding no sentence gives, and
; what ai/engine/prediction/rewrite.ahk refuses. The accept step erases exactly
; the span, so one character too many deletes text the user keeps.
;
; ROOT CAUSE ENCODED:
; The shared corpus covers ordinary prose. The expected spans here are those the
; shared Lua module gives for the same buffers.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The Sentence =======
; ===============================
; ===============================

; Buffer, the span to rewrite, and what the pair shows.
_LRSB_SpanTable() {
	return [
		["Fin.`tok", "ok", "a tab opens a sentence"],
		["Fin." . Chr(0x202F) . "ok", "ok", "a narrow no-break space opens a sentence"],
		["Fin." . Chr(0x00A0) . "ok", "ok", "a no-break space opens a sentence"],
		["Fin.  ok", "ok", "every leading space is left out"],
		["a`nb", "b", "a line feed opens a sentence without a terminator"],
		["a`rb", "b", "a carriage return does too"],
		["`nabc", "abc", "a leading line break is not part of the span"],
		["ok`n", "ok`n", "a trailing line feed belongs to the sentence"],
		["ok`r", "ok`r", "a trailing carriage return belongs to it"],
		["Fin.  ", "Fin.  ", "a finished sentence keeps all its trailing spaces"],
		["a.", "a.", "a finished sentence of one letter is kept"],
		["a", "a", "one letter is a sentence"],
		["a. b ", "b ", "a sentence of one letter keeps its trailing space"],
		[". b", "b", "a terminator in first position closes a sentence"],
		["a.b", "a.b", "a terminator without spacing closes nothing"],
		["a b", "a b", "a space without a terminator opens nothing"],
	]
}

_LRSB_Spans() {
	for Row in _LRSB_SpanTable()
		AssertEqual(Row[2], LLM_Rewrite_SentenceSpan(Row[1]), Row[3])
}
Test("LLM rewrite: each spacing and terminator bounds the sentence", _LRSB_Spans)

; A rewrite of nothing would erase the punctuation the user has just typed.
_LRSB_NoSentence() {
	for Buffer in ["", " ", " `t`r`n", ".", "?!", "a. .", "Fin. ..."]
		AssertEqual("", LLM_Rewrite_SentenceSpan(Buffer),
			"<" . Buffer . "> ends on no sentence to rewrite")
}
Test("LLM rewrite: spacing and lone terminators hold no sentence", _LRSB_NoSentence)





; ================================================
; ================================================
; ======= 2/ Prompts and Refused Arguments =======
; ================================================
; ================================================

_LRSB_TagPosition() {
	AssertTrue(LLM_Rewrite_IsRewritePrompt("REWRITE: <text>"), "the tag may open the prompt")
	AssertTrue(LLM_Rewrite_IsRewritePrompt("Answer REWRITE:"), "or close it")
	AssertFalse(LLM_Rewrite_IsRewritePrompt("rewrite: <text>"), "its case counts")
	AssertFalse(LLM_Rewrite_IsRewritePrompt("REWRITE <text>"), "and its colon")
	AssertFalse(LLM_Rewrite_IsRewritePrompt(Map()), "a value that is no text is no rewrite prompt")
	AssertFalse(LLM_Rewrite_IsRewriteProfile(Map()), "a profile without prompts is no rewrite")
}
Test("LLM rewrite: the tag is found wherever the prompt holds it", _LRSB_TagPosition)

; @returns {String} The message of the TypeError Callback raises.
_LRSB_TypeRefusal(Callback) {
	Refusal := ""
	try
		Callback()
	catch TypeError as Err
		Refusal := Err.Message
	return Refusal
}

_LRSB_Refusals() {
	AssertEqual("LLM_Rewrite_SentenceSpan expects a string buffer, got Integer.",
		_LRSB_TypeRefusal(() => LLM_Rewrite_SentenceSpan(12)), "the span names the type it got")
	AssertEqual("LLM_Rewrite_CodepointLength expects a string, got Map.",
		_LRSB_TypeRefusal(() => LLM_Rewrite_CodepointLength(Map())), "the length names the type it got")
	AssertEqual(64, LLM_Rewrite_MaxTokens(0), "a span that is no text gets the floor of the budget")
}
Test("LLM rewrite: a refused argument is named by its type", _LRSB_Refusals)

; Two tokens a character and an overhead of sixteen pass the floor at 25.
_LRSB_BudgetFloor() {
	for Row in [[0, 64], [24, 64], [25, 66], [26, 68], [100, 216]] {
		Span := ""
		loop Row[1]
			Span .= "a"
		AssertEqual(Row[2], LLM_Rewrite_MaxTokens(Span), Row[1] . " character(s)")
	}
}
Test("LLM rewrite: the budget leaves its floor at 25 characters", _LRSB_BudgetFloor)
