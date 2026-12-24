; tests/unit/core/text/test_character_boundaries.ahk

; ==============================================================================
; MODULE: Character Boundary Tests
; DESCRIPTION:
; Pins both sides of every Unicode range core/text/engine/utils.ahk uses to
; count, split and look up characters: surrogate pairs, the marks that extend a
; character, flags and joiners, and the hotstring time-gate reference.
; ==============================================================================

#Requires AutoHotkey v2.0

; The type and message of what Callback throws, "accepted" when it returns.
_ChBo_Refusal(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}





; =====================================
; =====================================
; ======= 1/ Counted characters =======
; =====================================
; =====================================

_ChBo_SurrogatePairs() {
	; Units, then how many characters they make: only a high then a low is one.
	for Row in [[0xD800, 0xDC00, 1], [0xDBFF, 0xDFFF, 1], [0xD800, 0xDFFF, 1], [0xDBFF, 0xDC00, 1],
		[0xD7FF, 0xDC00, 2], [0xDC00, 0xDC00, 2], [0xD800, 0xDBFF, 2], [0xD800, 0xE000, 2], [0xE000, 0xDC00, 2]] {
		Text := Chr(Row[1]) . Chr(Row[2])
		Label := Format("{:04X} {:04X}", Row[1], Row[2])
		AssertEqual(Row[3], _TextCodepointLength(Text), Label)
		AssertEqual(Row[3], _TextCodepoints(Text).Length, Label . " split")
		AssertEqual(3 - Row[3], _TextTailCodeUnits(Text, 1), Label . " units of the last character")
	}
	AssertEqual(0, _TextCodepointLength(""))
	AssertEqual(0, _TextTailCodeUnits("abc", 0), "no Backspace erases nothing")
}
Test("text characters: only a high then a low surrogate make one character", _ChBo_SurrogatePairs)

_ChBo_ExtendingMarks() {
	; Each block: the code before it, its first, its last, the code after it.
	for Block in [[0x02FF, 0x0300, 0x036F, 0x0370], [0x1AAF, 0x1AB0, 0x1AFF, 0x1B00],
		[0x1DBF, 0x1DC0, 0x1DFF, 0x1E00], [0x20CF, 0x20D0, 0x20FF, 0x2100], [0xFDFF, 0xFE00, 0xFE0F, 0xFE10],
		[0xFE1F, 0xFE20, 0xFE2F, 0xFE30], [0x1F3FA, 0x1F3FB, 0x1F3FF, 0x1F400],
		[0xE001F, 0xE0020, 0xE007F, 0xE0080], [0xE00FF, 0xE0100, 0xE01EF, 0xE01F0], [0x200C, 0x200D, 0x200D, 0x200E]] {
		for Index, Steps in [2, 1, 1, 2]
			AssertEqual(Steps, _TextCaretSteps("a" . Chr(Block[Index])), Format("a then U+{:04X}", Block[Index]))
	}
	AssertEqual(1, _TextCaretSteps(Chr(0x0301)), "a mark with nothing before it is a character")
	AssertEqual(2, _TextCaretSteps("a" . Chr(0x0301) . Chr(0x0302) . "b"))
	AssertEqual(0, _TextCaretSteps(""))
}
Test("text characters: a mark extends the character before it, its block's neighbours do not", _ChBo_ExtendingMarks)

_ChBo_FlagsAndJoiners() {
	First := Chr(0x1F1E6), Last := Chr(0x1F1FF), Joiner := Chr(0x200D)
	for Row in [[First . Last, 1], [First, 1], [First . First . First, 2], [First . Last . First . Last, 2],
		[First . First . First . First . First, 3], [First . "a" . First . First, 3],
		[Chr(0x1F1E5) . Chr(0x1F1E5), 2], [Chr(0x1F200) . Chr(0x1F200), 2], [First . Chr(0x1F200), 2],
		["a" . Joiner . "b", 1], ["a" . Joiner . "bc", 2], ["a" . Joiner . First . Last, 1],
		["`r`n", 1], ["`n`r", 2], ["`r`r", 2], ["`n`n", 2], ["a`n", 2], ["`r`n`r`n", 2]]
		AssertEqual(Row[2], _TextCaretSteps(Row[1]), "case " . A_Index)
}
Test("text characters: flags pair up, a joiner joins one character and CR LF is one step", _ChBo_FlagsAndJoiners)





; =======================================
; =======================================
; ======= 2/ Reference characters =======
; =======================================
; =======================================

_ChBo_Reference() {
	Emoji := Chr(0x1F600)
	for Row in [["", ""], ["a", "a"], ["ab", "b"], ["a" . Emoji, Emoji], [Emoji . "b", "b"]]
		AssertEqual(Row[2], _TextLastCodepoint(Row[1]), "the last character of case " . A_Index)
	AssertEqual("c", HSE_TimeGateReferenceChar("abc", false), "an end character completes the trigger")
	AssertEqual("b", HSE_TimeGateReferenceChar("ab★", true), "the magic key is the expander itself")
	AssertEqual("", HSE_TimeGateReferenceChar("★", true), "a trigger of the magic key alone has no reference")
}
Test("text characters: the time gate measures from the character before the expander", _ChBo_Reference)

_ChBo_Refusals() {
	for Row in [
		[() => _TextCodepointLength(4), "TypeError: _TextCodepointLength expects a string, got Integer."],
		[() => _TextCaretSteps([]), "TypeError: _TextCaretSteps expects a string, got Array."],
		[() => _TextCodepoints(1.5), "TypeError: _TextCodepoints expects a string, got Float."],
		[() => _TextTailCodeUnits(4, 1), "TypeError: _TextTailCodeUnits expects a string and a nonnegative integer."],
		[() => _TextTailCodeUnits("a", "1"), "TypeError: _TextTailCodeUnits expects a string and a nonnegative integer."],
		[() => _TextTailCodeUnits("a", -1), "TypeError: _TextTailCodeUnits expects a string and a nonnegative integer."],
		[() => _TextCompleteTailScalar(4), "TypeError: _TextCompleteTailScalar expects a string."],
		[() => TextHeadWithinUnits("a", -1), "TypeError: TextHeadWithinUnits expects a string and a nonnegative integer."],
		[() => _TextTailWithinUnits(4, 1), "TypeError: _TextTailWithinUnits expects a string and a nonnegative integer."],
		[() => _TextTailWithinUnits("a", 1.5), "TypeError: _TextTailWithinUnits expects a string and a nonnegative integer."],
		[() => _TextTailWithinUnits("a", -1), "TypeError: _TextTailWithinUnits expects a string and a nonnegative integer."],
		[() => _TextLastCodepoint(4), "TypeError: _TextLastCodepoint expects a string."],
		[() => _TextPenultimateCodepoint(4), "TypeError: _TextPenultimateCodepoint expects a string."]]
		AssertEqual(Row[2], _ChBo_Refusal(Row[1]))
}
Test("text characters: a value that is no text is refused by name", _ChBo_Refusals)
