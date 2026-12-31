; tests/unit/ai/prediction/parser/test_parser_bare_answers.ahk

; ==============================================================================
; MODULE: Answers Made Of Punctuation (Windows)
; DESCRIPTION:
; What the parser makes of an answer that holds no word: dots left once a stray
; bracket is taken off, and a correction that replaces typed punctuation.
; ==============================================================================

#Requires AutoHotkey v2.0

_LPBA_DotsAlone() {
	for Block in ["1... ...]", "1... " . Chr(0x2026) . "]"]
		AssertEqual("", LLM_Parser_ProcessPrediction("...1", "...1", Block, 1, 15), "« " . Block . " » offers no text")
	Pred := LLM_Parser_ProcessPrediction("...1", "...1", "1... oui]", 1, 15)
	AssertTrue(Pred is Map, "the same answer with a word is offered")
}
Test("LLM parser: an answer reduced to dots is no prediction", _LPBA_DotsAlone)

_LPBA_CorrectionWithoutWord() {
	Pred := LLM_Parser_ProcessPrediction("bien ici", "ici", "REWRITE: !", 1, 15)
	AssertTrue(Pred is Map)
	AssertEqual("ici", Pred["deleted_text"])
	AssertEqual("!", Pred["to_type"])
	AssertEqual("", Pred["nw"], "punctuation alone continues nothing")
	AssertEqual(1, Pred["chunks"].Length)
	AssertEqual("insert:!", Pred["chunks"][1]["type"] . ":" . Pred["chunks"][1]["text"])
}
Test("LLM parser: a correction without a word adds no new word", _LPBA_CorrectionWithoutWord)
