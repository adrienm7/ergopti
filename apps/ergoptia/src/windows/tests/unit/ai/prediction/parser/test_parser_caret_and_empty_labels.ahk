; tests/unit/ai/prediction/parser/test_parser_caret_and_empty_labels.ahk

; ==============================================================================
; MODULE: Parser Caret Spacing And Empty Labels
; DESCRIPTION:
; What a prediction types right after the caret: one space at most, never a
; label of the answer format, and nothing at all when the model says the
; sentence is complete.
;
; ROOT CAUSE ENCODED:
; 1. The space before a plain completion was decided from the context tail,
;    which the prompt builder rebuilds from words: it never keeps the space the
;    user has just typed, so a second one was added.
; 2. The reader of a label skipped the line break after an empty one and took
;    the next line, whatever it was: the next label, or a comment of the model.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Caret ========
; =========================
; =========================

; The text a prediction types, "" when the answer is refused.
_LPCE_Typed(Context, Tail, Answer) {
	Prediction := LLM_Parser_ProcessPrediction(Context, Tail, Answer, 1, 15)
	return Prediction is Map ? Prediction["to_type"] : ""
}

_LPCE_Caret() {
	Built := PromptBuilder().Build("bonjour ", Map("max_words", 5))
	AssertEqual("bonjour ", Built["context"], "the context keeps the space just typed")
	AssertEqual("bonjour", Built["context_tail"], "the tail is rebuilt from its words")
	AssertEqual("Marc", _LPCE_Typed(Built["context"], Built["context_tail"], "Marc"), "no second space")
	for Row in [["bonjour", "bonjour", " Marc", "a word the caret touches needs its space"],
			["bonjour`t", "bonjour", "Marc", "a tab separates too"],
			["bonjour`n", "bonjour", "Marc", "so does a new line"],
			["bonjour " . Chr(0xA0), "bonjour", "Marc", "and a no-break space"],
			["c’est l’", "c’est l’", "Marc", "an apostrophe joins"],
			["", "bonjour", " Marc", "the tail speaks for a missing context"]]
		AssertEqual(Row[3], _LPCE_Typed(Row[1], Row[2], "Marc"), Row[4])
}
Test("LLM parser: a plain completion adds a space only when the caret touches a word", _LPCE_Caret)





; ================================
; ================================
; ======= 2/ Empty labels ========
; ================================
; ================================

_LPCE_EmptyLabels() {
	for NewLine in ["`n", "`r`n"] {
		AssertEqual(" là", _LPCE_Typed("je vais", "je vais", "TAIL_CORRECTED:" . NewLine . "NEXT_WORDS: là"),
			"an empty correction never types the next label")
		AssertEqual("", _LPCE_Typed("je vais", "je vais", "TAIL_CORRECTED: je vais" . NewLine . "NEXT_WORDS:" . NewLine
			. "J'ai corrigé la phrase."), "a finished sentence gets no word, not the model's comment")
		AssertEqual("", _LPCE_Typed("je vais", "je vais", "REWRITE:" . NewLine . "Voici la phrase."),
			"an empty rewrite replaces nothing")
	}
	AssertEqual(" là", _LPCE_Typed("je vais", "je vais", "TAIL_CORRECTED :`t je vais`nNEXT_WORDS :  là"),
		"the spaces around a value are no part of it")
}
Test("LLM parser: an empty label reads as empty, whatever the next line holds", _LPCE_EmptyLabels)
