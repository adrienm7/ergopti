; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_parser_correction_start.ahk

; ==============================================================================
; MODULE: Regression — a word the correction replaces is always erased
;         (llm-parser-replaced-word-kept)
; DESCRIPTION:
; A tagged reply may repeat only the end of the text. The parser used to drop
; every leading erasure of the alignment as text the model had left out, even when
; it was the word being replaced: "le chta" corrected to "le chat" was typed as
; "le chtale chat". Each case compares the text on screen once the prediction is
; accepted, or the refusal. Mirrors the Linux test of the shared Lua parser,
; test_parser_correction_start.lua.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Text On Screen =======
; =================================
; =================================

/**
 * Applies a prediction to the text it was made for.
 * @param {String} Text
 * @param {String} Block Reply of the model.
 * @param {String} Tail End of the text the model was asked to correct.
 * @returns {String} Text once the prediction is accepted, or "refused".
 */
_TPCS_Accepted(Text, Block, Tail) {
	Pred := LLM_Parser_ProcessPrediction(Text, Tail, Block)
	if !(Pred is Map)
		return "refused"
	return SubStr(Text, 1, StrLen(Text) - Pred["deletes"]) . Pred["to_type"]
}

; Each row: text, corrected end, next words, expected screen, tail (all by default).
_TPCS_CheckRows(Rows) {
	for _, Row in Rows {
		Block := "TAIL_CORRECTED: " . Row[2] . "`nNEXT_WORDS: " . Row[3]
		Tail := Row.Length >= 5 ? Row[5] : Row[1]
		AssertEqual(Row[4], _TPCS_Accepted(Row[1], Block, Tail),
			"«" . Row[1] . "» corrected to «" . Row[2] . "»")
	}
}

_TPCS_ReplacedWords() {
	_TPCS_CheckRows([
		["le chta", "le chat", "dort", "le chat dort"],
		["le chat noir", "le chien noir", "fin", "le chien noir fin"],
		["a b c", "a c", "d", "a c d"],
		["le la chat", "le chat", "dort", "le chat dort"],
		["mon vlo ruge", "un velo rouge", "fin", "un velo rouge fin"],
		["le chta ", "le chat", "dort", "le chat dort"],
		["je vois le chta", "chat", "dort", "je vois le chat dort", "chta"],
		["je vois  le  chta", "un chat", "dort", "je vois  un chat dort", "le chta"],
		; An erasure of more than ten characters the preview cannot show is refused.
		["un deux trois", "un trois", "fin", "refused"]
	])
}
Test("llm-parser: a replaced word is erased (llm-parser-replaced-word-kept)", _TPCS_ReplacedWords)

_TPCS_WordsLeftOut() {
	_TPCS_CheckRows([
		["je vois le chat", "le chat", "dort", "je vois le chat dort"],
		["le chat, le chien", "le chien", "dort", "le chat, le chien dort"],
		["je vois le xhat", "chat", "dort", "je vois le chat dort"],
		["je vais au parc et vais manger", "je vais manger", "fin", "je vais au parc et je vais manger fin", "vais manger"],
		["Bonjour. suis content", "Je suis content", "fin", "Bonjour. Je suis content fin", "suis content"],
		["suis content", "je suis content", "fin", "je suis content fin"]
	])
}
Test("llm-parser: text the correction leaves out is kept (llm-parser-replaced-word-kept)", _TPCS_WordsLeftOut)

_TPCS_AmbiguousStart() {
	_TPCS_CheckRows([
		["je vois le chta", "chat", "fin", "refused"],
		["je vais maison", "à maison", "fin", "refused"],
		["arc-en-ceil", "ciel", "fin", "refused"]
	])
}
Test("llm-parser: a correction that tells nowhere where it starts is refused (llm-parser-replaced-word-kept)", _TPCS_AmbiguousStart)





; ==============================================
; ==============================================
; ======= 2/ No-Break Spaces And Preview =======
; ==============================================
; ==============================================

_TPCS_NoBreakSpaces() {
	Nbsp := Chr(0x00A0)
	_TPCS_CheckRows([
		["", Nbsp . "a", "b", "a b"],
		["b", Nbsp . "c b", "d", "c b d"],
		["a b", Nbsp . "b", "c", "a b c"],
		["je vais  ", "je vais" . Nbsp, "au", "je vais" . Nbsp . "au"]
	])
	AssertEqual("c b", _TPCS_Accepted("b", "REWRITE: " . Nbsp . "c b", "b"),
		"a rewrite does not start with the space the model put before it")
}
Test("llm-parser: a space before the correction corrects nothing (llm-parser-replaced-word-kept)", _TPCS_NoBreakSpaces)

_TPCS_Preview() {
	Pred := LLM_Parser_ProcessPrediction("le chta", "le chta", "TAIL_CORRECTED: le chat`nNEXT_WORDS: dort")
	AssertTrue(Pred is Map, "the correction must be offered")
	AssertEqual(4, Pred["deletes"], "only the replaced word is erased")
	AssertEqual("chat dort", Pred["to_type"], "only the replacement and the next word are typed")
	AssertEqual(" dort", Pred["nw"], "the next word is shown as new, not as a correction")
	AssertTrue(Pred["has_corrections"], "the replacement is shown as a correction")
}
Test("llm-parser: a replaced word is previewed as corrected (llm-parser-replaced-word-kept)", _TPCS_Preview)
