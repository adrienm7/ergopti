; tests/unit/ai/prediction/parser/test_parser_repeated_words.ahk

; ==============================================================================
; MODULE: Words A Reply Repeats (Windows)
; DESCRIPTION:
; What is left of an untagged reply once the words the person typed are taken out,
; whatever blanks and punctuation surround them on either side.
;
; ROOT CAUSE ENCODED:
; The spaces inside the reply's guillemets do not break while the typed ones do:
; the same « Bonjour » was one word on one side and three on the other, nothing
; matched, and the quotation was typed twice.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ What Is New =======
; ==============================
; ==============================

; ~ stands for a no-break space, ^ for a narrow one.
_LPRW_Text(Shown) => StrReplace(StrReplace(Shown, "~", Chr(0x00A0)), "^", Chr(0x202F))

_LPRW_Rest() {
	; Typed text, reply, what is new
	for Row in [
			["Il a dit « Bonjour »", "«~Bonjour~» et il part", "et il part"],
			["Il a dit « Bonjour » ", "«~Bonjour~» et il part", "et il part"],
			["Il a dit « Bonjour »", "Bonjour~» et il part", "et il part"],
			["Il a dit « Bonjour", "«~Bonjour~» et il part", "~» et il part"],
			["Il a dit « Bonjour~", "«~Bonjour~» et il part", "» et il part"],
			["Il a dit «", "«~Bonjour~»", "~Bonjour~»"],
			["Il a dit « ", "«~Bonjour~»", "Bonjour~»"],
			["Il a dit «~", "«Bonjour", "Bonjour"],
			["«", "«~Bonjour", "~Bonjour"],
			["Il a dit", "«~Bonjour~»", "«~Bonjour~»"],
			["Il a dit «", "»~Bonjour", "»~Bonjour"],
			["Il a dit »", "«~Bonjour", "«~Bonjour"],
			["Il a dit «Oui", "«~Bonjour", "«~Bonjour"],
			["Tu viens ?", "Tu viens^? Oui", "Oui"],
			["Tu viens?", "Tu viens^? Oui", "Oui"],
			["Tu viens", "Tu viens^? Oui", "^? Oui"],
			["Tu viens ?!", "viens^?! Oui", "Oui"],
			["Tu viens ?", "viens^! Oui", "viens^! Oui"],
			["Le chat !", "Chat noir", "Chat noir"],
			["Le chat!", "Chat noir", "noir"],
			["Le chat,", "chat, noir", "noir"],
			["Le chat,", "chat noir", "noir"],
			["a - b", "a b  c", "c"],
			["je  vais", "JE VAIS au", "au"],
			["vais", "je vais", "je vais"],
			["a a", "a a b", "b"],
			["a b", "a", "a"],
			["", "a", "a"],
			["a", "", ""],
			["?", "? a", "? a"],
			["a", "a", ""]]
		AssertEqual(_LPRW_Text(Row[3]), LLM_Parser_StripRepeated(_LPRW_Text(Row[1]), _LPRW_Text(Row[2]), 21), "<" . Row[1] . "> then <" . Row[2] . ">")
}
Test("LLM parser repeated words: a quotation is recognized whatever its spaces (llm-parser-guillemets-repeated)", _LPRW_Rest)

_LPRW_Limit() {
	Words := ""
	loop 21
		Words .= " mot" . Chr(96 + A_Index)
	Words := SubStr(Words, 2)
	AssertEqual("fin", LLM_Parser_StripRepeated("x " . Words, Words . " fin", 21), "twenty-one words are recognized")
	AssertEqual("x " . Words . " fin", LLM_Parser_StripRepeated("x " . Words, "x " . Words . " fin", 21), "a twenty-second is not looked for")
}
Test("LLM parser repeated words: the end of the text is searched, not all of it (llm-parser-guillemets-repeated)", _LPRW_Limit)





; =====================================
; =====================================
; ======= 2/ Runs Of Characters =======
; =====================================
; =====================================

_LPRW_Runs() {
	for Row in [["", ""], ["  ", ""], ["a", "|a|1"], ["« L’eau », puis", "«||1 |l’eau|7 »,||10 |puis|15"],
			["(«Bon»)!  x", "(«|bon»)!|8 |x|11"], ["a-b.", "|ab.|4"]] {
		Line := ""
		for Piece in _LLM_Overlap_Runs(Row[1])
			Line .= (A_Index == 1 ? "" : " ") . Piece["head"] . "|" . Piece["word"] . Piece["tail"] . "|" . Piece["last"]
		AssertEqual(Row[2], Line, "<" . Row[1] . ">")
	}
}
Test("LLM parser repeated words: a run holds a word and the marks around it (llm-parser-guillemets-repeated)", _LPRW_Runs)
