; tests/unit/hotstrings/engine/template/values/test_text_pieces.ahk

; ==============================================================================
; MODULE: Template Text Pieces
; DESCRIPTION:
; The small operations every template goes through: characters counted as a reader
; counts them, lines and words cut apart, and the backslashes of a tag read.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Characters =======
; =============================
; =============================

; A list as one text, its parts separated by « ¦ ».
_TXP_Joined(List) {
	Text := ""
	for Index, Part in List
		Text .= (Index > 1 ? "¦" : "") . Part
	return List.Length . ":" . Text
}

; Checks « argument…, answer » rows of a function.
_TXP_AssertAll(Name, Function, Rows) {
	for Row in Rows {
		Expected := Row.Pop()
		Answer := Function.Call(Row*)
		if Answer is Array
			Answer := _TXP_Joined(Answer)
		Given := ""
		for Argument in Row
			Given .= " « " . (Argument is Array ? Argument.Length . " parts" : IsObject(Argument) ? "a " . Type(Argument) : Argument) . " »"
		AssertExact(Expected, Answer, Name . " of" . Given)
	}
}

_TXP_Characters() {
	First := Chr(0x10000), Last := Chr(0x10FFFF), High := Chr(0xD800), HighEnd := Chr(0xDBFF), Low := Chr(0xDC00), LowEnd := Chr(0xDFFF)
	Before := Chr(0xD7FF), After := Chr(0xE000)
	Rows := [["", 0, "0:"], ["a", 1, "1:a"], ["é€", 2, "2:é¦€"], ["a😀b", 3, "3:a¦😀¦b"], [First . Last, 2, "2:" . First . "¦" . Last], [Last . First, 2, "2:" . Last . "¦" . First],
		["😀😀", 2, "2:😀¦😀"], [High, 1, "1:" . High], [Low, 1, "1:" . Low], [Low . High, 2, "2:" . Low . "¦" . High], [High . High, 2, "2:" . High . "¦" . High], [Low . Low, 2, "2:" . Low . "¦" . Low],
		[High . Low . Low, 2, "2:" . High . Low . "¦" . Low], [High . High . Low, 2, "2:" . High . "¦" . High . Low], [HighEnd . LowEnd, 1, "1:" . Last],
		[High . After, 2, "2:" . High . "¦" . After], [Before . Low, 2, "2:" . Before . "¦" . Low], [High . Before, 2, "2:" . High . "¦" . Before], [HighEnd . "a", 2, "2:" . HighEnd . "¦a"]]
	for Row in Rows {
		AssertExact(Row[3], _TXP_Joined(HsTplChars(Row[1])), "the characters of row " . A_Index)
		AssertExact(Row[2], HsTplLength(Row[1]), "the length of row " . A_Index)
	}
	_TXP_AssertAll("the place", HsTplPosition, [["abc", 1, 1], ["abc", 3, 3], ["a😀b", 2, 2], ["a😀b", 4, 3], ["😀😀b", 5, 3], ["ab", 3, 3]])
	_TXP_AssertAll("the slice", HsTplJoin, [[["a", "b", "c"], 1, 3, "abc"], [["a", "b", "c"], 2, 2, "b"], [["a", "b", "c"], 2, 3, "bc"], [["a", "b", "c"], 3, 2, ""], [[], 1, 0, ""]])
	_TXP_AssertAll("the list", HsTplJoinWith, [[["a", "b", "c"], "-+", "a-+b-+c"], [["a"], "-", "a"], [[], "-", ""], [["", ""], "-", "-"]])
}
Test("template text: one emoji is one character (template-text-pieces)", _TXP_Characters)

_TXP_DigitsAndCopies() {
	Digits := ""
	loop 200
		if HsTplIsDigit(Chr(A_Index))
			Digits .= Chr(A_Index)
	AssertExact("0123456789", Digits, "the digits")
	AssertFalse(HsTplIsDigit(""), "nothing is no digit")
	AssertFalse(HsTplIsDigit("12"), "two digits are not one")
	_TXP_AssertAll("copies", HsTplRepeat, [["ab", 3, "ababab"], ["ab", 1, "ab"], ["ab", 2, "abab"], ["ab", 0, ""], ["ab", -1, ""], ["ab", -3, ""], [" ", 2, "  "], ["", 5, ""], ["-", 12, "------------"]])
}
Test("template text: digits and copies (template-text-pieces)", _TXP_DigitsAndCopies)





; =========================================
; =========================================
; ======= 2/ Lines and replacements =======
; =========================================
; =========================================

_TXP_Lines() {
	Hard := Chr(0xA0)
	_TXP_AssertAll("trim", HsTplTrim, [[" `t`r`n`f`va b`v`f`n`r`t ", "a b"], [Hard . "a" . Hard, Hard . "a" . Hard], ["", ""], [" `n ", ""], ["a", "a"]])
	_TXP_AssertAll("lines", HsTplLines, [["a`nb`r`nc`rd", "4:a¦b¦c¦d"], ["a", "1:a"], ["", "1:"], ["a`n", "2:a¦"], ["`n`na", "3:¦¦a"], ["a`n`rb", "3:a¦¦b"], ["a`r`r`nb", "3:a¦¦b"]])
	_TXP_AssertAll("squash", HsTplSquash, [["a  b", "a b"], ["a`t`r`n`f`v b", "a b"], ["a`fb`vc`td`ne`rf", "a b c d e f"], ["  a  ", " a "], ["", ""], ["a" . Hard . "b", "a" . Hard . "b"], ["fxrtn", "fxrtn"]])
	_TXP_AssertAll("replace", HsTplReplaceAll, [["abcabc", "b", "X", "aXcaXc"], ["aAa", "a", "b", "bAb"], ["aaaa", "aa", "b", "bb"], ["aaa", "aa", "b", "ba"], ["abc", "z", "y", "abc"],
		["abab", "ab", "", ""], ["aba", "a", "aa", "aabaa"], ["", "a", "b", ""], ["a", "a", "b", "b"], ["xab", "ab", "abc", "xabc"]])
}
Test("template text: lines, spaces and replacements (template-text-pieces)", _TXP_Lines)





; ==============================
; ==============================
; ======= 3/ Backslashes =======
; ==============================
; ==============================

_TXP_Backslashes() {
	_TXP_AssertAll("split", HsTplSplit, [["a,b,c", ",", "3:a¦b¦c"], ["a\,b,c", ",", "2:a\,b¦c"], ["a\\,b", ",", "2:a\\¦b"], ["a\\\,b", ",", "1:a\\\,b"], ["", ",", "1:"], [",", ",", "2:¦"], [",,a", ",", "3:¦¦a"],
		["a,", ",", "2:a¦"], ["a\", ",", "1:a\"], ["a|b,c", "|", "2:a¦b,c"], ["ab,\", ",", "2:ab¦\"], ["\,,b", ",", "2:\,¦b"]])
	_TXP_AssertAll("find", HsTplFindUnescaped, [["ab:c", ":|", 3], ["ab|c:", ":|", 3], [":a", ":|", 1], ["a\:b:", ":|", 5], ["a\\:b", ":|", 4], ["\:|", ":|", 3], ["abc", ":|", 0], ["", ":|", 0], ["a\", ":|", 0], ["ab:", ":|", 3], ["a\:", ":|", 0]])
	_TXP_AssertAll("unescape tag", HsTplUnescapeTag, [["\{\}\|\,\:\=\~", "{}|,:=~"], ["\n\t\d\.\;\a", "\n\t\d\.\;\a"], ["a\\b", "a\\b"], ["\\{", "\\{"], ["\\\{", "\\{"], ["\\\\,", "\\\\,"], ["a\", "a\"], ["", ""], ["a{b", "a{b"], ["\,,", ",,"], ["x\,y", "x,y"]])
	_TXP_AssertAll("unescape text", HsTplUnescapeText, [["a\nb\tc\\d", "a`nb`tc\d"], ["\\n", "\n"], ["\\\n", "\`n"], ["\N\T", "\N\T"], ["\x\", "\x\"], ["", ""], ["n\nn", "n`nn"], ["t\tt", "t`tt"], ["\\\\", "\\"], ["a\", "a\"], ["ab", "ab"]])
	_TXP_AssertAll("literal", HsTplLiteral, [["a\,b\nc", "a,b`nc"], ["\\n", "\n"], ["\\\{", "\{"], ["\\\\", "\\"], ["\|\t|", "|`t|"]])
}
Test("template text: what a backslash protects in a tag (template-text-pieces)", _TXP_Backslashes)
