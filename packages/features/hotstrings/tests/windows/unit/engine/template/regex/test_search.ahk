; tests/unit/hotstrings/engine/template/regex/test_search.ahk

; ==============================================================================
; MODULE: Template Patterns: What They Find
; DESCRIPTION:
; What a pattern of {clipboard|regex:…} takes from a text: the longest repetition
; first, the leftmost match, the first choice that works, the first group; and the
; exact work after which it is given up, which is the same on every system.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ The match and its cost =======
; =========================================
; =========================================

; Rows of « pattern, text, answer, steps, depth »: found with exactly that budget,
; given up with one step or one level less.
_TRS_AssertAll(Rows) {
	for Row in Rows {
		Program := HsTplRegexCompile(Row[1], 5), Source := Row[2], Steps := Row[4], Depth := Row[5]
		What := "« " . Row[1] . " » in « " . Source . " »"
		Complex := true
		AssertExact(Row[3], HsTplRegexFind(Program, Source, Steps, Depth, &Complex), What)
		AssertFalse(Complex, What . " needs no more than " . Steps . " steps and a depth of " . Depth)
		AssertExact("", HsTplRegexFind(Program, Source, Steps - 1, Depth, &Complex), What . " is given up one step before")
		AssertTrue(Complex, What . " needs " . Steps . " steps")
		Complex := false
		AssertExact("", HsTplRegexFind(Program, Source, Steps, Depth - 1, &Complex), What . " is given up one level before")
		AssertTrue(Complex, What . " needs a depth of " . Depth)
	}
}

_TRS_Letters() {
	_TRS_AssertAll([["b", "aab", "b", 6, 2], ["b", "aaa", "", 8, 2], ["", "", "", 1, 1], ["x*", "aa", "", 2, 2], ["a|", "b", "", 4, 3],
		["|a", "a", "", 2, 2], ["ab|ac", "xac", "ac", 12, 4], ["a|b|c", "c", "c", 7, 3], ["a|b|c", "d", "", 14, 3], ["a*a", "aaa", "aaa", 8, 3],
		["a+a", "aa", "aa", 7, 3], ["a{2,}b", "ab aaab", "aaab", 13, 3], ["a{2,3}a", "aa", "", 11, 3], ["a{2,3}a", "aaaaa", "aaaa", 6, 3],
		["a?ab", "aab", "aab", 5, 4], ["a{0}b", "ab", "b", 7, 3], ["a{3}", "aaaa", "aaa", 5, 2], ["a{2}{", "aa{", "aa{", 5, 3],
		["^a", "ba", "", 7, 3], ["^a", "ab", "a", 3, 3], ["a$", "ab a", "a", 10, 3], ["a$b", "ab", "", 7, 3], ["^$", "", "", 3, 3],
		["^", "x", "", 2, 2], ["b*$", "abb", "bb", 9, 3]])
	AssertExact("b", HsTplRegexFind(HsTplRegexCompile("b", 5), "ab", 100, 100), "whether it was given up may be left unasked")
}
Test("template patterns: letters, choices and repetitions, with their exact cost (template-regex-search)", _TRS_Letters)

_TRS_Groups() {
	_TRS_AssertAll([["(a)b", "xab", "a", 9, 5], ["((a)b)", "ab", "ab", 7, 7], ["(a)(b)", "ab", "a", 7, 7], ["(a)b|ac", "ac", "", 9, 6],
		["(a)|b", "b", "", 7, 5], ["(a|ab)(c|bcd)d*", "abcd", "a", 14, 12], ["((a|ab)(c|bcd))d*", "abcd", "abcd", 16, 14],
		["(ab)+", "ababx", "ab", 13, 13], ["((ab)+)c", "ababc", "abab", 16, 15], ["((ab){2,3})", "ababababab", "ababab", 16, 16],
		["((ab){2,3})c", "abc", "", 32, 11], ["((ab){2,3})(ab)", "ababab", "abab", 23, 19], ["(\d|x){1,2}", "123", "2", 10, 10],
		["((\d|x){1,2})", "123", "12", 12, 12], ["(\w)*c", "abc", "b", 16, 14], ["((\w)*)c", "abc", "ab", 18, 16], ["((a){0}b)", "ab", "b", 10, 5],
		["((a?){2,}b)", "b", "b", 15, 13], ["((a*)*b)", "aab", "aab", 14, 10], ["((a|b)*)", "abab", "abab", 30, 24], ["((a|b)*)", "xy", "", 10, 8],
		["((a*){2}b)", "ab", "ab", 12, 11], ["((ab)?)c", "abc", "ab", 9, 9], ["((ab)?)c", "ac", "", 17, 8], ["((a|)+b)", "aab", "aab", 18, 16],
		["()", "a", "", 3, 3], ["(((a)))", "a", "a", 8, 8], ["((a|b|cd)*)e", "abcde", "abcd", 32, 21], ["((ab)*)a", "abab", "ab", 17, 15],
		["((a+)+)c", "aaab", "", 101, 16]])
}
Test("template patterns: groups give their last text, with their exact cost (template-regex-search)", _TRS_Groups)
