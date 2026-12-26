; tests/unit/ai/prediction/parser/test_parser_typed_words_kept.ahk

; ==============================================================================
; MODULE: Typed Words An Answer Must Not Erase (Windows)
; DESCRIPTION:
; What a prediction erases when the typed text holds straight apostrophes, when
; the person limits the words a prediction adds, and around no-break spaces.
;
; ROOT CAUSE ENCODED:
; The answer is written with typographic apostrophes and was compared with the
; straight ones as typed: accepting a plain continuation of "c'est bien" erased
; everything from the "c" and typed it again. The word limit also cut the
; repeated words, so a limit under five erased the end of the typed text.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================================
; =============================================
; ======= 1/ What The Prediction Erases =======
; =============================================
; =============================================

; "3 [au suite]", or "refused"; what is erased is named as it was typed.
_LPWK_Outcome(Typed, Block, MaxWords := 15) {
	Pred := LLM_Parser_ProcessPrediction(Typed, Typed, Block, 1, MaxWords)
	if !(Pred is Map)
		return "refused"
	return "-[" . Pred.Get("deleted_text", "") . "] +[" . Pred["to_type"] . "]"
}

_LPWK_Reply(Corrected, Next) => "TAIL_CORRECTED: " . Corrected . "`nNEXT_WORDS: " . Next

_LPWK_Apostrophes() {
	for Row in [
			["c'est bien", "c'est bien", "fini", "-[] +[ fini]"],
			["c'est bien", "c’est bien", "d'accord", "-[] +[ d’accord]"],
			["c’est bien", "c'est bien", "fini", "-[] +[ fini]"],
			; Only the wrong letters go
			["j'ai vu l'eua", "j'ai vu l'eau", "couler", "-[ua] +[au couler]"],
			; An apostrophe among the erased letters is named as typed
			["vu l'aeu", "vu l'eau", "ici", "-[aeu] +[eau ici]"], ["je d'orl", "je dors", "ici", "-['orl] +[ors ici]"]]
		AssertEqual(Row[4], _LPWK_Outcome(Row[1], _LPWK_Reply(Row[2], Row[3])), "<" . Row[1] . "> as <" . Row[2] . ">")
}
Test("LLM parser: a typed straight apostrophe is not a mistake (llm-parser-typed-apostrophe)", _LPWK_Apostrophes)

_LPWK_Span() {
	Pred := LLM_Parser_ProcessPrediction("puis j'ai vu l'eua", "j'ai vu l'eua", _LPWK_Reply("j'ai vu l'eau", "ici"))
	; The accept step erases only while the span still ends the text as it was typed
	AssertEqual(Pred["span"], SubStr("puis j'ai vu l'eua", -StrLen(Pred["span"])), "the span is the typed text")
	AssertTrue(InStr(Pred["span"], "l'eua", true) > 0, "with its straight apostrophe")
	Rewrite := LLM_Parser_ProcessPrediction("c'est bein", "c'est bein", "REWRITE: C'est bien.")
	AssertEqual("c'est bein", Rewrite["span"], "and so is the span of a rewrite")
}
Test("LLM parser: the erased span keeps the typed apostrophes (llm-parser-typed-apostrophe)", _LPWK_Span)

_LPWK_Untagged() {
	AssertEqual("-[] +[ fini]", _LPWK_Outcome("c'est", "c'est fini"), "a repeated typed word is not typed twice")
}
Test("LLM parser: a plain answer repeating a typed apostrophe adds the new words only (llm-parser-typed-apostrophe)", _LPWK_Untagged)

_LPWK_WordLimit() {
	Typed := "je vois le chat noir"
	for Row in [[1, "-[] +[ qui]"], [2, "-[] +[ qui dort]"], [3, "-[] +[ qui dort ici]"], [0, "-[] +[ qui dort ici]"]]
		AssertEqual(Row[2], _LPWK_Outcome(Typed, _LPWK_Reply(Typed, "qui dort ici"), Row[1]), "limit of " . Row[1])
	AssertEqual("-[chta] +[chat noir]", _LPWK_Outcome("je vois le chta", _LPWK_Reply("je vois le chat", "noir"), 1),
		"a word past the limit is still corrected")
}
Test("LLM parser: the word limit spares the typed words an answer repeats (llm-parser-limit-typed-words)", _LPWK_WordLimit)





; ===================================
; ===================================
; ======= 2/ No-Break Spacing =======
; ===================================
; ===================================

_LPWK_Guillemets() {
	Nbsp := Chr(0x00A0)
	for Row in [["« a » b", "«~a~» b"], ["a«b»c", "a«b»c"], ["« a » « b »", "«~a~» «~b~»"], ["l'a", "l’a"], ["a : b", "a~: b"]]
		AssertEqual(StrReplace(Row[2], "~", Nbsp), _LLM_Parser_ApplyFrenchTypography(Row[1]), "<" . Row[1] . ">")
}
Test("LLM parser typography: the spaces inside guillemets do not break (llm-parser-guillemets)", _LPWK_Guillemets)

_LPWK_BlankCosts() {
	Nbsp := Chr(0x00A0)
	Narrow := Chr(0x202F)
	for Row in [[Nbsp, " ", 1], [" ", Narrow, 1], [Nbsp, Narrow, 1], [Nbsp, ",", 1000], [",", Narrow, 1000], ["a", Nbsp, 1000]]
		AssertEqual(Row[3], _LLM_Parser_TokenSubCost(Row[1], Row[2]), "blank costs, case " . A_Index)
}
Test("LLM parser tokens: a no-break space is a blank like another (llm-parser-guillemets)", _LPWK_BlankCosts)

_LPWK_Edges() {
	Nbsp := Chr(0x00A0)
	Narrow := Chr(0x202F)
	for Row in [["", "", ""], ["a", "a", "a"], [" a b ", "a b", "a b"], [Nbsp . "a" . Narrow, "a", "a"], [Narrow . " a" . Nbsp . "`n", "a", "a"],
			[". … a.b …", ". … a.b …", "a.b"], [Nbsp . ". ", ".", ""], [" " . Nbsp, "", ""]] {
		AssertEqual(Row[2], _LLM_Parser_TrimSpacing(Row[1]), "blanks, case " . A_Index)
		AssertEqual(Row[3], _LLM_Parser_StripPadding(Row[1]), "blanks and dots, case " . A_Index)
	}
}
Test("LLM parser: no-break spaces at the ends of an answer are blanks (llm-parser-no-break-edges)", _LPWK_Edges)

_LPWK_BareWords() {
	for Row in [["Bon", "bon"], ["ÉTÉ,", "été"], ["«" . Chr(0x00A0) . "Bon" . Chr(0x202F) . "!", "bon"], ["bon" . Chr(0x00A0) . "»", "bon"],
			["l’eau", "l’eau"], ["?!", ""], ["", ""], ["a-b", "ab"]]
		AssertEqual(Row[2], _LLM_Parser_BareWord(Row[1]), "<" . Row[1] . ">")
	Typed := "il dit «" . Chr(0x00A0) . "bon"
	for Row in [["bon courage", "-[] +[ courage]"], ["«" . Chr(0x00A0) . "bon courage", "-[] +[ courage]"], ["bonne nuit", "-[] +[ bonne nuit]"]]
		AssertEqual(Row[2], _LPWK_Outcome(Typed, Row[1]), Row[1])
}
Test("LLM parser: a word stuck to a guillemet is recognized when repeated (llm-parser-no-break-edges)", _LPWK_BareWords)
