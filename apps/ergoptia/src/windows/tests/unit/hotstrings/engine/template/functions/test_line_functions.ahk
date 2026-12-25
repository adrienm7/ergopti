; tests/unit/hotstrings/engine/template/functions/test_line_functions.ahk

; ==============================================================================
; MODULE: Template Functions on Lines
; DESCRIPTION:
; Lines sorted by code point, joined, numbered, quoted and counted, then random
; texts with the answers of the shared Lua engine.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Sorting =======
; ==========================
; ==========================

_TFL_Sorting() {
	_TFS_All("sort_lines", { text: "asc" }, [["", ""], ["a", "a"], ["b`na", "a`nb"], ["B`na", "a`nB"], ["a`nA", "A`na"], ["A`na", "A`na"], ["b`nA`na", "A`na`nb"],
		["é`nf`ne`nE`nÉ", "E`ne`nÉ`né`nf"], ["b`n`na`n`n", "`n`na`nb`n"], ["b`na`n", "a`nb`n"], ["b`r`na`r", "a`nb`n"], ["a`nb`na`nb", "a`na`nb`nb"],
		["10`n9`n1", "1`n10`n9"], ["_`na", "_`na"], ["ab`na", "a`nab"], ["a`nàb`nac", "a`nàb`nac"], ["`n", "`n"], [" b`na", " b`na"], ["a`n b", " b`na"],
		["oe`nœ`nod", "od`noe`nœ"],
		["😀`n" . Chr(0xFF21) . "`n" . Chr(0xF900) . "`n" . Chr(0xE000) . "`n" . Chr(0xD7FF) . "`nz", "z`n" . Chr(0xD7FF) . "`n" . Chr(0xE000) . "`n" . Chr(0xF900) . "`n" . Chr(0xFF21) . "`n😀"],
		[Chr(0xE000) . "`n" . Chr(0xD7FF), Chr(0xD7FF) . "`n" . Chr(0xE000)], [Chr(0xE001) . "`n" . Chr(0xE000), Chr(0xE000) . "`n" . Chr(0xE001)],
		[Chr(0x10000) . "`n" . Chr(0xFF21), Chr(0xFF21) . "`n" . Chr(0x10000)], [Chr(0x10000) . "`n" . Chr(0xE000), Chr(0xE000) . "`n" . Chr(0x10000)],
		[Chr(0x103FF) . "`n" . Chr(0x103FE), Chr(0x103FE) . "`n" . Chr(0x103FF)],
		[Chr(0x10FFFF) . "`n" . Chr(0xFFFF) . "`n" . Chr(0xF8FF), Chr(0xF8FF) . "`n" . Chr(0xFFFF) . "`n" . Chr(0x10FFFF)],
		[Chr(0xF900) . "`n" . Chr(0xE000), Chr(0xE000) . "`n" . Chr(0xF900)]])
	_TFS_All("sort_lines", { text: "desc" }, [["a`nb`nc", "c`nb`na"], ["A`na", "a`nA"], ["a`na", "a`na"], ["b`na`nc`n", "c`nb`na`n"], ["a`n`nb", "b`na`n"],
		["a`nb`n`n", "b`na`n`n"], [Chr(0xFF21) . "`n😀`n" . Chr(0x4F60), "😀`n" . Chr(0xFF21) . "`n" . Chr(0x4F60)]])
}
Test("template functions: lines in order (template-line-functions)", _TFL_Sorting)





; ==================================
; ==================================
; ======= 2/ Other functions =======
; ==================================
; ==================================

_TFL_Kept() {
	_TFS_All("join_lines", { text: ", " }, [["", ""], ["a", "a"], ["a`n", "a"], ["a`nb", "a, b"], ["a`n`nb`n", "a, b"], ["`n", ""], ["`n`n", ""],
		["a`r`nb`rb", "a, b, b"], [" `n`ta ", "`ta "]])
	_TFS_All("unique_lines", 0, [["", ""], ["a", "a"], ["a`n", "a`n"], ["a`nb", "a`nb"], ["a`n`nb`n", "a`n`nb`n"], ["`n", "`n"], ["`n`n", "`n"], ["a`r`nb`rb", "a`nb"],
		[" `n`ta ", " `n`ta "], ["a`nA`na", "a`nA"], ["b`na`nb`n", "b`na`n"], ["a`n`n`n", "a`n`n"], ["é`ne`né", "é`ne"]])
	_TFS_All("number_lines", { n: 1 }, [["", ""], ["a", "1. a"], ["a`n", "1. a`n"], ["a`nb", "1. a`n2. b"], ["a`n`nb`n", "1. a`n`n2. b`n"], ["`n", "`n"],
		["`n`n", "`n`n"], ["a`r`nb`rb", "1. a`n2. b`n3. b"], [" `n`ta ", " `n1. `ta "]])
	_TFS_All("number_lines", { n: 9 }, [["", ""], ["a", "9. a"], ["a`n", "9. a`n"], ["a`nb", "9. a`n10. b"], ["a`n`nb`n", "9. a`n`n10. b`n"], ["`n", "`n"],
		["`n`n", "`n`n"], ["a`r`nb`rb", "9. a`n10. b`n11. b"], [" `n`ta ", " `n9. `ta "]])
	_TFS_All("bullet_lines", { text: "•" }, [["", ""], ["a", "• a"], ["a`n", "• a`n"], ["a`nb", "• a`n• b"], ["a`n`nb`n", "• a`n`n• b`n"], ["`n", "`n"],
		["`n`n", "`n`n"], ["a`r`nb`rb", "• a`n• b`n• b"], [" `n`ta ", " `n• `ta "]])
	_TFS_All("quote_lines", 0, [["", ">"], ["a", "> a"], ["a`n", "> a`n"], ["a`nb", "> a`n> b"], ["a`n`nb`n", "> a`n>`n> b`n"], ["`n", ">`n"], ["`n`n", ">`n>`n"],
		["a`r`nb`rb", "> a`n> b`n> b"], [" `n`ta ", ">`n> `ta "]])
	_TFS_All("count_lines", 0, [["", "0"], ["a", "1"], ["a`n", "1"], ["a`nb", "2"], ["a`n`nb`n", "3"], ["`n", "1"], ["`n`n", "2"], ["a`r`nb`rb", "3"], [" `n`ta ", "2"]])
	_TFS_All("join_lines", { text: "" }, [["a`nb", "ab"]])
	_TFS_All("number_lines", { n: 0 }, [["a`nb`nc", "0. a`n1. b`n2. c"]])
	_TFS_All("number_lines", { n: -1 }, [["a`n`nb", "-1. a`n`n0. b"]])
	_TFS_All("bullet_lines", { text: "" }, [["a", " a"]])
	_TFS_All("count_words", 0, [["", "0"], ["a", "1"], ["a b", "2"], [" a`tb`nc`rd`fe`vf ", "6"], ["a" . Chr(0xA0) . "b", "1"], ["a-b, c", "2"], [" ", "0"],
		["fxrtn", "1"]])
}
Test("template functions: lines joined, numbered, quoted and counted (template-line-functions)", _TFL_Kept)





; ===============================
; ===============================
; ======= 3/ Random texts =======
; ===============================
; ===============================

_TFL_Random() {
	_TFS_SameAsLua("lines", 208)
}
Test("template functions: lines of random texts, as on macOS and Linux (template-line-functions)", _TFL_Random)
