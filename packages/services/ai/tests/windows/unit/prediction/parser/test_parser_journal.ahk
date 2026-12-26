; tests/unit/ai/prediction/parser/test_parser_journal.ahk

; ==============================================================================
; MODULE: Parser Journal (Windows)
; DESCRIPTION:
; What the journal says when a model's answer is dropped: a parser that failed,
; a text over the shared limits, or a rewrite of something else.
;
; ROOT CAUSE ENCODED:
; A variant that disappears without a word looks like a model that answered
; nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Dropped Answers =======
; ==================================
; ==================================

; What the journal holds after an answer that must give no prediction.
_LPJN_Dropped(Block, Tail := "je vais") {
	Prediction := "unread"
	Lines := _LSSC_Logged(() => Prediction := LLM_Parser_ProcessPrediction("je vais", Tail, Block, 1, 15))
	AssertEqual("", Prediction, "no prediction")
	AssertEqual(1, Lines.Length, "one reason")
	return Lines[1]
}

_LPJN_Crashed() {
	Line := ""
	_AAG_WithFn(_LLM_Parser_ProcessPredictionImpl, (*) => _LTES_Throw(), () => Line := _LPJN_Dropped("the answer"))
	AssertContains(Line, "variant dropped: transport down | block: «the answer»")
}
Test("LLM parser journal: a parser that fails tells the answer it dropped", _LPJN_Crashed)

; The shared limits refuse one more text at each of their questions.
_LPJN_OverTheLimits() {
	for Row in [[1, "model text exceeds the shared parser resource limits"], [3, "correction exceeds the shared diff resource limits"],
		[5, "normalized correction exceeds the shared diff resource limits"]]
		AssertContains(_LPJN_Refused(Row[1]), Row[2], "question " . Row[1])
}
_LPJN_Refused(Question) {
	Asked := 0, Line := ""
	_AAG_WithFn(_LLM_Parser_DiffWithinLimits, (*) => (Asked += 1) != Question,
		() => Line := _LPJN_Dropped("TAIL_CORRECTED: je vais`nNEXT_WORDS: au marché"))
	return Line
}
Test("LLM parser journal: each limit tells what it refused", _LPJN_OverTheLimits)

_LPJN_ForeignRewrite() {
	AssertContains(_LPJN_Dropped("REWRITE: je viens", "tu vas"), "the rewritten span is not the end of the context")
}
Test("LLM parser journal: a rewrite of another text is told", _LPJN_ForeignRewrite)
