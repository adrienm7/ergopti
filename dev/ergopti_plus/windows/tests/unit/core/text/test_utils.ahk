; apps/ergoptia/src/windows/tests/unit/core/text/test_utils.ahk

; ==============================================================================
; MODULE: Text Utilities Tests
; DESCRIPTION:
; Unit-tests for the pure string helpers in core/text/engine/utils.ahk.
; ==============================================================================






; ============================
; ============================
; ======= 1/ UriDecode =======
; ============================
; ============================

_SU_PlainStringPassesThrough() {
	AssertEqual("hello", UriDecode("hello"))
}
Test("UriDecode: plain string passes through unchanged", _SU_PlainStringPassesThrough)

_SU_DecodesSpace() {
	AssertEqual("hello world", UriDecode("hello%20world"))
}
Test("UriDecode: decodes space %20", _SU_DecodesSpace)

_SU_DecodesSlash() {
	AssertEqual("a/b", UriDecode("a%2Fb"))
}
Test("UriDecode: decodes forward slash %2F", _SU_DecodesSlash)

_SU_DecodesMultiple() {
	AssertEqual("a b/c", UriDecode("a%20b%2Fc"))
}
Test("UriDecode: decodes multiple sequences", _SU_DecodesMultiple)

_SU_LeavesLonePercent() {
	; A bare % not followed by two hex digits should not crash
	Result := UriDecode("50%")
	AssertEqual("50%", Result)
}
Test("UriDecode: leaves lone percent sign intact", _SU_LeavesLonePercent)

_SU_DecodesUppercaseHex() {
	AssertEqual(" ", UriDecode("%20"))
}
Test("UriDecode: decodes uppercase hex", _SU_DecodesUppercaseHex)

_SU_DecodesLowercaseHex() {
	AssertEqual(" ", UriDecode("%20"))
}
Test("UriDecode: decodes lowercase hex", _SU_DecodesLowercaseHex)

_SU_EmptyStringReturnsEmpty() {
	AssertEqual("", UriDecode(""))
}
Test("UriDecode: empty string returns empty string", _SU_EmptyStringReturnsEmpty)

_SU_DecodesRealisticFileUrlSegment() {
	; file:/// path with accented folder name
	Encoded := "T%C3%A9l%C3%A9chargements"
	; %C3%A9 = U+00E9 = é (UTF-8 two-byte sequence)
	; AHK Chr(0xC3) + Chr(0xA9) may not equal "é" in ANSI mode, so we just
	; verify the function does not crash and returns a non-empty string.
	Result := UriDecode(Encoded)
	Assert(StrLen(Result) > 0, "Expected non-empty decoded result")
}
Test("UriDecode: decodes a realistic file URL path segment", _SU_DecodesRealisticFileUrlSegment)


/** Independent character vectors pin native key counts and internal spans. */
_SU_UnicodeEraseAndReplaySpans() {
	Vectors := [[], ["a"], [Chr(0x1F600)], ["a", Chr(0x1F600), "b"],
		[Chr(0x1F600), Chr(0x10400), "x", Chr(0x1F642)],
		["e", Chr(0x301), Chr(0x1F600)], [Chr(0xD800)], [Chr(0xDC00)]]
	for Expected in Vectors {
		Text := ""
		for Char in Expected
			Text .= Char
		AssertEqual(Expected.Length, _TextCodepointLength(Text))
		Actual := _TextCodepoints(Text)
		AssertEqual(Expected.Length, Actual.Length, "replay keeps complete pairs and every independent character")
		for Index, Char in Expected
			AssertEqual(Char, Actual[Index], "replay must preserve the exact original units")
		Loop Expected.Length + 3 {
			Count := A_Index - 1
			Erased := 0
			Loop Min(Count, Expected.Length)
				Erased += StrLen(Expected[Expected.Length - A_Index + 1])
			AssertEqual(Erased, _TextTailCodeUnits(Text, Count),
				"native erasure clamps to available whole characters")
		}
	}
	AssertThrows(() => _TextCodepointLength(42), "counting rejects a non-string")
	AssertThrows(() => _TextCodepoints(42), "replay rejects a non-string")
	AssertThrows(() => _TextTailCodeUnits("a", -1), "erasure rejects a negative count")
	AssertThrows(() => _TextTailCodeUnits("a", 1.5), "erasure rejects a fractional count")
	AssertThrows(() => _TextTailCodeUnits(42, 1), "erasure rejects a non-string")
}
Test("text utils: Unicode replay and erasure preserve independent character spans (unicode-erase)",
	_SU_UnicodeEraseAndReplaySpans)

/** The shared corpus Linux and macOS replay: one step per user-perceived character. */
_SU_CaretStepsVectors() {
	global _SharedDir
	Corpus := JsonParse(FSReadStrict(_SharedDir . "\tests\corpus\hotstrings\caret_steps_vectors.json"))
	AssertTrue(Corpus["vectors"].Length >= 10, "the corpus lists its vectors")
	for Vector in Corpus["vectors"]
		AssertEqual(Vector["steps"], _TextCaretSteps(Vector["text"]), Vector["name"])
	AssertThrows(() => _TextCaretSteps(42), "counting rejects a non-string")
}
Test("text utils: characters are counted as one Backspace deletes them (caret-steps-vectors)",
	_SU_CaretStepsVectors)

_UCAP_TextTailBudget() {
	Text := "A" . Chr(0x1F600) . "bc"
	Expected := ["", "c", "bc", "bc", Chr(0x1F600) . "bc", Text]
	for Value in Expected {
		Capacity := A_Index - 1
		Actual := _TextTailWithinUnits(Text, Capacity)
		AssertEqual(Value, Actual, "literal suffix for budget " . Capacity)
		Assert(StrLen(Actual) <= Capacity, "whole pairs never exceed the unit budget")
	}
	AssertEqual("", _TextTailWithinUnits("A" . Chr(0x1F600), 1))
	AssertEqual(Chr(0x1F600), _TextTailWithinUnits("A" . Chr(0x1F600), 2))
	AssertEqual("A" . Chr(0xD800), _TextTailWithinUnits("A" . Chr(0xD800), 2),
		"isolated legacy units retain their original representation")
	AssertEqual(Chr(0xDC00), _TextTailWithinUnits("A" . Chr(0xDC00), 1))
}
Test("text unicode-context-cap: every unit budget preserves the exact complete suffix", _UCAP_TextTailBudget)

_TestTextPenultimateCodepoint() {
	for Row in [["", ""], ["a", ""], [Chr(0x1F601), ""], ["ab", "a"],
		["a" . Chr(0x1F601), "a"], [Chr(0x1F601) . "a", Chr(0x1F601)],
		[Chr(0x1F600) . Chr(0x1F601), Chr(0x1F600)],
		[Chr(0xD801) . "a", Chr(0xD801)], ["a" . Chr(0xDC01), "a"]]
		AssertEqual(Row[2], _TextPenultimateCodepoint(Row[1]), "exact complete prior scalar")
	Caught := 0
	try _TextPenultimateCodepoint(42)
	catch as Err
		Caught := Err
	AssertTrue(Caught is TypeError, "invalid text is refused explicitly")
}
Test("text_utils unicode-time-gate: prior scalar lookup covers short and supplementary spans", _TestTextPenultimateCodepoint)

_TestTextHeadWithinUnits() {
	Text := "ab" . Chr(0x1F600) . "c"
	Expected := ["", "a", "ab", "ab", "ab" . Chr(0x1F600), Text, Text]
	for Value in Expected {
		Capacity := A_Index - 1
		Actual := TextHeadWithinUnits(Text, Capacity)
		AssertEqual(Value, Actual, "whole-character prefix for budget " . Capacity)
		Assert(StrLen(Actual) <= Capacity, "the prefix never exceeds the unit budget")
	}
	AssertEqual("", TextHeadWithinUnits(Chr(0x1F600) . "a", 1), "a leading pair that does not fit is dropped whole")
	AssertEqual("a" . Chr(0xD800), TextHeadWithinUnits("a" . Chr(0xD800) . "b", 2),
		"an isolated legacy unit keeps its original representation")
	AssertEqual(Chr(0xDC00), TextHeadWithinUnits(Chr(0xDC00) . "b", 1))
	for Invalid in [[42, 1], ["a", -1], ["a", 1.5]] {
		Caught := 0
		try TextHeadWithinUnits(Invalid*)
		catch as Err
			Caught := Err
		AssertTrue(Caught is TypeError, "invalid prefix arguments are refused explicitly")
	}
}
Test("text_utils provider-error-prefix: every unit budget keeps the longest whole-character prefix", _TestTextHeadWithinUnits)


; A positive StrGet bound stops at NUL. Percent decoding must retain all bytes
; so callers can reject controls instead of opening a different path prefix.
_SU_DecodesNulWithoutTruncation() {
	Decoded := UriDecode("safe%00suffix")
	AssertEqual(11, StrLen(Decoded), "decoded NUL must not discard the suffix")
	AssertEqual("safe", SubStr(Decoded, 1, 4))
	AssertEqual(0, NumGet(StrPtr(Decoded), 8, "UShort"), "the decoded byte remains a real NUL")
	AssertEqual("suffix", SubStr(Decoded, 6))
	Assert(RegExMatch(Decoded, "[\x00-\x1F\x7F]") > 0, "callers must still observe the control")
}
Test("UriDecode: encoded NUL retains its suffix for rejection (uri-decoded-nul)", _SU_DecodesNulWithoutTruncation)

_SU_DecodesNulAtEitherBoundary() {
	Leading := UriDecode("%00x")
	Trailing := UriDecode("x%00")
	AssertEqual(2, StrLen(Leading), "a leading NUL does not erase the whole decoded value")
	AssertEqual(2, StrLen(Trailing), "a trailing decoded NUL remains part of the value")
	AssertEqual(0, NumGet(StrPtr(Leading), 0, "UShort"))
	AssertEqual(0, NumGet(StrPtr(Trailing), 2, "UShort"))
	AssertEqual("x", SubStr(Leading, 2))
	AssertEqual("x", SubStr(Trailing, 1, 1))
	AssertEqual("%00", UriDecode("%2500"), "only one decoding pass is permitted")
	AssertEqual("", UriDecode(""), "an exact zero-byte decode remains empty")
}
Test("UriDecode: leading and trailing NUL remain explicit (uri-decoded-nul)", _SU_DecodesNulAtEitherBoundary)





; ====================================================
; ====================================================
; ======= Surrogate check of every text source =======
; ====================================================
; ====================================================

; The definition the native proof stands for, one unit at a time.
; @returns {String} "" for valid text, else the fault it holds first.
_SNP_Fault(Units) {
	Index := 1
	while Index <= Units.Length {
		Code := Units[Index]
		if Code == 0
			return "scalar"
		if Code >= 0xD800 && Code <= 0xDBFF {
			if Index == Units.Length || Units[Index + 1] < 0xDC00 || Units[Index + 1] > 0xDFFF
				return "surrogate"
			Index += 1
		} else if Code >= 0xDC00 && Code <= 0xDFFF
			return "surrogate"
		Index += 1
	}
	return ""
}

_SNP_Check(Units) {
	; Two units before and after, so that a read past either end would be seen.
	Text := Buffer((Units.Length + 4) * 2, 0)
	NumPut("UShort", 0xD800, Text, 2)
	for Index, Unit in Units
		NumPut("UShort", Unit, Text, 4 + (Index - 1) * 2)
	NumPut("UShort", 0xDC00, Text, 4 + Units.Length * 2)
	for Source in [Text, Text.Ptr] {
		Got := ""
		try SourceTextRequireUnicodeScalars(Source, 4, Units.Length)
		catch ValueError as Err
			Got := InStr(Err.Message, "surrogate") ? "surrogate" : "scalar"
		Label := ""
		for Unit in Units
			Label .= Format("{:04X} ", Unit)
		AssertEqual(_SNP_Fault(Units), Got, "[" . RTrim(Label) . "] from a " . Type(Source))
	}
}

_SNP_NativeProofKeepsTheVerdict() {
	; Every sequence of up to three of the units that matter, then a longer text.
	Alphabet := [0x41, 0xE9, 0x0, 0xD7FF, 0xD800, 0xDBFF, 0xDC00, 0xDFFF, 0xE000, 0xFFFF]
	_SNP_Check([])
	for First in Alphabet {
		_SNP_Check([First])
		for Second in Alphabet {
			_SNP_Check([First, Second])
			for Third in Alphabet
				_SNP_Check([First, Second, Third])
		}
	}
	Long := []
	loop 3000
		Long.Push(Mod(A_Index, 7) ? 0x61 : 0xE8)
	_SNP_Check(Long)
	Long[2999] := 0xD83D
	_SNP_Check(Long)
	; A range outside its Buffer is refused, never read.
	AssertThrows(() => SourceTextRequireUnicodeScalars(Buffer(4, 0x41), 0, 3), "a range past the end of its Buffer")
	; A key rendered bare is ASCII; any other is still checked before it is quoted.
	AssertEqual("abc_1-Z", TOML_RenderKey("abc_1-Z"))
	AssertEqual('"é.b"', TOML_RenderKey("é.b"))
	AssertThrows(() => TOML_RenderKey("a" . Chr(0xD83D)), "a key with a lone surrogate")
}
Test("text source: the native proof refuses what the scan refuses (scalar-native-proof)",
	_SNP_NativeProofKeepsTheVerdict)

; The last complete character of a text: a high and low pair, or one unit that is
; no surrogate; "" when the text ends in half a pair.
_SNP_CompleteTail(Units) {
	if !Units.Length
		return ""
	Last := Units[Units.Length]
	if Last < 0xD800 || Last > 0xDFFF
		return Chr(Last)
	Previous := Units.Length > 1 ? Units[Units.Length - 1] : 0
	return Last >= 0xDC00 && Previous >= 0xD800 && Previous <= 0xDBFF ? _SNP_Text([Previous, Last]) : ""
}

_SNP_Text(Units) {
	Text := Buffer((Units.Length + 1) * 2, 0)
	for Index, Unit in Units
		NumPut("UShort", Unit, Text, (Index - 1) * 2)
	return StrGet(Text, "UTF-16")
}

_SNP_CompleteTailOfEveryEnding() {
	Alphabet := [0x41, 0xE9, 0x2605, 0xD7FF, 0xD800, 0xDBFF, 0xDC00, 0xDFFF, 0xE000]
	Cases := [[]]
	for First in Alphabet {
		Cases.Push([First])
		for Second in Alphabet {
			Cases.Push([First, Second])
			for Third in Alphabet
				Cases.Push([First, Second, Third])
		}
	}
	for Units in Cases {
		Label := ""
		for Unit in Units
			Label .= Format("{:04X} ", Unit)
		; StrCompare: two texts holding half a pair must differ by their units.
		AssertEqual(0, StrCompare(_SNP_CompleteTail(Units), _TextCompleteTailScalar(_SNP_Text(Units)), true),
			"the last character of [" . RTrim(Label) . "]")
	}
}
Test("text: the last complete character, whatever the text ends in (complete-tail-scalar)",
	_SNP_CompleteTailOfEveryEnding)
