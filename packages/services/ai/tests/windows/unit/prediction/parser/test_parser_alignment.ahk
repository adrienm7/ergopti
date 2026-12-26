; tests/unit/ai/prediction/parser/test_parser_alignment.ahk

; ==============================================================================
; MODULE: Parser Alignment Steps (Windows)
; DESCRIPTION:
; Each step of the word alignment against values worked out by hand: what the
; text left out of a correction costs, where a correction may start, the grid of
; costs, then the operations, the kept words and the doubt they give together.
; The operations are those of the shared Lua parser for the same texts.
;
; ROOT CAUSE ENCODED:
; A start priced or placed one word off erases a word the person meant to keep,
; or types the correction beside the word it replaces.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================================
; ===============================================
; ======= 1/ Where A Correction May Start =======
; ===============================================
; ===============================================

; Numbers as "0,2,3"; flags are 1 and 0.
_LPAL_Numbers(Values) {
	Line := ""
	for Value in Values
		Line .= (A_Index == 1 ? "" : ",") . Integer(Value)
	return Line
}

_LPAL_Spacing() {
	Nbsp := Chr(0x00A0)
	Narrow := Chr(0x202F)
	for Row in [[" ", true], ["`t", true], [Nbsp, true], [Narrow, true], [Nbsp . " " . Narrow, true],
			["", false], ["a", false], ["a ", false], [" a", false], [" a ", false], [",", false]]
		AssertEqual(Row[2], _LLM_Parser_IsSpacingToken(Row[1]), "spacing, case " . A_Index)
}
Test("LLM parser alignment: only blanks make a spacing token", _LPAL_Spacing)

_LPAL_KeptPrices() {
	for Row in [
			; No tail given: the whole text was to be repeated
			["je vois le chat", "", "0,2,3,7,8,10,11,15"],
			["je vois le chat", "le chat", "0,0,0,0,0,2,3,7"],
			["je vois le chat", "chat", "0,0,0,0,0,0,0,4"],
			["je vois", "je vois", "0,2,3,7"],
			; A tail longer than the text covers all of it, its first blank included
			["je vois", "un je vois", "0,2,3,7"],
			[" le", "a le", "0,1,3"],
			[" le", "le", "0,0,2"],
			; The blanks of the tail are not compared
			["a  b c", "b" . Chr(0x00A0) . "c", "0,0,0,1,2,3"],
			["le chat ", "chat", "0,0,0,4,5"],
			["a b", "  ", "0,0,0,0"],
			["", "", "0"], ["", "a", "0"]]
		AssertEqual(Row[3], _LPAL_Numbers(_LLM_Parser_KeptTextPrices(_LLM_Parser_Tokenize(Row[1]), Row[2])),
			"<" . Row[1] . "> asked for <" . Row[2] . ">")
}
Test("LLM parser alignment: leaving out a part of the tail costs its length", _LPAL_KeptPrices)

_LPAL_Places() {
	for Row in [
			; Nothing typed but blanks: the correction comes after them
			["", "x", "1"], ["  ", "x", "0,1"],
			; A word starts neither against a word, nor before a blank, nor after the last word
			["le chat", "x", "1,0,1,0"], ["le chat ", "x", "1,0,1,0,0"],
			[" le", "x", "0,1,0"], ["a,b", "x", "1,0,1,0"],
			; A sign sticks to a word
			["le chat", ",", "1,1,1,0"], [" le", ",", "1,1,0"], ["le chat", " ", "1,1,1,0"],
			["le" . Chr(0x00A0), "x", "1,0,0"]]
		AssertEqual(Row[3], _LPAL_Numbers(_LLM_Parser_InsertionPlaces(_LLM_Parser_Tokenize(Row[1]), Row[2])),
			"<" . Row[2] . "> in <" . Row[1] . ">")
}
Test("LLM parser alignment: a correction starts between two words, never against one", _LPAL_Places)





; ===========================
; ===========================
; ======= 2/ The Grid =======
; ===========================
; ===========================

; The grid of one text and one correction, its starts and places given.
_LPAL_Grid(Typed, Corrected, Starts, Places) {
	Grid := Map("tokens1", _LLM_Parser_Tokenize(Typed), "tokens2", _LLM_Parser_Tokenize(Corrected),
		"starts", Starts, "places", Places, "cells", [], "lengths1", [], "lengths2", [])
	for Token in Grid["tokens1"]
		Grid["lengths1"].Push(StrLen(Token))
	for Token in Grid["tokens2"]
		Grid["lengths2"].Push(StrLen(Token))
	Grid["unit"] := Grid["tokens1"].Length + 1
	return Grid
}

_LPAL_Cells() {
	for Row in [
			[[0, 3, 6, 9], "0,4 4,4 6,8 10,6", "the whole text was to be repeated"],
			[[0, -1, -2, 1], "0,4 4,4 -2,2 2,-2", "only the last word was"]] {
		Grid := _LPAL_Grid("a b", "b", Row[1], [true, false, true, false])
		_LLM_Parser_FillAlignment(Grid)
		Line := ""
		for Cells in Grid["cells"]
			Line .= (A_Index == 1 ? "" : " ") . _LPAL_Numbers(Cells)
		AssertEqual(Row[2], Line, Row[3])
	}
}
Test("LLM parser alignment: each cell holds the cheapest way there", _LPAL_Cells)

_LPAL_Pairs() {
	; Typed token, corrected token, value before, value of a start here, expected value and start
	for Row in [
			["mot", "mot", 7, 7, 7, true], ["mot", "mot", 7, 6, 6, true], ["mot", "mot", 7, 8, 7, false],
			["mot", "mit", 7, 6, 8, true], ["mot", "chien", 7, 6, 2007, false],
			; Two signs or two blanks alike in kind prove nothing, the same sign does
			[",", ";", 7, 6, 9, false], [",", ",", 7, 6, 6, true], [" ", "  ", 7, 6, 9, false]] {
		Grid := Map("tokens1", [Row[1]], "tokens2", [Row[2]], "cells", [[Row[3]]], "starts", [Row[4]], "unit", 2)
		Value := _LLM_Parser_PairValue(Grid, 1, 1, &StartsHere)
		AssertEqual(Row[5], Value, "value of <" . Row[1] . "> as <" . Row[2] . ">, case " . A_Index)
		AssertEqual(Row[6], StartsHere, "start on <" . Row[1] . "> as <" . Row[2] . ">, case " . A_Index)
	}
	Grid := Map("tokens1", ["mot"], "tokens2", ["un", "mot"], "cells", [[7, 9]], "starts", [0], "unit", 2)
	AssertEqual(9, _LLM_Parser_PairValue(Grid, 1, 2, &StartsHere), "the second corrected word follows the first")
	AssertFalse(StartsHere, "a correction starts with its first word only")
}
Test("LLM parser alignment: a correction starts on a word that looks like its own", _LPAL_Pairs)





; ===================================================
; ===================================================
; ======= 3/ Operations, Kept Words And Doubt =======
; ===================================================
; ===================================================

_LPAL_Aligned(Typed, Corrected, Tail, IsRewrite) {
	Line := ""
	for Op in _LLM_Parser_TokenDiffOps(Typed, Corrected, Tail, IsRewrite, &Kept, &Ambiguous)
		Line .= Op["type"] . (Op.Has("t1") ? "[" . Op["t1"] . "]" : "") . (Op.Has("t2") ? "[" . Op["t2"] . "]" : "") . " "
	Line .= "kept"
	for Token in Kept
		Line .= "[" . Token . "]"
	return Line . (Ambiguous ? " doubtful" : " sure")
}

_LPAL_Operations() {
	Nbsp := Chr(0x00A0)
	Curly := Chr(0x2019)
	for Row in [
			["je vois le chat", "le chat", "", false, "equal[le][le] equal[ ][ ] equal[chat][chat] kept[je][ ][vois][ ] sure"],
			["je vois le chat", "le chat", "", true, "equal[le][le] equal[ ][ ] equal[chat][chat] kept[je][ ][vois][ ] sure"],
			; Unlike the typed word: in doubt when words of the tail were left out, sure when none was
			["je vois le chta", "chat", "", false, "ins[chat] del[chta] kept[je][ ][vois][ ][le][ ] doubtful"],
			["je vois le chta", "chat", "chta", false, "ins[chat] del[chta] kept[je][ ][vois][ ][le][ ] sure"],
			["a", "", "", false, "kept[a] sure"],
			["", "", "", true, "kept sure"],
			; The cases of the shared Lua parser
			["ba a.  chats", "é 1", "", false, "del[a] sub[.][é] sub[  ][ ] ins[1] del[chats] kept[ba][ ] doubtful"],
			["a ", "  " . Curly, "", false, "del[a] sub[ ][  ] ins[" . Curly . "] kept sure"],
			["chat" . Nbsp . "b", " ", "", false, "sub[" . Nbsp . "][ ] del[b] kept[chat] doubtful"],
			[" x  -", "chat ba a", "", false,
				"ins[chat] ins[ ] ins[ba] del[x] sub[  ][ ] ins[a] del[-] kept[ ] doubtful"]]
		AssertEqual(Row[5], _LPAL_Aligned(Row[1], Row[2], Row[3], Row[4]), "<" . Row[1] . "> to <" . Row[2] . ">, case " . A_Index)
}
Test("LLM parser alignment: the text a correction leaves out is kept", _LPAL_Operations)

_LPAL_UnrelatedLongWords() {
	; Words long enough for one replacement to cost less than erasing and typing
	Typed := StrReplace(Format("{:600}", ""), " ", "x")
	Corrected := StrReplace(Typed, "x", "y")
	AssertEqual("sub[" . Typed . "][" . Corrected . "] kept[ab][ ] doubtful",
		_LPAL_Aligned("ab " . Typed, Corrected, "", false))
}
Test("LLM parser alignment: an unrelated word does not tell where the correction starts", _LPAL_UnrelatedLongWords)
