; tests/unit/hotstrings/engine/template/regex/test_patterns.ahk

; ==============================================================================
; MODULE: Template Patterns: What They Accept
; DESCRIPTION:
; What {clipboard|regex:…} understands: every escape, class and quantifier, and
; the patterns refused when the hotstring is loaded. The answers are those of the
; engine the other systems share.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Finding =======
; ==========================
; ==========================

; What a pattern finds in a text: « refused », « too complex » or the text in < >.
_TRP_Find(Pattern, Source, MaxSteps := 100000, MaxDepth := 1000) {
	Program := HsTplRegexCompile(Pattern, 5)
	if !IsObject(Program)
		return Program == "" ? "refused" : "refused with « " . Program . " »"
	Complex := true
	Found := HsTplRegexFind(Program, Source, MaxSteps, MaxDepth, &Complex)
	return Complex ? "too complex" . Found : "<" . Found . ">"
}

; Checks « pattern, text, answer » triples.
_TRP_FindAll(Triples) {
	loop Triples.Length // 3 {
		At := A_Index * 3 - 2
		AssertExact(Triples[At + 2], _TRP_Find(Triples[At], Triples[At + 1]), "« " . Triples[At] . " » in « " . Triples[At + 1] . " »")
	}
}

; The ASCII characters Pattern finds one by one; a control character is written as its number.
_TRP_Matched(Pattern) {
	Program := HsTplRegexCompile(Pattern, 5), Out := ""
	loop 200
		if (HsTplRegexFind(Program, Chr(A_Index), 1000, 100) == Chr(A_Index))
			Out .= (A_Index < 32 || A_Index > 126) ? "(" . A_Index . ")" : Chr(A_Index)
	return Out
}





; =============================
; =============================
; ======= 2/ Characters =======
; =============================
; =============================

_TRP_Letters() {
	Digits := "0123456789", Upper := "ABCDEFGHIJKLMNOPQRSTUVWXYZ", Lower := "abcdefghijklmnopqrstuvwxyz"
	AssertExact(Digits, _TRP_Matched("\d"), "a digit")
	AssertExact(Digits . Upper . "_" . Lower, _TRP_Matched("\w"), "a letter of a word")
	AssertExact("(9)(10)(11)(12)(13) ", _TRP_Matched("\s"), "a space")
	AssertExact("bcd", _TRP_Matched("[b-d]"), "both ends of a range belong to it")
	AssertExact("b", _TRP_Matched("[b-b]"))
	AssertExact("-acz", _TRP_Matched("[acz-]"), "a last dash is a dash")
	AssertExact("-z", _TRP_Matched("[-z]"), "so is a first one")
	AssertExact("]a", _TRP_Matched("[]a]"), "a first bracket is a bracket")
	AssertExact(Digits . "_", _TRP_Matched("[_\d]"))
	AssertExact("-" . Digits . "z", _TRP_Matched("[\d-z]"), "a digit, a dash or a z")
	AssertExact("(9)(10)", _TRP_Matched("[\t-\n]"), "a range between two escapes")
	AssertExact("(13)n", _TRP_Matched("[\rn]"))
	AssertExact("+,-z", _TRP_Matched("[+-\-z]"), "a range up to an escaped dash, then z")
	AssertExact("abcxz", _TRP_Matched("[a-cxz]"), "a range, then two letters")
	AssertExact("-ac", _TRP_Matched("[a\-c]"), "an escaped dash makes no range")
	AssertExact("\]^", _TRP_Matched("[\\\]^]"), "a late ^ is a character")
	AssertExact("^", _TRP_Matched("[\^]"))
	Outside := _TRP_Matched("[^b-~\s]")
	AssertExact(_TRP_Matched("[^b-~\t-\r ]"), Outside)
	AssertTrue(InStr(Outside, "a(127)", true) > 0 && !InStr(Outside, "b", true) && !InStr(Outside, "(9)"), Outside)
	for Pair in [["\D", "\d"], ["\W", "\w"], ["\S", "\s"], ["[^b-d]", "[b-d]"], ["[^]a]", "[]a]"]] {
		Others := _TRP_Matched(Pair[1]), Same := _TRP_Matched(Pair[2])
		loop 127 {
			Shown := (A_Index < 32 || A_Index > 126) ? "(" . A_Index . ")" : Chr(A_Index)
			Alone := HsTplRegexFind(HsTplRegexCompile(Pair[2], 5), Chr(A_Index), 100, 100) == Chr(A_Index)
			Other := HsTplRegexFind(HsTplRegexCompile(Pair[1], 5), Chr(A_Index), 100, 100) == Chr(A_Index)
			AssertTrue(Alone != Other, Pair[1] . " is the contrary of " . Pair[2] . " for " . Shown)
		}
		AssertTrue(Others != "" && Same != "")
	}
}
Test("template patterns: the characters of each class (template-regex)", _TRP_Letters)

_TRP_Escapes() {
	Outside := "", Within := ""
	loop 200 {
		Letter := Chr(A_Index)
		if (_TRP_Find("\" . Letter, "") != "refused")
			Outside .= Letter
		if (_TRP_Find("[\" . Letter . "]", "") != "refused")
			Within .= Letter
	}
	Marks := " !" . Chr(34) . "#$%&'()*+,-./:" . Chr(59) . "<=>?@"
	AssertExact(Marks . "DSW[\]^_" . Chr(96) . "dnrstw{|}~", Outside, "what a backslash may precede")
	AssertExact(Marks . "[\]^_" . Chr(96) . "dnrstw{|}~", Within, "and between brackets")
	for Mark in StrSplit(Marks . "[\]^_" . Chr(96) . "{|}~") {
		AssertExact("<" . Mark . ">", _TRP_Find("\" . Mark, "a" . Mark . "b"), "an escaped mark is itself")
		AssertExact("<" . Mark . ">", _TRP_Find("[\" . Mark . "]", "a" . Mark . "b"), "between brackets too")
	}
	_TRP_FindAll(["a\nb", "a`nb", "<a`nb>", "a\tb", "a`tb", "<a`tb>", "a\rb", "a`rb", "<a`rb>", "\n", "n", "<>", "\t", "t", "<>", "\r", "r", "<>",
		"\😀", "😀", "refused", "\é", "é", "refused", "\", "\", "refused", "?*", "a", "refused", "+{2}", "a", "refused", "a\", "a", "refused", "\dx", "1x", "<1x>", "\Dx", "ax", "<ax>",
		".", "`n", "<>", ".", "`r", "<`r>", ".", "a", "<a>", "a.c", "a`nc abc", "<abc>", "..", "😀é", "<😀é>", "[😀-😂]", "a😁", "<😁>",
		"é", "É", "<>", "[a-z]", "A", "<>", "abc", "xABCabc", "<abc>", "]", "a]", "<]>", "}", "a}", "<}>", "{", "a{", "<{>"])
}
Test("template patterns: what a backslash means before each character (template-regex)", _TRP_Escapes)





; ===================================
; ===================================
; ======= 3/ Refused patterns =======
; ===================================
; ===================================

_TRP_Refused() {
	for Pattern in ["[", "[a", "[]", "[^]", "[^", "[a-", "[a-z", "[\", "[a\", "[\]", "[\q]", "[\D]", "[c-a]", "[a-\d]", "[a-\D]", "[a-\q]", "[a-\", "[a-\]]", "[\d",
		"*", "+", "?", "*a", "a|*", "(+)", "(", "a(b", "((a)", ")", "a)", "(a))", "(?", "(?:a)", "a(?", "^*", "$+", "^?", "^{2}", "$*",
		"a**", "a*+", "a*?", "a+?", "a??", "a?+", "a{2}?", "a{2}*", "a{2}+", "a{2}{3}", "a*{2}", "(a)*?", "(a)*+",
		"a{6}", "a{6,}", "a{0,6}", "a{3,2}", "a{6,7}", "a{18446744073709551617}", "a{1,18446744073709551618}", "a{1,9223372036854775807}", "a{0,1000000000000000}", "a*{2}b", "(a", "a|(", "(a|b"]
		AssertExact("refused", _TRP_Find(Pattern, "aaa"), "« " . Pattern . " »")
}
Test("template patterns: a pattern the three systems do not read alike is refused (template-regex)", _TRP_Refused)

_TRP_Counts() {
	_TRP_FindAll(["a{5}", "aaaaaaa", "<aaaaa>", "a{0,5}", "aaaaaaa", "<aaaaa>", "a{5,}", "aaaaaaa", "<aaaaaaa>", "a{2,}", "aaaaaaa", "<aaaaaaa>", "a{2,2}", "aaa", "<aa>",
		"a{1,3}", "aaaa", "<aaa>", "a{2}b", "aaab", "<aab>", "a{2}", "a", "<>", "a{0}b", "ab", "<b>", "a{002}", "aaa", "<aa>", "a{00000000000000000002}", "aaa", "<aa>", "a{0000}b", "ab", "<b>", "a{3}a", "aaaa", "<aaaa>",
		"a{", "a{", "<a{>", "a{}", "a{}", "<a{}>", "a{x}", "a{x}", "<a{x}>", "a{2", "a{2", "<a{2>", "a{2,", "a{2,", "<a{2,>", "a{,3}", "a{,3}", "<a{,3}>",
		"a{2x}", "a{2x}", "<a{2x}>", "a{2,3", "a{2,3", "<a{2,3>", "a{2,x}", "a{2,x}", "<a{2,x}>", "a{2,3x}", "a{2,3x}", "<a{2,3x}>", "a{2;3}", "a{2;3}", "<a{2;3}>",
		"a*{", "aa{", "<aa{>", "a{2}{", "aaa{", "<aa{>", "a?{x}", "a{x}", "<a{x}>", "^{", "{", "<{>", "$|{", "a{", "<{>", "{2}", "{2}", "<{2}>",
		"a*", "aab", "<aa>", "a*", "baa", "<>", "a+", "baa", "<aa>", "a?", "aa", "<a>", "a?b", "aab", "<ab>", "\d{2}", "a123", "<12>", "[ab]{2}", "cabab", "<ab>",
		"a+b", "aab", "<aab>", "é{2}", "aéé", "<éé>", ".{2}", "😀b", "<😀b>"])
}
Test("template patterns: how many times, and braces that are only braces (template-regex)", _TRP_Counts)

; Each part of the reader answers nothing at all for what it does not know.
_TRP_NothingAtAll() {
	Chars := (Text) => HsTplChars(Text)
	Index := 1
	for Name, Answer in Map("no shorthand", _HsTplRegexShorthand("x"), "a capital is no shorthand", _HsTplRegexShorthand("D"),
		"past the end", _HsTplRegexAt(Chars("ab"), 3), "no number", _HsTplRegexNumber(Chars("ab"), 1), "no count", _HsTplRegexBrace(Chars("{a}"), 1),
		"an open count", _HsTplRegexBrace(Chars("{2"), 1), "no escape", _HsTplRegexEscape("q", false), "an open class", _HsTplRegexClass(Chars("a"), 1),
		"a bad escape in a class", _HsTplRegexClass(Chars("\q]"), 1), "a bad end of range", _HsTplRegexClass(Chars("a-\q]"), 1),
		"a range backwards", _HsTplRegexClass(Chars("b-a]"), 1), "a bad class", _HsTplRegexAtom(Chars("[a"), &Index), "a bad escape", _HsTplRegexAtom(Chars("\q"), &Index := 1),
		"nothing to repeat", _HsTplRegexAtom(Chars("*"), &Index := 1), "a repeated start", _HsTplRegexQuantify({ t: "bol" }, Chars("*"), &Index := 1, 5),
		"too many", _HsTplRegexQuantify({ t: "any" }, Chars("{6}"), &Index := 1, 5), "lazy", _HsTplRegexQuantify({ t: "any" }, Chars("*?"), &Index := 1, 5), "possessive", _HsTplRegexQuantify({ t: "any" }, Chars("*+"), &Index := 1, 5),
		"twice", _HsTplRegexQuantify({ t: "any" }, Chars("*{2}"), &Index := 1, 5))
		AssertExact("", Answer, Name)
	Number := _HsTplRegexNumber(Chars("a120b"), 2)
	AssertExact("120 5", Number.Value . " " . Number.Next, "a number and where it ends")
	Brace := _HsTplRegexBrace(Chars("a{2,31}b"), 2)
	AssertExact("2 31 8", Brace.Low . " " . Brace.High . " " . Brace.Next, "a count and where it ends")
}
Test("template patterns: a part that cannot be read answers nothing (template-regex)", _TRP_NothingAtAll)
