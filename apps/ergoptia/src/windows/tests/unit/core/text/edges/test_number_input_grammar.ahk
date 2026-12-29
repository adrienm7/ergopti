; tests/unit/core/text/edges/test_number_input_grammar.ahk

; ==============================================================================
; MODULE: Integer Input Grammar At Its Edges
; DESCRIPTION:
; NumberTryParseInputInteger takes what AutoHotkey's own IsInteger takes and no
; more: a vertical tab or a form feed around the digits is refused before the
; trim that only serves the sign and the hexadecimal prefix. Leading zeros never
; count against the size of the signed native domain.
; ==============================================================================

#Requires AutoHotkey v2.0

_TNIG_Parse(Raw) {
	return NumberTryParseInputInteger(Raw, &Value) ? "ok " . Value : "refused"
}

_TNIG_Whitespace() {
	for Raw in ["`v12", "12`v", "`f12", "12`f"]
		AssertEqual("refused", _TNIG_Parse(Raw), "a number beside the control character " . Ord(Trim(Raw, "0123456789")))
	AssertEqual("ok 12", _TNIG_Parse(" `t12`t "), "spaces and tabs around the digits")
	AssertEqual("ok 31", _TNIG_Parse("`t+0x1F "), "a signed hexadecimal number between blanks")
}
Test("number input: only the blanks IsInteger takes surround a number (number-input-grammar)", _TNIG_Whitespace)

_TNIG_LeadingZeros() {
	Padded := "0000000000000000000001"
	AssertTrue(NumberTryParseSignedInteger(Padded, &Value), "twenty-one zeros before a 1")
	AssertEqual(1, Value)
	AssertTrue(NumberTryParseSignedInteger("-" . Padded, &Value), "the same, negative")
	AssertEqual(-1, Value)
	AssertEqual("ok 1", _TNIG_Parse("0x" . Padded), "a hexadecimal number with as many zeros")
	AssertEqual("ok -1", _TNIG_Parse("-0x" . Padded), "the same, negative")
	AssertEqual("refused", _TNIG_Parse("0x" . Padded . "0000000000000000"), "a hexadecimal number past the domain")
}
Test("number input: leading zeros do not count against the domain (number-input-grammar)", _TNIG_LeadingZeros)
