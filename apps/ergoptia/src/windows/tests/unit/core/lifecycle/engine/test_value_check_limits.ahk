; tests/unit/core/lifecycle/engine/test_value_check_limits.ahk

; ==============================================================================
; MODULE: User Value Check Limit Tests
; DESCRIPTION:
; Both sides of every bound, the types AutoHotkey blurs, the unit a typed number
; is refused in, and the text of a refusal. The vectors shared with the other
; ports are in test_value_check_vectors.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; An answer as one text: « ok type value » or « reason min max ».
_VCL_Text(Result) {
	if Result["ok"]
		return "ok " . (Result.Has("value") ? Type(Result["value"]) . " " . Result["value"] : "")
			. (Result.Get("reset", false) ? " reset" : "") . (Result.Get("inherit", false) ? "inherit" : "")
	return Result["reason"] . (Result.Has("min") ? " " . Result["min"] : "") . (Result.Has("max") ? " " . Result["max"] : "")
}

; What Body threw, as « Type: message », "" when it returned.
_VCL_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_VCL_Asker(Schema) {
	try return ValueCheckRequire("a.b", 7, Schema)
	catch as Err
		return Err.What
}

_VCL_StoredNumbers() {
	Whole := Map("type", "integer", "min", 1, "max", 10, "special", [Map("value", 0, "label_key", "none")])
	for Row in [[1, "ok Integer 1"], [10, "ok Integer 10"], [0, "ok Integer 0"], [-1, "below_minimum 1 10"], [11, "above_maximum 1 10"],
			[2.0, "ok Float 2.0"], [2.5, "not_integer 1 10"], ["5", "wrong_type 1 10"], [Map(), "wrong_type 1 10"]]
		AssertEqual(Row[2], _VCL_Text(ValueCheckValue(Whole, Row[1])))
	Decimal := Map("type", "decimal", "min", 0.5, "max", 1.5)
	for Row in [[0.5, "ok Float 0.5"], [1.5, "ok Float 1.5"], [0.499, "below_minimum 0.5 1.5"], [1.501, "above_maximum 0.5 1.5"], [1, "ok Integer 1"]]
		AssertEqual(Row[2], _VCL_Text(ValueCheckValue(Decimal, Row[1])))
	Free := Map("type", "integer")
	AssertEqual("ok Integer -900", _VCL_Text(ValueCheckValue(Free, -900)), "a bound that is not declared does not exist")
	Infinity := 1.0e308 * 10
	for Value in [Infinity, -Infinity, Infinity - Infinity] {
		AssertEqual(0, ValueCheckIsFinite(Value))
		AssertEqual("not_finite", _VCL_Text(ValueCheckValue(Free, Value)))
	}
	for Value in [0, -5, 0.0, 1.0e300]
		AssertEqual(1, ValueCheckIsFinite(Value))
	AssertEqual(0, ValueCheckIsFinite("5"), "a text is no number")
}
Test("value check: a stored number is admitted up to its bounds (value-check-limits)", _VCL_StoredNumbers)

_VCL_StoredTexts() {
	for Row in [
		[Map("type", "boolean"), 1, "ok Integer 1"], [Map("type", "boolean"), 0, "ok Integer 0"],
		[Map("type", "boolean"), 2, "wrong_type"], [Map("type", "boolean"), "1", "wrong_type"], [Map("type", "boolean"), 1.0, "wrong_type"],
		[Map("type", "enum", "values", ["a", "B"]), "B", "ok String B"], [Map("type", "enum", "values", ["a", "B"]), "b", "not_allowed"],
		[Map("type", "enum", "values", ["1"]), 1, "wrong_type"],
		[Map("type", "string"), "", "empty"], [Map("type", "string", "allow_empty", 0), "", "empty"],
		[Map("type", "string", "allow_empty", 1), "", "ok String "], [Map("type", "path"), 5, "wrong_type"],
		[Map("type", "string", "max_length", 3), "abc", "ok String abc"], [Map("type", "string", "max_length", 3), "abcd", "too_long"],
		[Map("type", "string", "max_length", 2), "😀😀", "ok String 😀😀"], [Map("type", "string", "max_length", 1), "😀😀", "too_long"],
		[Map("type", "url"), "https://a", "ok String https://a"], [Map("type", "url"), "http://a/b?c", "ok String http://a/b?c"],
		[Map("type", "url"), "https://", "not_url"], [Map("type", "url"), "HTTPS://a", "not_url"], [Map("type", "url"), "https://a b", "not_url"],
		[Map("type", "url"), "x https://a", "not_url"], [Map("type", "url"), "https://a" . Chr(0x7F), "not_url"],
		[Map("type", "string"), "https://a b", "ok String https://a b"]
	]
		AssertEqual(Row[3], _VCL_Text(ValueCheckValue(Row[1], Row[2])), Row[1]["type"] . " row " . A_Index)
	for Text, Count in Map("", 0, "a", 1, "é", 1, "a😀b", 3, "😀", 1)
		AssertEqual(Count, _ValueCheckCharCount(Text), "characters, not UTF-16 units: " . Text)
	AssertEqual("ValueError: value_check: unknown declared type colour", _VCL_Thrown(() => ValueCheckValue(Map("type", "colour"), 1)))
	for Entry in [0, Map()]
		AssertEqual("ValueError: value_check: a check needs a declared type", _VCL_Thrown(ValueCheckValue.Bind(Entry, 1)))
}
Test("value check: a stored text is read by its declared type (value-check-limits)", _VCL_StoredTexts)

_VCL_TypedNumbers() {
	Seconds := Map("type", "decimal", "min", 0.001, "max", 10, "entry_scale", 1000, "entry_type", "integer", "unit", "s", "entry_unit", "ms")
	for Row in [["1", "ok Float 0.001"], ["10000", "ok Float 10.0"], ["0", "below_minimum 1 10000"], ["10001", "above_maximum 1 10000"],
			["1.5", "not_integer 1 10000"], ["", "empty 1 10000"], [" `t`r`n", "empty 1 10000"], ["ms", "wrong_type 1 10000"], [5, "wrong_type 1 10000"]]
		AssertEqual(Row[2], _VCL_Text(ValueCheckParseEntry(Seconds, Row[1])), "typed <" . Row[1] . ">")
	Decimal := Map("type", "decimal")
	for Row in [["1,5", "ok Float 1.5"], ["+1.5", "ok Float 1.5"], ["-2", "ok Integer -2"], [" 7 ", "ok Integer 7"], ["1.", "wrong_type"],
			[".5", "wrong_type"], ["1 5", "wrong_type"], ["1e3", "wrong_type"], ["--1", "wrong_type"], ["0x10", "wrong_type"],
			["9007199254740991", "ok Integer 9007199254740991"], ["9007199254740992", "ok Float 9007199254740992.0"]]
		AssertEqual(Row[2], _VCL_Text(ValueCheckParseEntry(Decimal, Row[1])), "typed <" . Row[1] . ">")
	AssertEqual("not_integer", _VCL_Text(ValueCheckParseEntry(Map("type", "integer"), "2.0")), "a typed whole number has no comma")
}
Test("value check: a typed number is read in its own unit (value-check-limits)", _VCL_TypedNumbers)

_VCL_BlankBoxes() {
	for Kind in ["integer", "decimal"] {
		AssertEqual("ok Integer 40 reset", _VCL_Text(ValueCheckParseEntry(Map("type", Kind), " ", 40)))
		AssertEqual("ok inherit", _VCL_Text(ValueCheckParseEntry(Map("type", Kind), "", ValueCheckInherit())))
		AssertEqual("ok Integer 3", _VCL_Text(ValueCheckParseEntry(Map("type", Kind), "3", 40)), "a typed value is no reset")
	}
	AssertEqual("empty", _VCL_Text(ValueCheckParseEntry(Map("type", "enum", "values", ["a"]), "", "a")), "only a number resets")
	AssertEqual("ok String  a ", _VCL_Text(ValueCheckParseEntry(Map("type", "string"), " a ")), "a text keeps its spaces")
	AssertEqual("ok String a", _VCL_Text(ValueCheckParseEntry(Map("type", "enum", "values", ["a"]), " a ")))
	AssertEqual("ok String https://a", _VCL_Text(ValueCheckParseEntry(Map("type", "url"), " https://a ")))
	for Text, Expected in Map("true", "ok Integer 1", " false ", "ok Integer 0", "True", "wrong_type", "1", "wrong_type", "", "empty")
		AssertEqual(Expected, _VCL_Text(ValueCheckParseEntry(Map("type", "boolean"), Text)), "typed <" . Text . ">")
	AssertTrue(ValueCheckInherit() == ValueCheckInherit(), "the marker is one object")
}
Test("value check: a blank box resets a number and nothing else (value-check-limits)", _VCL_BlankBoxes)

_VCL_ASettingIsFoundByName() {
	Exact := Map("type", "boolean"), Pattern := Map("type", "integer"), Long := Map("type", "decimal")
	Schema := Map("settings", Map("a.b", Exact, "a.*", Pattern, "a.*.c", Long))
	AssertTrue(ValueCheckEntryFor("a.b", Schema) == Exact, "an exact name wins")
	AssertTrue(ValueCheckEntryFor("a.x", Schema) == Pattern)
	AssertTrue(ValueCheckEntryFor("a.x.c", Schema) == Long)
	for Key in ["a", "b.x", "a.x.d", "A.x", "a.x.c.d"]
		AssertEqual("ValueError: value_check: the value schema declares no setting " . Key, _VCL_Thrown(ValueCheckEntryFor.Bind(Key, Schema)))
	AssertEqual("TypeError: value_check: a setting key must be a string", _VCL_Thrown(ValueCheckEntryFor.Bind(5, Schema)))
	AssertEqual(1, ValueCheckRequire("a.b", 1, Schema))
	AssertEqual("ValueCheckRequire", _VCL_Asker(Schema), "the refusal names the boundary that refused")
	AssertEqual("ValueError: value_check: a.b refused (wrong_type): 7", _VCL_Thrown(ValueCheckRequire.Bind("a.b", 7, Schema)))
	AssertEqual("ValueError: value_check: a.b refused (wrong_type): Map", _VCL_Thrown(ValueCheckRequire.Bind("a.b", Map(), Schema)))
}
Test("value check: a setting is found by its name, then by its pattern (value-check-limits)", _VCL_ASettingIsFoundByName)

_VCL_TheMessages() {
	Texts := Map("dialog.value_check.range_integer", "whole {1} to {2}", "dialog.value_check.range_integer_unit", "whole {1} to {2} {3}",
		"dialog.value_check.range_decimal", "decimal {1} to {2}", "dialog.value_check.range_decimal_unit", "decimal {1} to {2} {3}",
		"dialog.value_check.special", "{1} is {2}", "dialog.value_check.too_long", "at most {1}", "dialog.value_check.not_allowed", "not a choice",
		"dialog.value_check.not_url", "no address", "dialog.value_check.empty", "empty", "value_check.unit.s", "seconds", "value_check.unit.ms", "ms", "off", "off")
	Say := (Entry, Text) => ValueCheckRenderMessage(ValueCheckMessageParts(Entry, ValueCheckParseEntry(Entry, Text)), (Key) => Texts[Key])
	Bounds := (Changes*) => (Entry := Map("type", "decimal", "min", 0.5, "max", 2), Entry.Set(Changes*), Entry)
	for Row in [
		[Bounds(), "9", "decimal 0.5 to 2"], [Bounds("unit", "s"), "9", "decimal 0.5 to 2 seconds"],
		[Bounds("type", "integer"), "9", "whole 0.5 to 2"],
		[Bounds("unit", "s", "entry_unit", "ms", "entry_scale", 1000, "entry_type", "integer"), "1", "whole 500 to 2000 ms"],
		[Bounds("special", [Map("value", -1, "label_key", "off"), Map("value", 0.003, "label_key", "off")], "entry_scale", 1000), "9999", "decimal 500 to 2000 -1000 is off 3 is off"],
		[Map("type", "string", "max_length", 2), "abc", "at most 2"], [Map("type", "enum", "values", ["a"]), "b", "not a choice"],
		[Map("type", "url"), "x", "no address"], [Map("type", "string"), "", "empty"]
	]
		AssertEqual(Row[3], Say(Row[1], Row[2]))
	AssertEqual("ValueError: value_check: no text for dialog.value_check.empty",
		_VCL_Thrown(() => ValueCheckRenderMessage([Map("key", "dialog.value_check.empty", "args", [])], (*) => "")))
	for Row in [[3, "3"], [3.0, "3"], [-2.0, "-2"], [0.25, "0.25"], [0.1 + 0.2, "0.3"], [1.0e20, "1e+20"], [2 ** 53, "9007199254740992"]]
		AssertEqual(Row[2], ValueCheckFormatNumber(Row[1]))
	for Row in [["", 0], ["ab", 2], [Chr(0x1F600) . "a", 2], [Chr(0x10000), 1], [Chr(0xFFFF) . "a", 2]]
		AssertEqual(Row[2], _ValueCheckCharCount(Row[1]), "a character is counted once, however many units it takes")
	for Row in [[0.001, 1000, 1], [0.0015, 1000, 1.5], [2, 1, 2], [0.0000001, 1, 0]] {
		AssertEqual(Row[3], _ValueCheckScaled(Row[1], Row[2]))
		AssertEqual(Row[3] == 1.5 ? "Float" : "Integer", Type(_ValueCheckScaled(Row[1], Row[2])), "a whole bound is shown whole")
	}
}
Test("value check: a refusal names the range in the typed unit (value-check-limits)", _VCL_TheMessages)

_VCL_TheRefusalBox() {
	global _LOGGER_DEDUP_KEY
	Saved := ValueCheckSetRefusalPresenter(), Boxes := [], Lines := []
	Key := "hotstrings.expansion_delay"
	Refusal := ValueCheckParseEntry(ValueCheckEntryFor(Key), "abc")
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	TestMsgBoxResponder((Text, Title, Options) => Boxes.Push([Text, Title, Options]))
	try {
		AssertEqual(0, ValueCheckSetRefusalPresenter(0))
		ValueCheckShowRefusal(Key, Refusal, "abc")
		AssertEqual("shown", (ValueCheckSetRefusalPresenter((K, R) => K == Key && R == Refusal ? "shown" : "other"),
			ValueCheckShowRefusal(Key, Refusal, Map())), "a presenter takes the refusal's place")
	} finally {
		ValueCheckSetRefusalPresenter(Saved)
		TestMsgBoxResponder("")
		LoggerClearTestSink()
	}
	AssertEqual(1, Boxes.Length)
	AssertContains(Boxes[1][1], "3600000")
	AssertContains(Boxes[1][2], t("dialog.value_check.title"))
	AssertEqual("Iconx", Boxes[1][3])
	AssertContains(Lines[1], "Typed value 'abc' for hotstrings.expansion_delay refused (wrong_type).")
	AssertContains(Lines[2], "Typed value 'Map' for hotstrings.expansion_delay refused (wrong_type).")
}
Test("value check: a refusal is shown with its range and logged (value-check-limits)", _VCL_TheRefusalBox)
