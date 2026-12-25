; tests/unit/ai/prediction/parser/test_parser_ties_and_sizes.ahk

; ==============================================================================
; MODULE: Parser Ties And Sizes (Windows)
; DESCRIPTION:
; The shortest texts the parser compares, the alignment it prefers when two
; cost the same, and the answers too large to be read.
;
; ROOT CAUSE ENCODED:
; An answer cut to the word limit before its size was checked let a runaway
; model through, and a wrong first row in the grid took one word for another.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ The Shortest Texts =======
; =====================================
; =====================================

_LPTS_Distances() {
	for Row in [["ab", "b", 1], ["b", "ab", 1], ["a", "a", 0], ["a", "b", 1], ["", "ab", 2], ["ab", "", 2]]
		AssertEqual(Row[3], _LLM_Parser_CharLev(Row[1], Row[2]), Row[1] . " to " . Row[2])
	Curly := Chr(0x2019)
	for Row in [["a", Curly, 1], [Curly, "a", 1], [Curly, ",", 1000], [",", Curly, 1000], ["ab", "c", 1000], ["c", "ab", 1000], ["a", "b", 1]]
		AssertEqual(Row[3], _LLM_Parser_TokenSubCost(Row[1], Row[2]), Row[1] . " replaced by " . Row[2])
}
Test("LLM parser tokens: one character is compared as any word", _LPTS_Distances)

_LPTS_Ops(Before, After) {
	Text := ""
	for Op in _LLM_Parser_TokenDiffOps(Before, After, "", false, &Kept, &Ambiguous)
		Text .= (A_Index == 1 ? "" : ", ") . Op["type"] . (Op.Has("t1") ? "[" . Op["t1"] . "]" : "") . (Op.Has("t2") ? "[" . Op["t2"] . "]" : "")
	return Text
}

_LPTS_Alignments() {
	for Row in [["", "a,b", "ins[a], ins[,], ins[b]"], ["", "a", "ins[a]"], ["a", "", ""], ["a", "a", "equal[a][a]"],
			; Replacing the letter costs as much as writing another: the letter is replaced
			["a", "x b", "ins[x], ins[ ], sub[a][b]"]]
		AssertEqual(Row[3], _LPTS_Ops(Row[1], Row[2]), "<" . Row[1] . "> to <" . Row[2] . ">")
}
Test("LLM parser tokens: a word is replaced rather than written beside another", _LPTS_Alignments)

_LPTS_OneLetter() {
	Plain := LLM_Parser_ProcessPrediction("", "", "a")
	AssertTrue(Plain is Map, "one letter is an answer")
	AssertEqual("a", Plain["to_type"])
}
Test("LLM parser plain: one letter is an answer", _LPTS_OneLetter)





; ============================
; ============================
; ======= 2/ The Sizes =======
; ============================
; ============================

_LPTS_Oversized() {
	; Two thousand words of two letters: past the byte limit, far past the word limit
	Long := ""
	Loop 2000
		Long .= "ab "
	for Row in [["TAIL_CORRECTED: mot`nNEXT_WORDS: " . Long, "the next words"], ["TAIL_CORRECTED: " . Long . "`nNEXT_WORDS: mot", "the corrected text"]] {
		Lines := _LACN_Logged(LLM_Parser_ProcessPrediction.Bind("mot", "mot", Row[1], 1, 5))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "model text exceeds the shared parser resource limits"), Row[2] . ": the log says why")
		AssertEqual("", LLM_Parser_ProcessPrediction("mot", "mot", Row[1], 1, 5), Row[2] . ": refused whole, not cut to the word limit")
	}
}
Test("LLM parser record: an answer past the size limit is refused before its words are counted", _LPTS_Oversized)

_LPTS_LimitsReadOnce() {
	AssertTrue(_LLM_Parser_DiffWithinLimits("a", "b"), "read at the first use")
	Within := false
	_AAG_WithFn(FSReadStrict, (Self, Path) => _LAUR_Throw("read again"), () => Within := _LLM_Parser_DiffWithinLimits("a", "b"))
	AssertTrue(Within, "then kept")
}
Test("LLM parser limits: the policy is read once", _LPTS_LimitsReadOnce)
