; tests/unit/core/text/toml/edges/test_one_line_texts.ahk

; ==============================================================================
; MODULE: Texts Written on One Line
; DESCRIPTION:
; The readers of hotstrings know one form of text. Whatever form a hand-written
; file uses, they receive the same texts in that one, each line at the number it
; has in the file; a line that never closes, and a file that needs nothing, come
; back as they were written.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk

; ¶ is a line feed and ← a carriage return; the three quotes are ‹ and ›.
_TOLT_Text(Written) => StrReplace(StrReplace(StrReplace(StrReplace(Written, "¶", "`n"), "←", "`r"), "‹", StrReplace("xxx", "x", Chr(34))), "›", "'''")
_TOLT_Rows(Rows) {
	Wanted := []
	for Row in Rows
		Wanted.Push(["s:" . _TOLT_Text(Row[2]), _TOLT_Text(Row[1])])
	AssertEqual("", _TLSB_Mismatches(TOML_OneLineTexts, Wanted), "every row answers as stated")
}

_TOLT_Untouched() {
	Same := []
	; A file in the one form keeps its bytes, its line ends included.
	for Text in ["", 'a = "b"←¶', 'a = ""←¶', 'a = "l' . "'été" . '"←¶', 'ALTERNATIVES = 1←¶', "[Équipe d'été]←¶x = 1←¶"]
		Same.Push([Text, Text])
	_TOLT_Rows(Same)
}
Test("hotstring texts: a file in the one form keeps its bytes (one-line-texts)", _TOLT_Untouched)

_TOLT_Forms() {
	_TOLT_Rows([["a = 'b'←¶c = 1←¶", 'a = "b"¶c = 1¶'], ["a = 'b'←c = 'd'", 'a = "b"¶c = "d"'], ["a = 'b'¶x", 'a = "b"¶x'],
		["'k' = 'c:\d \" . '"x"' . "'¶", '"k" = "c:\\d \\\"x\""¶'], ["a = ''¶", 'a = ""¶'], ["a = 'b' tail", 'a = "b" tail'],
		['a = ["x", ' . "'y', 'z']¶", 'a = ["x", "y", "z"]¶'], ["a = ‹b›tail", "a = ‹b›tail"],
		["a = ‹one¶two ‹¶b = 1¶", 'a = "one\ntwo "¶¶b = 1¶'], ["a = ›c:\d¶'e' ›¶b = 1¶", 'a = "c:\\d\n' . "'e' " . '"¶¶b = 1¶'],
		["a = ‹¶x‹¶", 'a = "x"¶¶'], ["a = ‹b‹¶", 'a = "b"¶']])
}
Test("hotstring texts: every form gives the same text on the same line (one-line-texts)", _TOLT_Forms)

_TOLT_Comments() {
	_TOLT_Rows([["a = 'b' # it's [x = 1¶c = 'd'¶", 'a = "b" # it' . "'s [x = 1¶c = " . '"d"¶'], ["# 'a' ‹¶b = 'c'¶", "# 'a' ‹¶b = " . '"c"¶'],
		["  [it's]¶b = 'c'¶", "  [it's]¶b = " . '"c"¶'], ["a = don't¶b = 'c'¶", "a = don't¶b = " . '"c"¶'], ["a = 'b' # end", 'a = "b" # end'],
		["a = don't, 'b' # x¶", "a = don't, " . '"b" # x¶']])
}
Test("hotstring texts: a comment, a header and a word keep their apostrophes (one-line-texts)", _TOLT_Comments)

_TOLT_Lists() {
	_TOLT_Rows([["x = { alternatives = ['a',¶ 'b'] }¶c = 1¶", 'x = { alternatives = ["a",  "b"] }¶¶c = 1¶'],
		['x = { alternatives = ["a", # it' . "'s ]¶" . '"b"] } # end¶c = 1¶', 'x = { alternatives = ["a",  "b"] } # end¶¶c = 1¶'],
		["alternatives = [['a',¶['b']],¶'c']¶d = 1¶", 'alternatives = [["a", ["b"]], "c"]¶¶¶d = 1¶'],
		["n = [1,¶2]¶a = 'b'¶", 'n = [1,¶2]¶a = "b"¶'], ["a = 'b' ]¶c = 'd'¶", 'a = "b" ]¶c = "d"¶'], ["a = 'b' ] [¶c = 1¶", "a = 'b' ] [¶c = 1¶"],
		["k[ = 'b'¶c = 1¶", 'k[ = "b"¶c = 1¶'],
		['a = ["x\n", ' . "'y']¶", 'a = ["x\n", "y"]¶'],
		; A list never closed ends at the next assignment or at the end of the file.
		["alternatives = ['a',¶b = 'c'¶", "alternatives = ['a',¶b = " . '"c"¶'], ["alternatives = ['a',¶b = ['c']]¶", "alternatives = ['a',¶b = " . '["c"]]¶'], ["b = 'c'¶alternatives = ['a',¶'d'", 'b = "c"¶' . "alternatives = ['a',¶" . '"d"']])
}
Test("hotstring texts: a list on several lines becomes one, blank lines after it (one-line-texts)", _TOLT_Lists)

_TOLT_Refused() {
	_TOLT_Rows([["a = 'b¶c = 'd'¶", "a = 'b¶c = " . '"d"¶'], ['a = "b ' . "'c'¶c = 'd'¶", 'a = "b ' . "'c'¶c = " . '"d"¶'], ["a = ‹b¶c = 'd'¶", "a = ‹b¶c = " . '"d"¶'],
		["‹k‹ = 'b'¶", "‹k‹ = 'b'¶"], ["›k› = 'b'¶", "›k› = 'b'¶"], ["a = ‹\u0000‹ 'b'¶", "a = ‹\u0000‹ 'b'¶"], ["a = ‹\u0000‹¶c = 'd'¶", "a = ‹\u0000‹¶c = " . '"d"¶'],
		; A text on two lines that TOML refuses takes no blank line after it.
		["a = ‹\u0000¶c‹¶d = 'e'¶", "a = ‹\u0000¶c‹¶d = " . '"e"¶']])
}
Test("hotstring texts: a line that never closes stays as written (one-line-texts)", _TOLT_Refused)

; The newest files are remembered: an older one, and a file that changed, read right.
_TOLT_Remembered() {
	for Round in [1, 2]
		loop 7
			AssertEqual('a = "' . A_Index . '"', TOML_OneLineTexts("a = '" . A_Index . "'"), "round " . Round)
}
Test("hotstring texts: many files in turn each keep their own text (one-line-texts)", _TOLT_Remembered)

; Most text functions stop at a NUL: what follows it in the file would be lost.
_TOLT_Nul() {
	None := Chr(0), Entry(Name) => '"' . Name . '" = { output = "x" }'
	Blanked(Text) {
		Numbers := []
		Clean := TOML_LinesWithoutNul(Text, &Numbers)
		return [Clean, Numbers*]
	}
	_TLSB_Rows(Blanked, [["[s:" . Entry("a") . "]", Entry("a")],
		["[s:[[s]]`n`n" . Entry("b") . "|i:2]", "[[s]]`n" . Entry("a" . None) . "`n" . Entry("b")],
		["[s:`r`n`r" . Entry("b") . "`n|i:1|i:2|i:4]", None . None . "`r`na" . None . "`r" . Entry("b") . "`n" . None],
		["[s:" . Entry("a") . "`n" . Entry("b") . "]", Entry("a") . " # c" . None . "d" . None . "`n" . Entry("b")],
		["[s:`n" . Entry("b") . "|i:1]", '"a#' . None . '" = { output = "x" }`n' . Entry("b")],
		; Another control character, refused by TOML too, in a line whose comment holds the NUL.
		["[s:`n" . Entry("b") . "|i:1]", Entry("a" . Chr(1)) . " # " . None . "`n" . Entry("b")],
		["[s:a" . Chr(1) . "]", "a" . Chr(1)]])
	AssertEqual("`n" . Entry("b"), TOML_OneLineTexts(Entry("a" . None) . "`n" . Entry("b")), "a reader of lines meets every line after it")
}
Test("hotstring texts: a line cut by a NUL is left blank and hides none after it (one-line-texts)", _TOLT_Nul)
