; tests/unit/core/ui/windows/test_native_text_scans.ahk

; ==============================================================================
; MODULE: Native Text and Number Scan Tests
; DESCRIPTION:
; The Windows CRT scans under the JSON and terminal readers: how many UTF-16
; code units a run holds, where a bounded text ends, whether its surrogates are
; paired, its UTF-8 size, and which values are finite native numbers.
; ==============================================================================

#Requires AutoHotkey v2.0

; A NUL-terminated buffer holding exactly these code units.
_NTSC_Units(Units*) {
	Text := Buffer((Units.Length + 1) * 2, 0)
	for Index, Unit in Units
		NumPut("UShort", Unit, Text, (Index - 1) * 2)
	return Text
}

_NTSC_SpanStopsAtTheSet() {
	Set := _NTSC_Units(0x2C, 0x22)
	AssertEqual(2, NativeTextSpanExcluding(_NTSC_Units(0x61, 0x62, 0x2C, 0x63).Ptr, Set), "the run ends before the comma")
	AssertEqual(1, NativeTextSpanExcluding(_NTSC_Units(0x61, 0x22, 0x2C).Ptr, Set), "any member of the set ends the run")
	AssertEqual(0, NativeTextSpanExcluding(_NTSC_Units(0x2C, 0x61).Ptr, Set), "a leading member leaves an empty run")
	AssertEqual(3, NativeTextSpanExcluding(_NTSC_Units(0x61, 0x62, 0x63).Ptr, Set), "without a member the run is the text")
	AssertEqual(1, NativeTextSpanExcluding(_NTSC_Units(0x61, 0, 0x62, 0x2C).Ptr, Set), "the scan stops at the first NUL")
	AssertEqual(2, NativeTextSpanExcluding(_NTSC_Units(0x61, 0xD83D, 0x2C).Ptr, Set),
		"a lone surrogate never swallows the delimiter after it")
}
Test("native text: a run ends at the first unit of the set (native-text-scans)", _NTSC_SpanStopsAtTheSet)

_NTSC_SpanOfTheSet() {
	Digits := _NTSC_Units(0x31, 0x32, 0x33)
	AssertEqual(3, NativeTextSpanIncluding(_NTSC_Units(0x31, 0x33, 0x32, 0x61, 0x31).Ptr, Digits),
		"the run holds the leading digits alone")
	AssertEqual(0, NativeTextSpanIncluding(_NTSC_Units(0x61, 0x31).Ptr, Digits), "a foreign first unit leaves an empty run")
	AssertEqual(1, NativeTextSpanIncluding(_NTSC_Units(0x31, 0, 0x31).Ptr, Digits), "the scan stops at the first NUL")
}
Test("native text: a run of the set ends at the first foreign unit (native-text-scans)", _NTSC_SpanOfTheSet)

_NTSC_BoundedLength() {
	Text := _NTSC_Units(0x61, 0x62, 0x63)
	AssertEqual(3, NativeTextBoundedLength(Text.Ptr, 4), "the NUL inside the bound ends the text")
	AssertEqual(3, NativeTextBoundedLength(Text.Ptr, 3), "a text as long as its bound is read whole")
	AssertEqual(2, NativeTextBoundedLength(Text.Ptr, 2), "nothing is read past the bound")
	AssertEqual(0, NativeTextBoundedLength(Text.Ptr, 0))
}
Test("native text: a bounded text ends at its NUL or its bound (native-text-scans)", _NTSC_BoundedLength)

_NTSC_WellFormed() {
	AssertTrue(NativeTextIsWellFormedUtf16(_NTSC_Units(0x61, 0xE9, 0xD83D, 0xDE00).Ptr, 4), "a surrogate pair is text")
	AssertTrue(NativeTextIsWellFormedUtf16(_NTSC_Units(0x61, 0, 0x62).Ptr, 3), "an embedded NUL is text")
	AssertTrue(NativeTextIsWellFormedUtf16(_NTSC_Units(0x61).Ptr, 1))
	AssertFalse(NativeTextIsWellFormedUtf16(_NTSC_Units(0xD83D).Ptr, 1), "a lone high surrogate is refused")
	AssertFalse(NativeTextIsWellFormedUtf16(_NTSC_Units(0x61, 0xDE00, 0x62).Ptr, 3), "a lone low surrogate is refused")
	AssertFalse(NativeTextIsWellFormedUtf16(_NTSC_Units(0xDE00, 0xD83D).Ptr, 2), "a pair in the wrong order is refused")
	AssertFalse(NativeTextIsWellFormedUtf16(_NTSC_Units(0x61, 0, 0xD83D).Ptr, 3), "the text after a NUL is checked too")
	Lone := _NTSC_Units(0xD83D)
	AssertTrue(NativeTextIsWellFormedUtf16(Lone.Ptr, 0), "an empty text is well formed")
	AssertTrue(NativeTextIsWellFormedUtf16(Lone.Ptr, -1), "a negative length reads nothing")
}
Test("native text: only paired surrogates are well formed (native-text-scans)", _NTSC_WellFormed)

_NTSC_Utf8Length() {
	AssertEqual(10, NativeTextUtf8Length(_NTSC_Units(0x61, 0xE9, 0x20AC, 0xD83D, 0xDE00).Ptr, 5),
		"one, two, three and four bytes")
	AssertEqual(3, NativeTextUtf8Length(_NTSC_Units(0x61, 0, 0x62).Ptr, 3), "an embedded NUL counts as one byte")
	AssertEqual(1, NativeTextUtf8Length(_NTSC_Units(0x61, 0x62).Ptr, 1), "only the given length is measured")
	AssertEqual(3, NativeTextUtf8Length(_NTSC_Units(0xD83D).Ptr, 1), "a lone surrogate counts as U+FFFD")
	AssertEqual(0, NativeTextUtf8Length(_NTSC_Units(0x61, 0x62).Ptr, 0))
	AssertEqual(0, NativeTextUtf8Length(_NTSC_Units(0x61, 0x62).Ptr, -1), "a negative length reads nothing")
}
Test("native text: the UTF-8 size counts every unit (native-text-scans)", _NTSC_Utf8Length)

_NTSC_FiniteNumbers() {
	Infinity := 1e308 * 10
	AssertTrue(NativeNumberIsFinite(0), "zero is finite")
	AssertTrue(NativeNumberIsFinite(-9223372036854775807))
	AssertTrue(NativeNumberIsFinite(1.5))
	AssertTrue(NativeNumberIsFinite(0.0))
	AssertTrue(NativeNumberIsFinite(-1.7e308), "the largest floats are finite")
	AssertFalse(NativeNumberIsFinite(Infinity))
	AssertFalse(NativeNumberIsFinite(-Infinity))
	AssertFalse(NativeNumberIsFinite(Infinity - Infinity), "not a number")
	AssertFalse(NativeNumberIsFinite("1.5"), "a numeric string is not a native number")
	AssertFalse(NativeNumberIsFinite("7"))
	AssertFalse(NativeNumberIsFinite(Map()))
}
Test("native number: only finite native numbers are finite (native-text-scans)", _NTSC_FiniteNumbers)
