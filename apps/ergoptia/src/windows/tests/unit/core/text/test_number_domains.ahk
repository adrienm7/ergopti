; tests/unit/core/text/test_number_domains.ahk

; ==============================================================================
; MODULE: Number Domain Tests
; DESCRIPTION:
; Pins core/text/engine/number.ahk at both ends of the signed 64-bit and of the
; finite binary64 domains, with the type and value each accepted text gives.
; ==============================================================================

#Requires AutoHotkey v2.0

; "refused" with an emptied output, or the output's type and value.
_NuDo_Read(Parser, Raw) {
	Value := "stale"
	if Parser.Call(Raw, &Value)
		return Type(Value) . " " . Value
	AssertEqual("", Value, "a refused <" . String(Raw) . "> clears the output")
	return "refused"
}

_NuDo_Rows(Parser, Rows) {
	for Row in Rows
		AssertEqual(Row[2], _NuDo_Read(Parser, Row[1]), "reading <" . String(Row[1]) . ">")
}

_NuDo_SignedIntegers() {
	_NuDo_Rows(NumberTryParseSignedInteger, [["0", "Integer 0"], ["-0", "Integer 0"], ["000", "Integer 0"],
		["007", "Integer 7"], ["-12", "Integer -12"],
		["9223372036854775806", "Integer 9223372036854775806"],
		["9223372036854775807", "Integer 9223372036854775807"], ["9223372036854775808", "refused"],
		["-9223372036854775808", "Integer -9223372036854775808"], ["-9223372036854775809", "refused"],
		["0009223372036854775807", "Integer 9223372036854775807"], ["0009223372036854775808", "refused"],
		["999999999999999999", "Integer 999999999999999999"], ["10000000000000000000", "refused"],
		["-10000000000000000000", "refused"], ["", "refused"], ["-", "refused"], ["+1", "refused"],
		["--1", "refused"], ["1.0", "refused"], [" 1", "refused"], ["1a", "refused"], ["0x10", "refused"]])
}
Test("numbers: a decimal integer is read exactly within the signed 64-bit range", _NuDo_SignedIntegers)

_NuDo_FiniteFloats() {
	Value := 0
	for Row in [["1.5", 1.5], ["-1.5", -1.5], ["2", 2.0], ["1e3", 1000.0], ["1.7976931348623157e308", 1.7976931348623157e308],
		["-1.7976931348623157e308", -1.7976931348623157e308]] {
		AssertTrue(NumberTryParseFiniteFloat(Row[1], &Value), Row[1] . " is finite")
		AssertEqual(Row[2], Value, Row[1])
		AssertEqual("Float", Type(Value), Row[1])
	}
	_NuDo_Rows(NumberTryParseFiniteFloat, [["1.8e308", "refused"], ["-1.8e308", "refused"], ["abc", "refused"], ["", "refused"]])
}
Test("numbers: a float is read only when it is finite", _NuDo_FiniteFloats)

_NuDo_ShortestText() {
	for Row in [[0.35, "0.35"], [1.0, "1"], [-2.5, "-2.5"], [0.1 + 0.2, "0.30000000000000004"],
		[1 / 3, "0.3333333333333333"], [0.1234567890123456, "0.1234567890123456"], [1e300, "1e+300"]]
		AssertEqual(Row[2], NumberShortestFloatText(Row[1]))
	for Bad in [1, "1.5", 1.5e308 * 10] {
		Caught := 0
		try NumberShortestFloatText(Bad)
		catch as Err
			Caught := Err
		AssertTrue(Caught is ValueError, "case " . A_Index . " is no finite Float")
		AssertEqual("NumberShortestFloatText needs a finite Float", Caught.Message)
	}
}
Test("numbers: a float is written with the fewest digits that read back equal", _NuDo_ShortestText)

_NuDo_InputIntegers() {
	_NuDo_Rows(NumberTryParseInputInteger, [[5, "Integer 5"], [-5, "Integer -5"], [1.5, "refused"], [2.0, "refused"],
		["12", "Integer 12"], [" 12 ", "Integer 12"], ["`t12", "Integer 12"], ["+12", "Integer 12"], ["-12", "Integer -12"], ["0012", "Integer 12"],
		["0x1F", "Integer 31"], ["0X1f", "Integer 31"], ["+0x1F", "Integer 31"], ["-0x10", "Integer -16"],
		["0x0", "Integer 0"], ["0x00ff", "Integer 255"],
		["0x7FFFFFFFFFFFFFFF", "Integer 9223372036854775807"], ["0x7fffffffffffffff", "Integer 9223372036854775807"],
		["0x8000000000000000", "refused"], ["-0x8000000000000000", "Integer -9223372036854775808"],
		["-0x8000000000000001", "refused"], ["0x10000000000000000", "refused"],
		["0xFFFFFFFFFFFFFFF", "Integer 1152921504606846975"],
		["9223372036854775807", "Integer 9223372036854775807"], ["9223372036854775808", "refused"],
		["-9223372036854775808", "Integer -9223372036854775808"], ["-9223372036854775809", "refused"],
		["", "refused"], ["abc", "refused"], ["1.5", "refused"], ["0x", "refused"], ["1 2", "refused"]])
	AssertEqual("refused", _NuDo_InputObject(), "an object is no input text")
}
_NuDo_InputObject() {
	Value := "stale"
	return NumberTryParseInputInteger([], &Value) || Value != "" ? "accepted" : "refused"
}
Test("numbers: an input integer is read in decimal or hexadecimal without a wrap", _NuDo_InputIntegers)
